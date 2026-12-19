import Foundation
import CoreImage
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

            let clampedQuality = min(max(quality, 0.5), 1.0)
            var options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality
            ]

            // Preserve ISO 21496-1 HDR Gain Map and native semantic mattes on HEIC export when present
            if format == .heic {
                if let gainMap = payload.hdrGainMap {
                    let transformedGain = pipeline.applyGeometryStage(to: gainMap, recipe: recipe)
                    if !transformedGain.extent.isInfinite && !transformedGain.extent.isEmpty {
                        options[.hdrGainMapImage] = transformedGain
                    }
                }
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
                        of: finalImage,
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
                            of: finalImage,
                            to: fallbackURL,
                            colorSpace: pipeline.displayColorSpace,
                            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality]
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
                        of: finalImage,
                        to: jpegURL,
                        colorSpace: pipeline.displayColorSpace,
                        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality]
                    )
                    return jpegURL
                } catch {
                    try? FileManager.default.removeItem(at: jpegURL)
                    throw ImageExportError.failedToWriteRepresentation(error.localizedDescription)
                }
            }
        }
    }
}
