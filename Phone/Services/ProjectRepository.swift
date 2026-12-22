import Foundation
import CoreImage
import UIKit
import Observation
import LuminaEditShared

/// Non-destructive local storage for Projects and imported intact original image files.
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

    public static func importedFileURL(fileName: String) -> URL {
        importedImagesDirectory.appendingPathComponent(fileName)
    }

    private func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.rootDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: Self.importedImagesDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: Self.projectsFileURL) else { return }
        let decoded = try? codec.decodeEnvelope([LossyElement<ProjectDocument>].self, from: data)
        self.projects = (decoded ?? []).compactMap(\.value).sorted(by: { $0.updatedAt > $1.updatedAt })
        // Anything unreadable: keep a copy of the file, so the next save never destroys the user's edits.
        if decoded == nil || projects.count < (decoded?.count ?? 0) {
            backUpUnreadableProjectsFile()
        }
    }

    private func backUpUnreadableProjectsFile() {
        let stamp = Int(Date().timeIntervalSince1970)
        let backupURL = Self.rootDirectory.appendingPathComponent("projects-unreadable-\(stamp).json")
        try? FileManager.default.copyItem(at: Self.projectsFileURL, to: backupURL)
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
        pixelHeight: Int = 3024
    ) -> ProjectDocument {
        if let existing = projects.first(where: { $0.source == source }) {
            return existing
        }

        let doc = ProjectDocument(
            title: title,
            source: source,
            recipe: .neutral,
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
        guard let removed = projects.first(where: { $0.id == id }) else { return }
        projects.removeAll(where: { $0.id == id })
        persistProjects()
        // Duplicates share the imported original: delete the file only with its last project
        if case .importedFile(let fileName) = removed.source,
           !projects.contains(where: { $0.source == removed.source }) {
            try? FileManager.default.removeItem(at: Self.importedFileURL(fileName: fileName))
        }
    }

    public func toggleFavorite(projectID: UUID) {
        guard let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[idx].isFavorite.toggle()
        persistProjects()
    }

    public func pasteCopiedRecipe(to projectID: UUID) {
        guard let recipe = copiedRecipe,
              let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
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

    // MARK: - Lossless Original File Storage (`FileRepresentation`)

    /// Copies the untouched original image file (HEIC/DNG/JPEG) into local storage preserving
    /// Display P3, MakerApple metadata, HDR gain maps, and auxiliary segmentation mattes.
    public func importOriginalFile(at sourceURL: URL, suggestedTitle: String = "Foto Importada") -> ProjectDocument? {
        let dims = PhotoIngestionService.readOrientedPixelDimensions(at: sourceURL) ?? (4032, 3024)

        if useMockData {
            return openOrCreateProject(
                title: suggestedTitle,
                source: .mockAsset(id: "alpine_dusk"),
                pixelWidth: dims.width,
                pixelHeight: dims.height
            )
        }

        ensureDirectories()
        let ext = sourceURL.pathExtension.isEmpty ? "heic" : sourceURL.pathExtension.lowercased()
        let fileName = "img_\(UUID().uuidString).\(ext)"
        let destination = Self.importedFileURL(fileName: fileName)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            return openOrCreateProject(
                title: suggestedTitle,
                source: .importedFile(fileName: fileName),
                pixelWidth: dims.width,
                pixelHeight: dims.height
            )
        } catch {
            return nil
        }
    }
}
