import Foundation
import Photos
import CoreImage
import UIKit
import Observation
import LuminaEditShared

public enum PhotoLibraryExportError: LocalizedError, Equatable, Sendable {
    case permissionDenied
    case fileUnavailable
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "O LuminaEdit não tem permissão para salvar na Fototeca. Você pode liberar o acesso nos Ajustes do iPhone."
        case .fileUnavailable:
            return "O arquivo temporário da foto não foi encontrado para salvamento."
        case .saveFailed(let message):
            return "Não foi possível salvar na Fototeca: \(message)"
        }
    }
}

/// Thread-safe one-shot gate preventing PhotoKit callback continuations from ever resuming twice.
private final class OneShotGate: @unchecked Sendable {
    private let lock = NSLock()
    private var consumed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if consumed { return false }
        consumed = true
        return true
    }
}

public struct DevicePhotoItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let isFavorite: Bool
    public let creationDate: Date
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let source: ProjectSource
}

@MainActor
@Observable
public final class PhotoLibraryService {
    public private(set) var authorizationStatus: PHAuthorizationStatus = .notDetermined
    public private(set) var items: [DevicePhotoItem] = []
    public private(set) var isLoading: Bool = false

    public let useMockData: Bool
    private let imageManager = PHCachingImageManager()
    private var assetLookup: [String: PHAsset] = [:]

    public init(useMockData: Bool) {
        self.useMockData = useMockData
        if useMockData {
            self.authorizationStatus = .authorized
            loadMockItems()
        } else {
            self.authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        }
    }

    public func requestAccessAndLoad() async {
        if useMockData {
            loadMockItems()
            return
        }

        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .notDetermined {
            authorizationStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        } else {
            authorizationStatus = current
        }

        if authorizationStatus == .authorized || authorizationStatus == .limited {
            await reloadLibrary()
        }
    }

    public func reloadLibrary() async {
        if useMockData {
            loadMockItems()
            return
        }

        isLoading = true
        defer { isLoading = false }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 240
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)

        let fetchResult = PHAsset.fetchAssets(with: options)
        var loaded: [DevicePhotoItem] = []
        var lookup: [String: PHAsset] = [:]
        loaded.reserveCapacity(fetchResult.count)

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none

        fetchResult.enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier
            lookup[id] = asset
            let date = asset.creationDate ?? Date()
            loaded.append(
                DevicePhotoItem(
                    id: id,
                    title: formatter.string(from: date),
                    subtitle: "\(asset.pixelWidth) × \(asset.pixelHeight)",
                    isFavorite: asset.isFavorite,
                    creationDate: date,
                    pixelWidth: asset.pixelWidth,
                    pixelHeight: asset.pixelHeight,
                    source: .photoLibrary(localIdentifier: id)
                )
            )
        }

        self.assetLookup = lookup
        self.items = loaded
    }

    private func loadMockItems() {
        self.items = MockDataSource.shared.assets.map { mock in
            DevicePhotoItem(
                id: mock.id,
                title: mock.title,
                subtitle: mock.location,
                isFavorite: mock.isFavorite,
                creationDate: mock.capturedAt,
                pixelWidth: mock.width * 3,
                pixelHeight: mock.height * 3,
                source: .mockAsset(id: mock.id)
            )
        }
    }

    public func loadThumbnail(for item: DevicePhotoItem, targetSize: CGSize = CGSize(width: 420, height: 420)) async -> UIImage? {
        switch item.source {
        case .mockAsset(let mockID):
            let ci = MockDataSource.shared.ciImage(for: mockID)
            return await ImagePipeline.shared.renderUIImageAsync(
                source: ci,
                recipe: .neutral,
                maxDimension: max(targetSize.width, targetSize.height),
                cacheKey: "thumb_\(mockID)_\(Int(targetSize.width))"
            )

        case .photoLibrary(let localID):
            guard let asset = assetLookup[localID] ?? PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject else {
                return nil
            }
            return await requestUIImage(for: asset, targetSize: targetSize, contentMode: .aspectFill)

        case .importedFile(let fileName):
            guard let payload = await Self.decodeImportedFile(fileName) else { return nil }
            return await ImagePipeline.shared.renderUIImageAsync(source: payload.ciImage, recipe: .neutral, maxDimension: max(targetSize.width, targetSize.height))
        }
    }

    /// Layer 1 lossless ingestion: preserves original HEIC/DNG bytes, HDR gain map, auxiliary segmentation mattes,
    /// and reads Apple Photographic Style diagnostics (`{MakerApple}` + `PHAsset` `adjustmentData`).
    public func loadIngestedPayload(for source: ProjectSource) async -> IngestedPhotoPayload? {
        switch source {
        case .mockAsset(let mockID):
            let ci = MockDataSource.shared.ciImage(for: mockID)
            let diag = MockDataSource.shared.mockCapturedStyleInfo(for: mockID)
            return IngestedPhotoPayload(
                ciImage: ci,
                embeddedSkinMatte: MockDataSource.shared.skinMatte(for: mockID),
                capturedStyleInfo: diag,
                isHDR: false,
                isRAW: false
            )

        case .importedFile(let fileName):
            return await Self.decodeImportedFile(fileName)

        case .photoLibrary(let localID):
            guard let asset = assetLookup[localID] ?? PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject else {
                return nil
            }

            let rawResult: (data: Data, uti: String?)? = await withCheckedContinuation { continuation in
                let gate = OneShotGate()
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                options.isSynchronous = false
                options.version = .current

                imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, dataUTI, _, _ in
                    guard gate.claim() else { return }
                    guard let data else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: (data, dataUTI))
                }
            }

            guard let rawResult else { return nil }
            let styleInfo = await AppleStyleMetadataReader.readCapturedStyle(
                for: asset,
                fallbackImageData: rawResult.data
            )
            let extHint = rawResult.uti.flatMap { uti -> String? in
                if uti.lowercased().contains("dng") || uti.lowercased().contains("raw") { return "dng" }
                if uti.lowercased().contains("heic") || uti.lowercased().contains("heif") { return "heic" }
                return nil
            }
            return await Task.detached(priority: .userInitiated) {
                PhotoIngestionService.loadPayload(from: rawResult.data, fileExtension: extHint, precomputedStyleInfo: styleInfo)
            }.value
        }
    }

    /// Reads and parses the file off the main thread (a ProRAW is ~75 MB).
    private static func decodeImportedFile(_ fileName: String) async -> IngestedPhotoPayload? {
        let url = ProjectRepository.importedFileURL(fileName: fileName)
        return await Task.detached(priority: .userInitiated) {
            PhotoIngestionService.loadPayload(from: url)
        }.value
    }

    /// Asks for add-only access. Call it before rendering, so a denied permission never costs a 48 MP export.
    public func requestAddPermission() async throws {
        if useMockData { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryExportError.permissionDenied
        }
    }

    /// Saves a pre-rendered temporary image file directly to the Photos library without allocating RAM buffers.
    public func saveExportedImageFile(at fileURL: URL) async throws {
        if useMockData {
            return
        }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw PhotoLibraryExportError.fileUnavailable
        }

        try await requestAddPermission()

        do {
            try await Self.addImageFileToLibrary(fileURL)
        } catch {
            throw PhotoLibraryExportError.saveFailed(error.localizedDescription)
        }
    }

    /// `nonisolated` on purpose: Photos calls the change block on a background queue, and a closure
    /// created inside this `@MainActor` class would be MainActor-isolated and crash the app (Swift 6 isolation trap).
    nonisolated private static func addImageFileToLibrary(_ fileURL: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)
        }
    }

    /// Edited picture of a project for Home and Edições: same pipeline and skin mask as the editor,
    /// cached per (project, recipe) so only the project that actually changed is rendered again.
    public func projectPreview(_ project: ProjectDocument, maxDimension: CGFloat) async -> UIImage? {
        let key = "project_\(project.id)_\(project.recipe.hashValue)_\(Int(maxDimension))"
        if let cached = ImagePipeline.shared.cachedPreview(forKey: key) { return cached }
        guard let payload = await loadPreviewPayload(for: project.source, maxDimension: maxDimension) else { return nil }
        let masks = project.recipe.isIdentity
            ? nil
            : await SemanticMaskEngine.shared.resolveMasks(for: payload, cacheKey: "preview_\(project.id)")
        return await ImagePipeline.shared.renderUIImageAsync(
            source: payload.ciImage, recipe: project.recipe, masks: masks, maxDimension: maxDimension, cacheKey: key
        )
    }

    /// Photos library assets come from `PHImageManager` at screen size instead of ingesting the full 48 MP original.
    public func loadPreviewPayload(for source: ProjectSource, maxDimension: CGFloat) async -> IngestedPhotoPayload? {
        guard case .photoLibrary(let localID) = source, !useMockData else {
            return await loadIngestedPayload(for: source)
        }
        guard let asset = assetLookup[localID] ?? PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject,
              let image = await requestUIImage(for: asset, targetSize: CGSize(width: maxDimension, height: maxDimension), contentMode: .aspectFit),
              let ciImage = CIImage(image: image, options: [.applyOrientationProperty: true]) else { return nil }
        return IngestedPhotoPayload(ciImage: ciImage)
    }

    private func requestUIImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode
    ) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let gate = OneShotGate()
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true

            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: contentMode, options: options) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = (info?[PHImageErrorKey] != nil)
                if !isDegraded || isCancelled || hasError {
                    guard gate.claim() else { return }
                    continuation.resume(returning: image)
                }
            }
        }
    }
}
