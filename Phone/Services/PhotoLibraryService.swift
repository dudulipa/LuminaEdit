import Foundation
import Photos
import CoreImage
import UIKit
import Observation
import LuminaEditShared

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
            return ImagePipeline.shared.renderUIImage(
                source: ci,
                recipe: .neutral,
                maxDimension: max(targetSize.width, targetSize.height),
                cacheKey: "thumb_\(mockID)_\(Int(targetSize.width))"
            )

        case .photoLibrary(let localID):
            guard let asset = assetLookup[localID] ?? PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject else {
                return nil
            }
            return await requestUIImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, deliveryMode: .opportunistic)

        case .importedFile(let fileName):
            guard let ci = ProjectRepository.loadImportedCIImage(fileName: fileName) else { return nil }
            return ImagePipeline.shared.renderUIImage(source: ci, recipe: .neutral, maxDimension: max(targetSize.width, targetSize.height))
        }
    }

    public func loadFullResolutionCIImage(for source: ProjectSource) async -> CIImage? {
        switch source {
        case .mockAsset(let mockID):
            return MockDataSource.shared.ciImage(for: mockID)

        case .importedFile(let fileName):
            return ProjectRepository.loadImportedCIImage(fileName: fileName)

        case .photoLibrary(let localID):
            guard let asset = assetLookup[localID] ?? PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject else {
                return nil
            }
            return await withCheckedContinuation { continuation in
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                options.isSynchronous = false
                options.version = .current

                imageManager.requestImageDataAndOrientation(for: asset, options: options) { data, _, orientation, _ in
                    guard let data, let ci = CIImage(data: data) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let oriented = ci.oriented(forExifOrientation: Int32(orientation.rawValue))
                    continuation.resume(returning: oriented)
                }
            }
        }
    }

    public func saveExportedImageData(_ data: Data, format: ExportFormat) async throws {
        if useMockData {
            return
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "LuminaEdit.PhotoLibrary", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Permissão negada para salvar fotos na Fototeca."
            ])
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LuminaEdit_\(UUID().uuidString)")
            .appendingPathExtension(format.fileExtension)
        try data.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: tempURL, options: nil)
        }
    }

    private func requestUIImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode,
        deliveryMode: PHImageRequestOptionsDeliveryMode
    ) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true

            var didResume = false
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: contentMode, options: options) { image, info in
                guard !didResume else { return }
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded || image != nil {
                    didResume = true
                    continuation.resume(returning: image)
                }
            }
        }
    }
}
