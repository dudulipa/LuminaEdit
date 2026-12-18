import Foundation
import CoreImage
import UIKit
import Observation
import LuminaEditShared

/// Non-destructive local storage for Projects and imported images.
/// Uses versioned JSON envelopes so weekly sideloading over-the-top via `xtool` preserves all user data.
@MainActor
@Observable
public final class ProjectRepository {
    public private(set) var projects: [ProjectDocument] = []
    public var copiedRecipe: EditRecipe?

    public let useMockData: Bool
    private let codec = RecipeStoreCodec()

    public init(useMockData: Bool) {
        self.useMockData = useMockData
        if useMockData {
            self.projects = MockDataSource.shared.makeSampleProjects()
        } else {
            ensureDirectories()
            loadFromDisk()
        }
    }

    // MARK: - Storage Locations

    private static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("LuminaEdit", isDirectory: true)
    }

    private static var projectsFileURL: URL {
        rootDirectory.appendingPathComponent("projects.json")
    }

    private static var importedImagesDirectory: URL {
        rootDirectory.appendingPathComponent("ImportedImages", isDirectory: true)
    }

    private func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.rootDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: Self.importedImagesDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        if let data = try? Data(contentsOf: Self.projectsFileURL),
           let decoded = try? codec.decodeEnvelope([ProjectDocument].self, from: data) {
            self.projects = decoded.sorted(by: { $0.updatedAt > $1.updatedAt })
        }
    }

    private func persistProjects() {
        guard !useMockData else { return }
        ensureDirectories()
        if let data = try? codec.encodeEnvelope(projects) {
            try? data.write(to: Self.projectsFileURL, options: .atomic)
        }
    }

    // MARK: - Project CRUD

    @discardableResult
    public func openOrCreateProject(
        title: String,
        source: ProjectSource,
        pixelWidth: Int = 4032,
        pixelHeight: Int = 3024,
        initialStyle: PhotographicStyleID? = nil
    ) -> ProjectDocument {
        if initialStyle == nil, let existing = projects.first(where: { $0.source == source }) {
            return existing
        }

        var recipe = EditRecipe.neutral
        if let style = initialStyle {
            let profile = style.profile
            recipe.styleID = style
            recipe.styleTone = profile.defaultTone
            recipe.styleColor = profile.defaultColor
            recipe.stylePalette = profile.defaultPalette
        }

        let doc = ProjectDocument(
            title: title,
            source: source,
            recipe: recipe,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
        projects.insert(doc, at: 0)
        persistProjects()
        return doc
    }

    public func saveProject(_ document: ProjectDocument) {
        var updated = document
        updated.updatedAt = Date()
        if let idx = projects.firstIndex(where: { $0.id == updated.id }) {
            projects[idx] = updated
        } else {
            projects.insert(updated, at: 0)
        }
        projects.sort(by: { $0.updatedAt > $1.updatedAt })
        persistProjects()
    }

    public func duplicateProject(_ document: ProjectDocument) {
        let now = Date()
        let copy = ProjectDocument(
            title: "\(document.title) (Cópia)",
            source: document.source,
            recipe: document.recipe,
            pixelWidth: document.pixelWidth,
            pixelHeight: document.pixelHeight,
            createdAt: now,
            updatedAt: now,
            isFavorite: document.isFavorite
        )
        projects.insert(copy, at: 0)
        persistProjects()
    }

    public func deleteProject(id: UUID) {
        projects.removeAll(where: { $0.id == id })
        persistProjects()
    }

    public func toggleFavorite(projectID: UUID) {
        guard let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[idx].isFavorite.toggle()
        persistProjects()
    }

    public func pasteCopiedRecipe(to projectID: UUID) {
        guard let recipe = copiedRecipe,
              let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
        // Preserve target project's geometry while pasting photographic look
        var merged = recipe
        merged.cropRect = projects[idx].recipe.cropRect
        merged.quarterTurns = projects[idx].recipe.quarterTurns
        merged.straightenAngle = projects[idx].recipe.straightenAngle
        merged.flipHorizontal = projects[idx].recipe.flipHorizontal
        merged.flipVertical = projects[idx].recipe.flipVertical
        merged.aspectRatio = projects[idx].recipe.aspectRatio

        projects[idx].recipe = merged
        projects[idx].updatedAt = Date()
        persistProjects()
    }

    // MARK: - Imported Image Storage (PhotosPicker)

    public func importPickedImageData(_ data: Data, suggestedTitle: String = "Foto Importada") -> ProjectDocument? {
        guard let uiImage = UIImage(data: data) else { return nil }
        let width = Int(uiImage.size.width * uiImage.scale)
        let height = Int(uiImage.size.height * uiImage.scale)

        if useMockData {
            return openOrCreateProject(
                title: suggestedTitle,
                source: .mockAsset(id: "alpine_dusk"),
                pixelWidth: max(width, 1),
                pixelHeight: max(height, 1)
            )
        }

        ensureDirectories()
        let fileName = "img_\(UUID().uuidString).dat"
        let destination = Self.importedImagesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: destination, options: .atomic)
            return openOrCreateProject(
                title: suggestedTitle,
                source: .importedFile(fileName: fileName),
                pixelWidth: max(width, 1),
                pixelHeight: max(height, 1)
            )
        } catch {
            return nil
        }
    }

    public static func loadImportedCIImage(fileName: String) -> CIImage? {
        let url = importedImagesDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return CIImage(data: data, options: [.applyOrientationProperty: true])
    }
}
