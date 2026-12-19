import Foundation
import SwiftUI
import Photos
import PhotosUI
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import LuminaEditShared

/// Transferable that preserves the exact original image file via `FileRepresentation`
/// (HEIC / DNG / ProRAW / JPEG) without transcoding or stripping `MakerApple`, Display P3, or auxiliary mattes.
public struct OriginalPhotoFileTransferable: Transferable, Sendable {
    public let fileURL: URL

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let ext = received.file.pathExtension.isEmpty ? "heic" : received.file.pathExtension
            let stagedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("lumina_pick_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: stagedURL.path) {
                try? FileManager.default.removeItem(at: stagedURL)
            }
            try FileManager.default.copyItem(at: received.file, to: stagedURL)
            return OriginalPhotoFileTransferable(fileURL: stagedURL)
        }
    }
}

/// Complete lossless ingested photo payload preserving HDR gain map, native semantic mattes, and Apple Style metadata.
public struct IngestedPhotoPayload: @unchecked Sendable {
    public let ciImage: CIImage
    public let hdrGainMap: CIImage?
    public let embeddedSkinMatte: CIImage?
    public let embeddedHairMatte: CIImage?
    public let embeddedTeethMatte: CIImage?
    public let embeddedGlassesMatte: CIImage?
    public let capturedStyleInfo: AppleCapturedStyleInfo?
    public let isHDR: Bool
    public let isRAW: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Original file metadata (EXIF capture date, GPS location, TIFF camera info), copied onto exports.
    public let sourceMetadata: [String: Any]

    public init(
        ciImage: CIImage,
        hdrGainMap: CIImage? = nil,
        embeddedSkinMatte: CIImage? = nil,
        embeddedHairMatte: CIImage? = nil,
        embeddedTeethMatte: CIImage? = nil,
        embeddedGlassesMatte: CIImage? = nil,
        capturedStyleInfo: AppleCapturedStyleInfo? = nil,
        isHDR: Bool = false,
        isRAW: Bool = false,
        sourceMetadata: [String: Any] = [:]
    ) {
        self.ciImage = ciImage
        self.hdrGainMap = hdrGainMap
        self.embeddedSkinMatte = embeddedSkinMatte
        self.embeddedHairMatte = embeddedHairMatte
        self.embeddedTeethMatte = embeddedTeethMatte
        self.embeddedGlassesMatte = embeddedGlassesMatte
        self.capturedStyleInfo = capturedStyleInfo
        self.isHDR = isHDR
        self.isRAW = isRAW
        self.sourceMetadata = sourceMetadata
        let ext = ciImage.extent
        self.pixelWidth = max(1, Int(ext.width.rounded()))
        self.pixelHeight = max(1, Int(ext.height.rounded()))
    }
}

/// Layer 1 — Lossless photo ingestion service supporting HEIC/JPEG with Adaptive HDR (ISO 21496-1),
/// ProRAW/RAW via `CIRAWFilter` (Core Image RAW 9), auxiliary segmentation mattes, and Apple Style diagnostics.
public enum PhotoIngestionService {

    /// Imports from a SwiftUI `PhotosPickerItem` using `FileRepresentation` (preserving untouched HEIC/DNG bytes without JPEG transcoding).
    @MainActor
    public static func importPickerItem(
        _ item: PhotosPickerItem,
        into repository: ProjectRepository,
        suggestedTitle: String = "Foto da Fototeca"
    ) async -> ProjectDocument? {
        // If we have a localIdentifier and library access, link directly to the PHAsset (zero duplication, full adjustmentData!)
        if let localID = item.itemIdentifier,
           let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject {
            return repository.openOrCreateProject(
                title: suggestedTitle,
                source: .photoLibrary(localIdentifier: localID),
                pixelWidth: max(asset.pixelWidth, 1),
                pixelHeight: max(asset.pixelHeight, 1)
            )
        }

        // Otherwise copy the untouched original file via FileRepresentation
        guard let transferred = try? await item.loadTransferable(type: OriginalPhotoFileTransferable.self) else {
            return nil
        }
        defer {
            try? FileManager.default.removeItem(at: transferred.fileURL)
        }
        return repository.importOriginalFile(at: transferred.fileURL, suggestedTitle: suggestedTitle)
    }

    /// Loads an intact `IngestedPhotoPayload` from raw image file bytes (HEIC, JPEG, ProRAW, DNG, TIFF, PNG).
    public static func loadPayload(
        from data: Data,
        fileExtension: String? = nil,
        precomputedStyleInfo: AppleCapturedStyleInfo? = nil
    ) -> IngestedPhotoPayload? {
        guard !data.isEmpty else { return nil }

        let styleInfo = precomputedStyleInfo ?? AppleStyleMetadataReader.readCapturedStyle(from: data)
        let isRAW = detectRAWData(data: data, fileExtension: fileExtension)
        let metadata = readFileMetadata(from: data)

        // ProRAW / RAW path via Core Image RAW 9 (`CIRAWFilter`) with linear space headroom
        if isRAW, let rawFilter = CIRAWFilter(imageData: data, identifierHint: rawUTIHint(for: fileExtension)) {
            rawFilter.extendedDynamicRangeAmount = 1.0
            rawFilter.isDraftModeEnabled = false
            rawFilter.baselineExposure = 0.0
            if let output = rawFilter.outputImage {
                let normalized = normalizeOrigin(output)
                let gainMap = extractAuxiliaryImage(from: data, option: .auxiliaryHDRGainMap)
                let skin = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationSkinMatte)
                let hair = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationHairMatte)
                let teeth = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationTeethMatte)
                let glasses = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationGlassesMatte)
                return IngestedPhotoPayload(
                    ciImage: normalized,
                    hdrGainMap: gainMap,
                    embeddedSkinMatte: skin,
                    embeddedHairMatte: hair,
                    embeddedTeethMatte: teeth,
                    embeddedGlassesMatte: glasses,
                    capturedStyleInfo: styleInfo,
                    isHDR: gainMap != nil || normalized.colorSpace?.name == CGColorSpace.extendedLinearDisplayP3,
                    isRAW: true,
                    sourceMetadata: metadata
                )
            }
        }

        // HEIC / JPEG path: the SDR base image, EXIF orientation applied natively. Like Photos, styles are applied
        // to the SDR rendition and the ISO 21496-1 gain map stays separate (applied to the edit on export).
        // Expanding to HDR here brightened every photo ~0.7 EV, clipped skies to white so the style casts never
        // reached them, and applied the HDR boost twice on export (expanded base + original gain map).
        guard let baseImage = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }

        let normalized = normalizeOrigin(baseImage)
        let gainMap = extractAuxiliaryImage(from: data, option: .auxiliaryHDRGainMap)
        let skin = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationSkinMatte)
        let hair = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationHairMatte)
        let teeth = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationTeethMatte)
        let glasses = extractAuxiliaryImage(from: data, option: .auxiliarySemanticSegmentationGlassesMatte)

        return IngestedPhotoPayload(
            ciImage: normalized,
            hdrGainMap: gainMap,
            embeddedSkinMatte: skin,
            embeddedHairMatte: hair,
            embeddedTeethMatte: teeth,
            embeddedGlassesMatte: glasses,
            capturedStyleInfo: styleInfo,
            isHDR: gainMap != nil,
            isRAW: false,
            sourceMetadata: metadata
        )
    }

    /// Loads an intact `IngestedPhotoPayload` directly from an on-disk URL.
    public static func loadPayload(from url: URL) -> IngestedPhotoPayload? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return loadPayload(from: data, fileExtension: url.pathExtension)
    }

    /// Reads natural oriented pixel dimensions from an on-disk image file without decoding full bitmaps into RAM.
    public static func readOrientedPixelDimensions(at url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int else {
            return nil
        }
        let orientation = (props[kCGImagePropertyOrientation as String] as? Int) ?? 1
        if orientation >= 5 && orientation <= 8 {
            return (max(h, 1), max(w, 1))
        }
        return (max(w, 1), max(h, 1))
    }

    // MARK: - Helpers

    /// Top-level image properties of the original file (EXIF, GPS, TIFF, IPTC, ...), read without decoding pixels.
    private static func readFileMetadata(from data: Data) -> [String: Any] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return [:]
        }
        return props
    }

    private static func extractAuxiliaryImage(from data: Data, option: CIImageOption) -> CIImage? {
        let options: [CIImageOption: Any] = [
            option: true,
            .applyOrientationProperty: true
        ]
        guard let aux = CIImage(data: data, options: options),
              !aux.extent.isInfinite,
              !aux.extent.isEmpty else {
            return nil
        }
        // Keep the properties: a gain map's carry the HDR headroom needed to apply it on export.
        return normalizeOrigin(aux).settingProperties(aux.properties)
    }

    private static func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard !ext.isInfinite, !ext.isEmpty, ext.origin != .zero else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }

    private static func detectRAWData(data: Data, fileExtension: String?) -> Bool {
        if let ext = fileExtension?.lowercased(),
           ["dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2", "raw"].contains(ext) {
            return true
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let typeID = CGImageSourceGetType(source) as String?,
              let utType = UTType(typeID) else {
            return false
        }
        return utType.conforms(to: .rawImage)
    }

    private static func rawUTIHint(for fileExtension: String?) -> String? {
        guard let ext = fileExtension, !ext.isEmpty,
              let utType = UTType(filenameExtension: ext) else {
            return nil
        }
        return utType.identifier
    }
}
