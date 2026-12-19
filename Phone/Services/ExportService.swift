import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Metal
import Photos
import LuminaEditShared

public enum ImageExportError: LocalizedError, Sendable {
    case invalidSourceExtent
    case failedToWriteRepresentation(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSourceExtent:
            return "A imagem selecionada possui dimensões inválidas para exportação."
        case .failedToWriteRepresentation(let reason):
            return "Não foi possível salvar a imagem exportada: \(reason)"
        }
    }
}

/// Layer 5 — Memory-bounded, tiled 48MP background export service.
/// Uses a dedicated export `CIContext` with `CIContextOption.memoryLimit` calibrated to device RAM (512–1024 MB),
/// writes directly to temporary disk via `writeHEIFRepresentation` (preserving HDR gain map & semantic mattes)
/// or `writeJPEGRepresentation`, and commits to the Photo Library via file URL (zero giant RAM allocations).
public enum ExportService {

    /// Calibrates `CIContextOption.memoryTarget` between 512 MB and 1024 MB according to physical RAM.
    public static func recommendedMemoryLimitMB() -> Int {
        let totalRAM = ProcessInfo.processInfo.physicalMemory
        let gib = UInt64(1024 * 1024 * 1024)
        if totalRAM >= 8 * gib {
            return 1024 // 1024 MB
        } else if totalRAM >= 6 * gib {
            return 768  // 768 MB
        } else {
            return 512  // 512 MB
        }
    }

    /// Creates a dedicated tiled export `CIContext` with explicit `memoryTarget` (512–1024 MB) and disabled intermediate caching.
    private static func makeExportCIContext() -> CIContext {
        let pipeline = ImagePipeline.shared
        let options: [CIContextOption: Any] = [
            .workingColorSpace: pipeline.workingColorSpace,
            .workingFormat: CIFormat.RGBAh,
            .outputColorSpace: pipeline.displayColorSpace,
            .cacheIntermediates: false,
            .useSoftwareRenderer: false,
            .memoryTarget: recommendedMemoryLimitMB()
        ]
        if let device = pipeline.device {
            return CIContext(mtlDevice: device, options: options)
        }
        return CIContext(options: options)
    }

    /// Exports the full-resolution edited photo off the main thread inside an `autoreleasepool`
    /// and writes directly to a temporary `.heic` or `.jpg` file URL.
    public static func exportToTemporaryFileAsync(
        payload: IngestedPhotoPayload,
        recipe: EditRecipe,
        cacheKey: String,
        format: ExportFormat,
        quality: Double = 0.94,
        filePrefix: String = "LuminaEdit"
    ) async throws -> URL {
        // Resolve `.accurate` semantic masks for full-resolution export
        let exportMasks = await SemanticMaskEngine.shared.resolveMasks(
            for: payload,
            cacheKey: cacheKey,
            quality: .export
        )

        return try await Task.detached(priority: .userInitiated) {
            try exportToTemporaryFileSync(
                payload: payload,
                recipe: recipe,
                masks: exportMasks,
                format: format,
                quality: quality,
                filePrefix: filePrefix
            )
        }.value
    }

    /// Synchronous tiled worker designed to execute on a background thread inside `autoreleasepool`.
    public static func exportToTemporaryFileSync(
        payload: IngestedPhotoPayload,
        recipe: EditRecipe,
        masks: SemanticMaskSet?,
        format: ExportFormat,
        quality: Double = 0.94,
        filePrefix: String = "LuminaEdit"
    ) throws -> URL {
        try autoreleasepool {
            let pipeline = ImagePipeline.shared
            let exportContext = makeExportCIContext()
            defer {
                exportContext.clearCaches()
            }

            let normalizedSource = pipeline.normalizeOrigin(payload.ciImage)
            let srcExtent = normalizedSource.extent
            guard !srcExtent.isInfinite, !srcExtent.isEmpty, srcExtent.width > 0, srcExtent.height > 0 else {
                throw ImageExportError.invalidSourceExtent
            }

            let maxInputSize = exportContext.inputImageMaximumSize()
            let maxOutputSize = exportContext.outputImageMaximumSize()
            let maxSafeEdge = Double(min(
                min(maxInputSize.width, maxInputSize.height),
                min(maxOutputSize.width, maxOutputSize.height),
                12_000
            ))

            let scale = ExportExtentValidator.safeScaleFactor(
                width: Double(srcExtent.width),
                height: Double(srcExtent.height),
                maxEdge: maxSafeEdge,
                maxPixels: 48_000_000.0
            )

            let workingSource: CIImage
            if scale < 0.999 {
                let targetLongEdge = max(srcExtent.width, srcExtent.height) * CGFloat(scale)
                workingSource = pipeline.makePreviewProxy(from: normalizedSource, maxLongEdge: targetLongEdge)
            } else {
                workingSource = normalizedSource
            }

            let processed = pipeline.renderCIImage(
                source: workingSource,
                recipe: recipe,
                masks: masks,
                applyGeometry: true,
                includeMetalPost: true,
                seed: 7.0
            )

            let finalBounds = processed.extent
            guard !finalBounds.isInfinite, !finalBounds.isEmpty, finalBounds.width > 0, finalBounds.height > 0 else {
                throw ImageExportError.invalidSourceExtent
            }

            let postScale = ExportExtentValidator.safeScaleFactor(
                width: Double(finalBounds.width),
                height: Double(finalBounds.height),
                maxEdge: maxSafeEdge,
                maxPixels: 48_000_000.0
            )
            let finalImage: CIImage
            if postScale < 0.999 {
                let longEdge = max(finalBounds.width, finalBounds.height) * CGFloat(postScale)
                finalImage = pipeline.makePreviewProxy(from: processed, maxLongEdge: longEdge)
            } else {
                finalImage = pipeline.finalizeFiniteImage(processed, fallbackBounds: finalBounds)
            }

            let validatedBounds = finalImage.extent
            guard !validatedBounds.isInfinite, !validatedBounds.isEmpty else {
                throw ImageExportError.invalidSourceExtent
            }

            // Capture date, location and camera info from the original file (orientation is already applied).
            let metadata = exportMetadata(from: payload.sourceMetadata)

            let clampedQuality = min(max(quality, 0.5), 1.0)
            var options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality
            ]

            // HDR, two cases. HEIC/JPEG are edited on their SDR base (like Photos): the edited picture is the SDR
            // base as is, and the HDR version is that same edit boosted by the original gain map, cropped/rotated
            // with it. RAW is edited with its HDR headroom: tone-map it for the base. Either way Core Image builds
            // a NEW gain map from the edited HDR image.
            let baseImage: CIImage
            if !payload.isRAW, let gainMap = payload.hdrGainMap {
                baseImage = finalImage.settingProperties(metadata)
                options[.hdrImage] = finalImage.applyingGainMap(
                    alignedGainMap(gainMap, to: validatedBounds, recipe: recipe, pipeline: pipeline)
                )
            } else if payload.isHDR {
                let headroom = estimatedHeadroom(of: finalImage, source: payload.ciImage, context: exportContext)
                baseImage = toneMappedSDR(finalImage, headroom: headroom).settingProperties(metadata)
                options[.hdrImage] = finalImage
            } else {
                baseImage = finalImage.settingProperties(metadata)
            }

            // Preserve native semantic mattes on HEIC export when present
            if format == .heic {
                if let skinMatte = payload.embeddedSkinMatte {
                    let aligned = pipeline.applyGeometryStage(to: skinMatte, recipe: recipe)
                    if !aligned.extent.isInfinite && !aligned.extent.isEmpty {
                        options[.semanticSegmentationSkinMatteImage] = aligned
                    }
                }
                if let hairMatte = payload.embeddedHairMatte {
                    let aligned = pipeline.applyGeometryStage(to: hairMatte, recipe: recipe)
                    if !aligned.extent.isInfinite && !aligned.extent.isEmpty {
                        options[.semanticSegmentationHairMatteImage] = aligned
                    }
                }
                if let teethMatte = payload.embeddedTeethMatte {
                    let aligned = pipeline.applyGeometryStage(to: teethMatte, recipe: recipe)
                    if !aligned.extent.isInfinite && !aligned.extent.isEmpty {
                        options[.semanticSegmentationTeethMatteImage] = aligned
                    }
                }
                if let glassesMatte = payload.embeddedGlassesMatte {
                    let aligned = pipeline.applyGeometryStage(to: glassesMatte, recipe: recipe)
                    if !aligned.extent.isInfinite && !aligned.extent.isEmpty {
                        options[.semanticSegmentationGlassesMatteImage] = aligned
                    }
                }
            }

            let sanitizedPrefix = filePrefix
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: "_")
            let stem = sanitizedPrefix.isEmpty ? "LuminaEdit" : sanitizedPrefix
            let uniqueID = UUID().uuidString.prefix(8)
            let tempDir = FileManager.default.temporaryDirectory

            switch format {
            case .heic:
                let heicURL = tempDir.appendingPathComponent("\(stem)_\(uniqueID).heic")
                do {
                    try exportContext.writeHEIFRepresentation(
                        of: baseImage,
                        to: heicURL,
                        format: .RGBA8,
                        colorSpace: pipeline.displayColorSpace,
                        options: options
                    )
                    return heicURL
                } catch {
                    try? FileManager.default.removeItem(at: heicURL)
                    let fallbackURL = tempDir.appendingPathComponent("\(stem)_\(uniqueID).jpg")
                    do {
                        try exportContext.writeJPEGRepresentation(
                            of: baseImage,
                            to: fallbackURL,
                            colorSpace: pipeline.displayColorSpace,
                            options: jpegOptions(from: options)
                        )
                        return fallbackURL
                    } catch let jpegError {
                        try? FileManager.default.removeItem(at: fallbackURL)
                        throw ImageExportError.failedToWriteRepresentation(jpegError.localizedDescription)
                    }
                }

            case .jpeg:
                let jpegURL = tempDir.appendingPathComponent("\(stem)_\(uniqueID).jpg")
                do {
                    try exportContext.writeJPEGRepresentation(
                        of: baseImage,
                        to: jpegURL,
                        colorSpace: pipeline.displayColorSpace,
                        options: jpegOptions(from: options)
                    )
                    return jpegURL
                } catch {
                    try? FileManager.default.removeItem(at: jpegURL)
                    throw ImageExportError.failedToWriteRepresentation(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - HDR & Metadata Helpers

    /// The source gain map with the edit's crop/rotation, stretched over the exported image. Its properties
    /// carry the HDR headroom `applyingGainMap` needs, and transforms can drop them, so they are set back.
    static func alignedGainMap(_ gainMap: CIImage, to bounds: CGRect, recipe: EditRecipe, pipeline: ImagePipeline) -> CIImage {
        let aligned = pipeline.applyGeometryStage(to: gainMap, recipe: recipe)
        let ext = aligned.extent
        guard !ext.isInfinite, !ext.isEmpty else { return gainMap }
        let fit = CGAffineTransform(translationX: -ext.minX, y: -ext.minY)
            .concatenating(CGAffineTransform(scaleX: bounds.width / ext.width, y: bounds.height / ext.height))
            .concatenating(CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
        return aligned.transformed(by: fit).cropped(to: bounds).settingProperties(gainMap.properties)
    }

    /// JPEG keeps quality and the HDR image (Adaptive HDR gain map), but not the HEIC-only semantic mattes.
    private static func jpegOptions(from options: [CIImageRepresentationOption: Any]) -> [CIImageRepresentationOption: Any] {
        var jpeg: [CIImageRepresentationOption: Any] = [:]
        let qualityKey = kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption
        jpeg[qualityKey] = options[qualityKey]
        if let hdr = options[.hdrImage] {
            jpeg[.hdrImage] = hdr
        }
        return jpeg
    }

    /// Peak brightness of the edited image relative to SDR white (1.0 = no HDR content).
    /// Uses the source's recorded headroom when known, otherwise measures the edited image.
    static func estimatedHeadroom(of image: CIImage, source: CIImage, context: CIContext) -> Float {
        let recorded = source.contentHeadroom
        if recorded > 1.0 {
            return min(recorded, 16.0)
        }
        let proxy = ImagePipeline.shared.makePreviewProxy(from: image, maxLongEdge: 512)
        let extent = proxy.extent
        guard !extent.isInfinite, !extent.isEmpty else { return 1.0 }
        let maximum = CIFilter.areaMaximum()
        maximum.inputImage = proxy
        maximum.extent = extent
        guard let pixelImage = maximum.outputImage else { return 1.0 }
        var px = [Float](repeating: 0, count: 4)
        context.render(
            pixelImage,
            toBitmap: &px,
            rowBytes: 4 * MemoryLayout<Float>.size,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBAf,
            colorSpace: ImagePipeline.shared.workingColorSpace
        )
        let peak = max(px[0], max(px[1], px[2]))
        guard peak.isFinite else { return 1.0 }
        return min(max(peak, 1.0), 16.0)
    }

    /// SDR rendition for screens and apps without HDR: highlights roll off smoothly instead of clipping to white.
    static func toneMappedSDR(_ image: CIImage, headroom: Float) -> CIImage {
        guard headroom > 1.001 else { return image }
        let toneMap = CIFilter.toneMapHeadroom()
        toneMap.inputImage = image
        toneMap.sourceHeadroom = headroom
        toneMap.targetHeadroom = 1.0
        return toneMap.outputImage?.cropped(to: image.extent) ?? image
    }

    /// Keeps capture date, location, camera and IPTC info from the original file. Orientation is reset to "up"
    /// because the pixels are already rotated, and Apple maker data (style, HDR headroom) is dropped because
    /// it describes the original capture, not the edited picture.
    public static func exportMetadata(from source: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        if var exif = source[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            exif.removeValue(forKey: kCGImagePropertyExifPixelXDimension as String)
            exif.removeValue(forKey: kCGImagePropertyExifPixelYDimension as String)
            out[kCGImagePropertyExifDictionary as String] = exif
        }
        if let gps = source[kCGImagePropertyGPSDictionary as String] as? [String: Any] {
            out[kCGImagePropertyGPSDictionary as String] = gps
        }
        if let iptc = source[kCGImagePropertyIPTCDictionary as String] as? [String: Any] {
            out[kCGImagePropertyIPTCDictionary as String] = iptc
        }
        var tiff = (source[kCGImagePropertyTIFFDictionary as String] as? [String: Any]) ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        out[kCGImagePropertyTIFFDictionary as String] = tiff
        out[kCGImagePropertyOrientation as String] = 1
        return out
    }
}
