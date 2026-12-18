import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit
import LuminaEditShared

/// Matches `LuminaPostUniforms` in `Shaders.metal` byte-for-byte.
private struct LuminaPostUniforms {
    var styleTone: Float
    var styleColor: Float
    var stylePalette: Float
    var vignette: Float
    var grainAmount: Float
    var grainSize: Float
    var textureMode: Int32
    var textureIntensity: Float
    var seed: Float
    var shadowWarmth: Float
    var highlightWarmth: Float
    var monochrome: Float
}

/// Immutable Core Image box for safely crossing Swift 6 concurrency boundaries into background export tasks.
private struct SendableCIImageBox: @unchecked Sendable {
    let image: CIImage
}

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

/// Shared GPU-backed Core Image + Metal rendering engine.
/// Reuses a single `MTLDevice`, `MTLCommandQueue`, and extended-linear `CIContext` across live previews and exports.
public final class ImagePipeline: @unchecked Sendable {
    public static let shared = ImagePipeline()

    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public let ciContext: CIContext
    public let displayColorSpace: CGColorSpace

    private let computePipelineState: MTLComputePipelineState?
    private let previewCache = NSCache<NSString, UIImage>()

    private init() {
        let mtlDevice = MTLCreateSystemDefaultDevice()
        self.device = mtlDevice
        self.commandQueue = mtlDevice?.makeCommandQueue()

        let workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
            ?? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let outSpace = CGColorSpace(name: CGColorSpace.displayP3)
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        self.displayColorSpace = outSpace

        let options: [CIContextOption: Any] = [
            .workingColorSpace: workingSpace,
            .outputColorSpace: outSpace,
            .cacheIntermediates: true,
            .useSoftwareRenderer: false
        ]

        if let mtlDevice {
            self.ciContext = CIContext(mtlDevice: mtlDevice, options: options)
            if let library = mtlDevice.makeDefaultLibrary(),
               let function = library.makeFunction(name: "lumina_post_process") {
                self.computePipelineState = try? mtlDevice.makeComputePipelineState(function: function)
            } else {
                self.computePipelineState = nil
            }
        } else {
            self.ciContext = CIContext(options: options)
            self.computePipelineState = nil
        }

        previewCache.countLimit = 96
    }

    // MARK: - Core Non-Destructive Pipeline

    /// Produces a processed `CIImage` guaranteed to have a finite, non-empty extent translated to `(0, 0)`.
    public func renderCIImage(
        source: CIImage,
        recipe: EditRecipe,
        applyGeometry: Bool = true,
        includeMetalPost: Bool = true,
        seed: Float = 1.0
    ) -> CIImage {
        let safeSource = normalizeOrigin(source)
        let sourceFallbackExtent = finiteExtent(of: safeSource, fallback: CGRect(x: 0, y: 0, width: 1, height: 1))
        var image = safeSource.cropped(to: sourceFallbackExtent)

        // 1. Geometry (rotation, flips, straighten, normalized crop)
        if applyGeometry {
            image = applyGeometryStage(to: image, recipe: recipe)
        }

        // Lock finite valid output extent after geometry so no downstream filter can produce infinite bounds.
        let validOutputExtent = finiteExtent(of: image, fallback: sourceFallbackExtent)
        image = normalizeOrigin(image.cropped(to: validOutputExtent))
        let canonicalBounds = CGRect(origin: .zero, size: validOutputExtent.size)

        // 2. Light (Exposure, Highlights/Shadows, Contrast, Whites/Blacks)
        image = applyLightStage(to: image, recipe: recipe, bounds: canonicalBounds)

        // 3. Color (Temperature/Tint, Vibrance, Saturation)
        image = applyColorStage(to: image, recipe: recipe, bounds: canonicalBounds)

        // 4. Photographic Styles 3 Base Colorimetric Profile
        image = applyPhotographicStyleCoreStage(to: image, recipe: recipe, bounds: canonicalBounds)

        // 5. Optical Multi-Scale Bloom / Halation Stage (Glow Black Pro-Mist & Film Halation)
        image = applyOpticalTextureBloomStage(to: image, recipe: recipe, bounds: canonicalBounds)

        // 6. Luminance Sharpening (clamped & cropped to prevent edge bleed or infinite extent)
        if recipe.sharpness > 0.004 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = image.clampedToExtent()
            sharpen.sharpness = Float(recipe.sharpness * 1.15)
            sharpen.radius = 1.6
            if let out = sharpen.outputImage {
                image = out.cropped(to: canonicalBounds)
            }
        }

        // 7. Custom Metal Shader Pass (Soft Skin bilateral, Film shoulder, 2D Tone/Color w/ skin protection, normalized Grain, Vignette)
        if includeMetalPost && needsMetalPostPass(recipe: recipe) {
            if let metalOutput = runMetalPostProcess(image: image, bounds: canonicalBounds, recipe: recipe, seed: seed) {
                image = metalOutput
            } else {
                image = applyFallbackPostStage(to: image, bounds: canonicalBounds, recipe: recipe)
            }
        } else if !includeMetalPost && needsMetalPostPass(recipe: recipe) {
            image = applyFallbackPostStage(to: image, bounds: canonicalBounds, recipe: recipe)
        }

        // 8. Final finite extent enforcement & origin normalization
        return finalizeFiniteImage(image, fallbackBounds: canonicalBounds)
    }

    /// Downscales an image for fast 60/120fps interactive viewport rendering.
    public func makePreviewProxy(from source: CIImage, maxLongEdge: CGFloat = 1440) -> CIImage {
        let normalized = normalizeOrigin(source)
        let extent = normalized.extent
        guard !extent.isInfinite, !extent.isEmpty else { return normalized }
        let longEdge = max(extent.width, extent.height)
        guard longEdge > maxLongEdge, longEdge > 0 else { return normalized }
        let scale = maxLongEdge / longEdge
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = normalized
        filter.scale = Float(scale)
        filter.aspectRatio = 1.0
        let scaled = filter.outputImage ?? normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let expectedSize = CGSize(
            width: max(1, (extent.width * scale).rounded()),
            height: max(1, (extent.height * scale).rounded())
        )
        return finalizeFiniteImage(scaled, fallbackBounds: CGRect(origin: .zero, size: expectedSize))
    }

    /// Renders a thumbnail or preview `UIImage` for Studio cards, Home hero, and Export preview.
    public func renderUIImage(
        source: CIImage,
        recipe: EditRecipe,
        maxDimension: CGFloat = 640,
        cacheKey: String? = nil
    ) -> UIImage? {
        if let cacheKey, let hit = previewCache.object(forKey: cacheKey as NSString) {
            return hit
        }

        return autoreleasepool {
            let proxy = makePreviewProxy(from: source, maxLongEdge: maxDimension)
            let processed = renderCIImage(source: proxy, recipe: recipe, applyGeometry: true, includeMetalPost: true, seed: 3.0)
            let safeBounds = processed.extent
            guard !safeBounds.isInfinite, !safeBounds.isEmpty else { return nil }
            guard let cgImage = ciContext.createCGImage(processed, from: safeBounds, format: .RGBA8, colorSpace: displayColorSpace) else {
                return nil
            }
            let uiImage = UIImage(cgImage: cgImage)
            if let cacheKey {
                previewCache.setObject(uiImage, forKey: cacheKey as NSString)
            }
            return uiImage
        }
    }

    /// Asynchronously renders low-resolution live previews (~140px) of the open photo across all 16 Photographic Styles.
    public func renderStyleThumbnailsAsync(
        source: CIImage,
        baseRecipe: EditRecipe,
        styles: [PhotographicStyleID] = PhotographicStyleID.carouselOrder,
        thumbnailDimension: CGFloat = 140,
        sourceKey: String
    ) async -> [PhotographicStyleID: UIImage] {
        let box = SendableCIImageBox(image: source)
        return await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return [:] }
            return autoreleasepool {
                let tinyProxy = self.makePreviewProxy(from: box.image, maxLongEdge: thumbnailDimension)
                var results: [PhotographicStyleID: UIImage] = [:]
                results.reserveCapacity(styles.count)

                for style in styles {
                    let cacheKey = "style3_carousel_\(sourceKey)_\(style.rawValue)_\(Int(thumbnailDimension))"
                    if let cached = self.previewCache.object(forKey: cacheKey as NSString) {
                        results[style] = cached
                        continue
                    }

                    var styleRecipe = baseRecipe
                    styleRecipe.applyStyle(style)
                    styleRecipe.textureMode = .standard
                    styleRecipe.textureIntensity = 0.0
                    styleRecipe.isGrainEnabled = false

                    let processed = self.renderCIImage(
                        source: tinyProxy,
                        recipe: styleRecipe,
                        applyGeometry: true,
                        includeMetalPost: false,
                        seed: 2.0
                    )
                    let rect = processed.extent
                    guard !rect.isInfinite, !rect.isEmpty else { continue }
                    if let cgImage = self.ciContext.createCGImage(processed, from: rect, format: .RGBA8, colorSpace: self.displayColorSpace) {
                        let uiImage = UIImage(cgImage: cgImage)
                        self.previewCache.setObject(uiImage, forKey: cacheKey as NSString)
                        results[style] = uiImage
                    }
                }
                return results
            }
        }.value
    }

    // MARK: - Zero-OOM Direct-to-File Background Export

    /// Renders the full-resolution image off the main thread inside an `autoreleasepool` and writes directly
    /// to a temporary file URL (zero giant `Data` allocation in RAM).
    public func exportToTemporaryFileAsync(
        source: CIImage,
        recipe: EditRecipe,
        format: ExportFormat,
        quality: Double = 0.94,
        filePrefix: String = "LuminaEdit"
    ) async throws -> URL {
        let box = SendableCIImageBox(image: source)
        return try await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                throw ImageExportError.failedToWriteRepresentation("Pipeline indisponível.")
            }
            return try self.exportToTemporaryFile(
                source: box.image,
                recipe: recipe,
                format: format,
                quality: quality,
                filePrefix: filePrefix
            )
        }.value
    }

    /// Synchronous worker intended to be called on a background thread inside `autoreleasepool`.
    public func exportToTemporaryFile(
        source: CIImage,
        recipe: EditRecipe,
        format: ExportFormat,
        quality: Double = 0.94,
        filePrefix: String = "LuminaEdit"
    ) throws -> URL {
        try autoreleasepool {
            defer {
                ciContext.clearCaches()
            }

            let normalizedSource = normalizeOrigin(source)
            let srcExtent = normalizedSource.extent
            guard !srcExtent.isInfinite, !srcExtent.isEmpty, srcExtent.width > 0, srcExtent.height > 0 else {
                throw ImageExportError.invalidSourceExtent
            }

            let maxInputSize = ciContext.inputImageMaximumSize()
            let maxOutputSize = ciContext.outputImageMaximumSize()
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
                workingSource = makePreviewProxy(from: normalizedSource, maxLongEdge: targetLongEdge)
            } else {
                workingSource = normalizedSource
            }

            let processed = renderCIImage(
                source: workingSource,
                recipe: recipe,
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
                finalImage = makePreviewProxy(from: processed, maxLongEdge: longEdge)
            } else {
                finalImage = finalizeFiniteImage(processed, fallbackBounds: finalBounds)
            }

            let clampedQuality = min(max(quality, 0.5), 1.0)
            let options: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality
            ]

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
                    try ciContext.writeHEIFRepresentation(
                        of: finalImage,
                        to: heicURL,
                        format: .RGBA8,
                        colorSpace: displayColorSpace,
                        options: options
                    )
                    return heicURL
                } catch {
                    try? FileManager.default.removeItem(at: heicURL)
                    let fallbackURL = tempDir.appendingPathComponent("\(stem)_\(uniqueID).jpg")
                    do {
                        try ciContext.writeJPEGRepresentation(
                            of: finalImage,
                            to: fallbackURL,
                            colorSpace: displayColorSpace,
                            options: options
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
                    try ciContext.writeJPEGRepresentation(
                        of: finalImage,
                        to: jpegURL,
                        colorSpace: displayColorSpace,
                        options: options
                    )
                    return jpegURL
                } catch {
                    try? FileManager.default.removeItem(at: jpegURL)
                    throw ImageExportError.failedToWriteRepresentation(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Finite Extent Helpers

    private func finiteExtent(of image: CIImage, fallback: CGRect) -> CGRect {
        let ext = image.extent
        let candidate = FiniteExtentRect(
            x: Double(ext.origin.x),
            y: Double(ext.origin.y),
            width: Double(ext.size.width),
            height: Double(ext.size.height)
        )
        let fb = FiniteExtentRect(
            x: Double(fallback.origin.x),
            y: Double(fallback.origin.y),
            width: Double(fallback.size.width),
            height: Double(fallback.size.height)
        )
        if let resolved = ExportExtentValidator.resolveFiniteExtent(candidate: candidate, fallback: fb) {
            return CGRect(x: resolved.x, y: resolved.y, width: resolved.width, height: resolved.height)
        }
        return CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    private func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard !ext.isInfinite, !ext.isEmpty, ext.origin != .zero else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }

    private func finalizeFiniteImage(_ image: CIImage, fallbackBounds: CGRect) -> CIImage {
        let validExtent = finiteExtent(of: image, fallback: fallbackBounds)
        let cropped = image.cropped(to: validExtent)
        return normalizeOrigin(cropped)
    }

    // MARK: - Stage Implementations

    private func applyGeometryStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
        var image = normalizeOrigin(input)

        switch recipe.quarterTurns % 4 {
        case 1: image = image.oriented(.right)
        case 2: image = image.oriented(.down)
        case 3: image = image.oriented(.left)
        default: break
        }
        image = normalizeOrigin(image)

        if recipe.flipHorizontal {
            image = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
            image = normalizeOrigin(image)
        }
        if recipe.flipVertical {
            image = image.transformed(by: CGAffineTransform(scaleX: 1, y: -1))
            image = normalizeOrigin(image)
        }

        if abs(recipe.straightenAngle) > 0.05 {
            let ext = image.extent
            if !ext.isInfinite && !ext.isEmpty {
                let radians = CGFloat(-recipe.straightenAngle * .pi / 180.0)
                let absRad = abs(radians)
                let w = ext.width
                let h = ext.height
                let cosA = cos(absRad)
                let sinA = sin(absRad)
                let scaleX = (w * cosA + h * sinA) / max(w, 1)
                let scaleY = (w * sinA + h * cosA) / max(h, 1)
                let inscribedScale = max(scaleX, scaleY)

                let center = CGPoint(x: ext.midX, y: ext.midY)
                var transform = CGAffineTransform.identity
                transform = transform.translatedBy(x: center.x, y: center.y)
                transform = transform.rotated(by: radians)
                transform = transform.scaledBy(x: inscribedScale, y: inscribedScale)
                transform = transform.translatedBy(x: -center.x, y: -center.y)

                image = image.transformed(by: transform).cropped(to: ext)
                image = normalizeOrigin(image)
            }
        }

        if !recipe.cropRect.isFull {
            let ext = image.extent
            if !ext.isInfinite && !ext.isEmpty {
                let r = recipe.cropRect.clamped()
                let cropX = ext.origin.x + CGFloat(r.x) * ext.width
                let cropW = max(1, CGFloat(r.width) * ext.width)
                let cropH = max(1, CGFloat(r.height) * ext.height)
                let cropY = ext.origin.y + (1.0 - CGFloat(r.y + r.height)) * ext.height
                let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH).intersection(ext)
                if !rect.isEmpty && !rect.isInfinite {
                    image = image.cropped(to: rect)
                    image = normalizeOrigin(image)
                }
            }
        }

        return image
    }

    private func applyLightStage(to input: CIImage, recipe: EditRecipe, bounds: CGRect) -> CIImage {
        var image = input

        if abs(recipe.exposure) > 0.002 {
            let exposure = CIFilter.exposureAdjust()
            exposure.inputImage = image
            exposure.ev = Float(recipe.exposure)
            image = exposure.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.highlights) > 0.002 || abs(recipe.shadows) > 0.002 {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = image
            hs.highlightAmount = Float(min(max(1.0 + recipe.highlights * 0.55, 0.25), 1.35))
            hs.shadowAmount = Float(min(max(recipe.shadows * 0.85, -0.75), 0.95))
            image = hs.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.blacks) > 0.002 || abs(recipe.whites) > 0.002 {
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            let blackLift = max(0.0, recipe.blacks * 0.12)
            let blackCrush = max(0.0, -recipe.blacks * 0.12)
            let whiteBoost = max(0.0, recipe.whites * 0.12)
            let whitePull = max(0.0, -recipe.whites * 0.12)

            curve.point0 = CGPoint(x: blackCrush, y: blackLift)
            curve.point1 = CGPoint(x: 0.25, y: max(0.02, min(0.45, 0.25 + recipe.blacks * 0.08)))
            curve.point2 = CGPoint(x: 0.50, y: 0.50)
            curve.point3 = CGPoint(x: 0.75, y: max(0.55, min(0.98, 0.75 + recipe.whites * 0.08)))
            curve.point4 = CGPoint(x: 1.0 - whiteBoost, y: 1.0 - whitePull)
            image = curve.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.contrast) > 0.002 {
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            controls.contrast = Float(1.0 + recipe.contrast * 0.45)
            image = controls.outputImage?.cropped(to: bounds) ?? image
        }

        return image
    }

    private func applyColorStage(to input: CIImage, recipe: EditRecipe, bounds: CGRect) -> CIImage {
        var image = input

        if abs(recipe.temperature) > 0.002 || abs(recipe.tint) > 0.002 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = image
            temp.neutral = CIVector(x: 6500, y: 0)
            let targetKelvin = 6500.0 - recipe.temperature * 2600.0
            let targetTint = -recipe.tint * 85.0
            temp.targetNeutral = CIVector(x: targetKelvin, y: targetTint)
            image = temp.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.vibrance) > 0.002 {
            let vib = CIFilter.vibrance()
            vib.inputImage = image
            vib.amount = Float(recipe.vibrance * 0.9)
            image = vib.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.saturation) > 0.002 {
            let sat = CIFilter.colorControls()
            sat.inputImage = image
            sat.saturation = Float(max(0.0, 1.0 + recipe.saturation))
            image = sat.outputImage?.cropped(to: bounds) ?? image
        }

        return image
    }

    private func applyPhotographicStyleCoreStage(to input: CIImage, recipe: EditRecipe, bounds: CGRect) -> CIImage {
        let profile = recipe.styleID.profile
        guard recipe.styleID != .standard else { return input }

        var image = input
        let weight = recipe.normalizedStylePalette
        guard weight > 0.005 else { return image }

        if abs(profile.temperatureShift) > 0.002 || abs(profile.tintShift) > 0.002 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = image
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(
                x: 6500.0 - profile.temperatureShift * weight * 1800.0,
                y: -profile.tintShift * weight * 65.0
            )
            image = temp.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(profile.shadowLift) > 0.002 || abs(profile.highlightRoll) > 0.002 {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = image
            hs.highlightAmount = Float(min(max(1.0 + profile.highlightRoll * weight * 0.45, 0.35), 1.25))
            hs.shadowAmount = Float(min(max(profile.shadowLift * weight * 0.65, -0.55), 0.75))
            image = hs.outputImage?.cropped(to: bounds) ?? image
        }

        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.contrast = Float(1.0 + profile.contrastDelta * weight * 0.55)
        if profile.isMonochrome {
            controls.saturation = Float(max(0.0, 1.0 - weight))
        } else {
            let targetSat = 1.0 + (profile.saturationScale - 1.0) * weight
            controls.saturation = Float(max(0.0, targetSat))
        }
        image = controls.outputImage?.cropped(to: bounds) ?? image

        return image
    }

    /// Multi-scale highlight extraction + bounded Gaussian blur + Screen blend for `Glow` (Black Pro-Mist)
    /// and subtle warm reddish-amber halation for `Film`. Every intermediate is strictly cropped to `bounds`.
    private func applyOpticalTextureBloomStage(to input: CIImage, recipe: EditRecipe, bounds: CGRect) -> CIImage {
        let intensity = recipe.normalizedTextureIntensity
        guard intensity > 0.005 else { return input }

        let longEdge = max(bounds.width, bounds.height)
        guard longEdge > 1 else { return input }

        switch recipe.textureMode {
        case .glow:
            // Soft-knee highlight extraction above ~0.58 luma
            let threshold = CIFilter.colorMatrix()
            threshold.inputImage = input
            let gain: CGFloat = 2.4
            let bias: CGFloat = -1.35
            threshold.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
            threshold.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
            threshold.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
            threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            threshold.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

            let clampedHighlights = (threshold.outputImage ?? input).applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ]).cropped(to: bounds)

            // Multi-scale optical Pro-Mist diffusion (tight core + wide atmospheric halo)
            let radiusNear = min(max(Float(longEdge * 0.008), 1.5), 48.0)
            let radiusWide = min(max(Float(longEdge * 0.024), 4.0), 110.0)

            let blurNear = CIFilter.gaussianBlur()
            blurNear.inputImage = clampedHighlights.clampedToExtent()
            blurNear.radius = radiusNear
            let nearOut = blurNear.outputImage?.cropped(to: bounds) ?? clampedHighlights

            let blurWide = CIFilter.gaussianBlur()
            blurWide.inputImage = clampedHighlights.clampedToExtent()
            blurWide.radius = radiusWide
            let wideOut = blurWide.outputImage?.cropped(to: bounds) ?? nearOut

            // Combine near + wide blooms and scale strength cleanly with soft rolloff
            let mixBloom = CIFilter.additionCompositing()
            mixBloom.inputImage = nearOut
            mixBloom.backgroundImage = wideOut
            let combinedBloom = mixBloom.outputImage?.cropped(to: bounds) ?? nearOut

            let strength = CGFloat(intensity * 0.24)
            let scaleBloom = CIFilter.colorMatrix()
            scaleBloom.inputImage = combinedBloom
            scaleBloom.rVector = CIVector(x: strength, y: 0, z: 0, w: 0)
            scaleBloom.gVector = CIVector(x: 0, y: strength, z: 0, w: 0)
            scaleBloom.bVector = CIVector(x: 0, y: 0, z: strength * 0.96, w: 0)
            scaleBloom.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            guard let attenuated = scaleBloom.outputImage?.cropped(to: bounds) else { return input }

            let screen = CIFilter.screenBlendMode()
            screen.inputImage = attenuated
            screen.backgroundImage = input
            return screen.outputImage?.cropped(to: bounds) ?? input

        case .film:
            // Subtle warm red-amber film halation around strong specular light sources (>0.74)
            let threshold = CIFilter.colorMatrix()
            threshold.inputImage = input
            let gain: CGFloat = 3.2
            let bias: CGFloat = -2.35
            threshold.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
            threshold.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
            threshold.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
            threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            threshold.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

            let brightLights = (threshold.outputImage ?? input).applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ]).cropped(to: bounds)

            let halationRadius = min(max(Float(longEdge * 0.015), 2.5), 72.0)
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = brightLights.clampedToExtent()
            blur.radius = halationRadius
            guard let blurred = blur.outputImage?.cropped(to: bounds) else { return input }

            let strength = CGFloat(intensity * 0.28)
            let tint = CIFilter.colorMatrix()
            tint.inputImage = blurred
            // Classic red-amber film emulsion halation tint (neutralized slightly if monochrome)
            let isMono = recipe.styleID.profile.isMonochrome
            tint.rVector = CIVector(x: strength * (isMono ? 0.65 : 1.0), y: 0, z: 0, w: 0)
            tint.gVector = CIVector(x: 0, y: strength * (isMono ? 0.65 : 0.42), z: 0, w: 0)
            tint.bVector = CIVector(x: 0, y: 0, z: strength * (isMono ? 0.65 : 0.16), w: 0)
            tint.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            guard let tinted = tint.outputImage?.cropped(to: bounds) else { return input }

            let screen = CIFilter.screenBlendMode()
            screen.inputImage = tinted
            screen.backgroundImage = input
            return screen.outputImage?.cropped(to: bounds) ?? input

        case .standard, .softSkin:
            return input
        }
    }

    // MARK: - Metal Post-Processing Stage

    private func effectiveGrainAmount(for recipe: EditRecipe) -> Float {
        if recipe.isGrainEnabled {
            return Float(max(recipe.grainAmount, 0.30))
        }
        return Float(recipe.grainAmount)
    }

    private func needsMetalPostPass(recipe: EditRecipe) -> Bool {
        abs(recipe.normalizedStyleTone) > 0.002
            || abs(recipe.normalizedStyleColor) > 0.002
            || abs(recipe.vignette) > 0.002
            || effectiveGrainAmount(for: recipe) > 0.002
            || recipe.textureMode == .softSkin
            || recipe.textureMode == .film
            || recipe.styleID == .dramatic
            || recipe.styleID == .cozy
            || recipe.styleID == .amber
            || recipe.styleID == .gold
            || recipe.styleID == .luminous
    }

    private func runMetalPostProcess(
        image: CIImage,
        bounds: CGRect,
        recipe: EditRecipe,
        seed: Float
    ) -> CIImage? {
        guard let device,
              let commandQueue,
              let pipeline = computePipelineState else {
            return nil
        }

        let ext = bounds.integral
        let width = Int(ext.width)
        let height = Int(ext.height)
        guard width > 0, height > 0 else { return nil }

        let maxTexEdge = Int(min(ciContext.outputImageMaximumSize().width, ciContext.outputImageMaximumSize().height, 12_000))
        let totalPixels = width * height
        guard width <= maxTexEdge, height <= maxTexEdge, totalPixels <= 30_000_000 else {
            return nil
        }

        let pixelFormat: MTLPixelFormat = totalPixels > 4_000_000 ? .rgba8Unorm : .rgba16Float

        return autoreleasepool {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: pixelFormat,
                width: width,
                height: height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private

            guard let inTexture = device.makeTexture(descriptor: descriptor),
                  let outTexture = device.makeTexture(descriptor: descriptor),
                  let commandBuffer = commandQueue.makeCommandBuffer() else {
                return nil
            }

            ciContext.render(
                image.cropped(to: ext),
                to: inTexture,
                commandBuffer: commandBuffer,
                bounds: ext,
                colorSpace: displayColorSpace
            )

            let (shadowWarmth, highlightWarmth) = splitToneParameters(for: recipe.styleID)
            let textureCode: Int32
            switch recipe.textureMode {
            case .standard: textureCode = 0
            case .softSkin: textureCode = 1
            case .glow: textureCode = 2
            case .film: textureCode = 3
            }

            var uniforms = LuminaPostUniforms(
                styleTone: Float(recipe.normalizedStyleTone),
                styleColor: Float(recipe.normalizedStyleColor),
                stylePalette: Float(recipe.normalizedStylePalette),
                vignette: Float(recipe.vignette),
                grainAmount: effectiveGrainAmount(for: recipe),
                grainSize: Float(recipe.grainSize),
                textureMode: textureCode,
                textureIntensity: Float(recipe.normalizedTextureIntensity),
                seed: seed,
                shadowWarmth: shadowWarmth,
                highlightWarmth: highlightWarmth,
                monochrome: recipe.styleID.profile.isMonochrome ? 1.0 : 0.0
            )

            guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return nil }
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(inTexture, index: 0)
            encoder.setTexture(outTexture, index: 1)
            encoder.setBytes(&uniforms, length: MemoryLayout<LuminaPostUniforms>.stride, index: 0)

            let threadWidth = max(1, pipeline.threadExecutionWidth)
            let threadHeight = max(1, pipeline.maxTotalThreadsPerThreadgroup / threadWidth)
            let threadsPerGroup = MTLSize(width: threadWidth, height: threadHeight, depth: 1)
            let threadgroups = MTLSize(
                width: (width + threadWidth - 1) / threadWidth,
                height: (height + threadHeight - 1) / threadHeight,
                depth: 1
            )
            encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
            encoder.endEncoding()

            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()

            if commandBuffer.status == .error {
                return nil
            }

            guard let textureImage = CIImage(mtlTexture: outTexture, options: [.colorSpace: displayColorSpace]) else {
                return nil
            }
            return textureImage.cropped(to: CGRect(origin: .zero, size: ext.size))
        }
    }

    private func splitToneParameters(for style: PhotographicStyleID) -> (shadow: Float, highlight: Float) {
        switch style {
        case .dramatic: return (-0.52, 0.36)
        case .amber, .gold: return (0.18, 0.52)
        case .cozy: return (0.36, 0.42)
        case .luminous: return (-0.12, 0.46)
        case .coolRose, .ethereal: return (-0.28, -0.10)
        case .roseGold: return (0.12, 0.34)
        default: return (0.0, 0.0)
        }
    }

    /// Safe Core Image fallback if Metal compute is bypassed (or for fast live style thumbnails).
    /// Every filter output is strictly cropped to `bounds` to guarantee finite extent.
    private func applyFallbackPostStage(to input: CIImage, bounds: CGRect, recipe: EditRecipe) -> CIImage {
        var image = input

        if abs(recipe.normalizedStyleTone) > 0.002 {
            let gamma = CIFilter.gammaAdjust()
            gamma.inputImage = image
            let toneFactor = recipe.normalizedStyleTone * (0.45 + 0.55 * recipe.normalizedStylePalette)
            gamma.power = Float(pow(2.0, -toneFactor * 0.52))
            image = gamma.outputImage?.cropped(to: bounds) ?? image
        }

        if !recipe.styleID.profile.isMonochrome && abs(recipe.normalizedStyleColor) > 0.002 {
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            let cAmount = recipe.normalizedStyleColor * (0.5 + 0.5 * recipe.normalizedStylePalette)
            controls.saturation = Float(min(max(1.0 + cAmount * 0.45, 0.2), 1.65))
            image = controls.outputImage?.cropped(to: bounds) ?? image
        }

        if abs(recipe.vignette) > 0.002 {
            let vig = CIFilter.vignette()
            vig.inputImage = image
            vig.intensity = Float(-recipe.vignette * 1.6)
            vig.radius = 1.6
            image = vig.outputImage?.cropped(to: bounds) ?? image
        }

        return image.cropped(to: bounds)
    }
}
