import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit
import LuminaEditShared

/// Calibrated RGB histogram bins (`0...1` normalized peak) computed via `CIAreaHistogram`.
public struct RGBHistogramData: Equatable, Sendable {
    public let red: [Float]
    public let green: [Float]
    public let blue: [Float]
    public let binCount: Int

    public init(red: [Float], green: [Float], blue: [Float]) {
        self.red = red
        self.green = green
        self.blue = blue
        self.binCount = min(red.count, min(green.count, blue.count))
    }

    public static let empty = RGBHistogramData(red: [], green: [], blue: [])
}

/// Immutable Core Image box for safely crossing Swift 6 concurrency boundaries.
private struct SendableCIImageBox: @unchecked Sendable {
    let image: CIImage
}

/// Shared GPU-backed 5-layer Core Image + Metal rendering engine.
/// Lazy filter graph with zero intermediate `CGImage`/`UIImage` conversions and extended-linear Oklab processing.
public final class ImagePipeline: @unchecked Sendable {
    public static let shared = ImagePipeline()

    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public let ciContext: CIContext
    public let workingColorSpace: CGColorSpace
    public let displayColorSpace: CGColorSpace
    public let edrDisplayColorSpace: CGColorSpace

    private let previewCache = NSCache<NSString, UIImage>()

    private init() {
        let mtlDevice = LuminaMetalKernelRegistry.shared.device
        self.device = mtlDevice
        self.commandQueue = mtlDevice?.makeCommandQueue()

        // Extended linear sRGB covers full Display P3 wide gamut + HDR (> 1.0) and matches exact D65 Oklab matrices
        let workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
            ?? CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
            ?? CGColorSpaceCreateDeviceRGB()
        let outSpace = CGColorSpace(name: CGColorSpace.displayP3)
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let edrSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
            ?? workingSpace

        self.workingColorSpace = workingSpace
        self.displayColorSpace = outSpace
        self.edrDisplayColorSpace = edrSpace

        let options: [CIContextOption: Any] = [
            .workingColorSpace: workingSpace,
            .workingFormat: CIFormat.RGBAh,
            .outputColorSpace: outSpace,
            // Every slider tick builds a new graph, so cached intermediates only burn GPU memory.
            .cacheIntermediates: false,
            .useSoftwareRenderer: false
        ]

        if let mtlDevice {
            self.ciContext = CIContext(mtlDevice: mtlDevice, options: options)
        } else {
            self.ciContext = CIContext(options: options)
        }

        previewCache.countLimit = 128
    }

    // MARK: - Core Non-Destructive Lazy 5-Layer GPU Pipeline

    /// Produces a lazily-evaluated `CIImage` guaranteed to have a finite, non-empty extent translated to `(0, 0)`.
    public func renderCIImage(
        source: CIImage,
        recipe: EditRecipe,
        masks: SemanticMaskSet? = nil,
        applyGeometry: Bool = true,
        includeMetalPost: Bool = true,
        seed: Float = 1.0
    ) -> CIImage {
        let safeSource = normalizeOrigin(source)
        let sourceFallbackExtent = finiteExtent(of: safeSource, fallback: CGRect(x: 0, y: 0, width: 1, height: 1))
        var image = safeSource.cropped(to: sourceFallbackExtent)

        // Transform semantic masks identically alongside geometry so skin/person alignment stays pixel-accurate
        var alignedSkinMask = masks?.skinMask.map { alignMask($0, to: sourceFallbackExtent) }
        var alignedPersonMask = masks?.personMask.map { alignMask($0, to: sourceFallbackExtent) }

        // Layer 1/Geometry: Rotation, Flips, Straighten, Normalized Crop
        if applyGeometry {
            image = applyGeometryStage(to: image, recipe: recipe)
            if let s = alignedSkinMask {
                alignedSkinMask = applyGeometryStage(to: s, recipe: recipe)
            }
            if let p = alignedPersonMask {
                alignedPersonMask = applyGeometryStage(to: p, recipe: recipe)
            }
        }

        let validOutputExtent = finiteExtent(of: image, fallback: sourceFallbackExtent)
        image = normalizeOrigin(image.cropped(to: validOutputExtent))
        let canonicalBounds = CGRect(origin: .zero, size: validOutputExtent.size)

        if let s = alignedSkinMask {
            alignedSkinMask = alignMask(s, to: canonicalBounds)
        }
        if let p = alignedPersonMask {
            alignedPersonMask = alignMask(p, to: canonicalBounds)
        }

        // Standard Photographic Adjustments — Light & Color
        image = applyLightStage(to: image, recipe: recipe, bounds: canonicalBounds)
        image = applyColorStage(to: image, recipe: recipe, bounds: canonicalBounds)

        // Layer 3 — Perceptual Oklab (D65) 16-Style & 2D Pad Selective Color Engine (Metal `CIImageProcessorKernel`)
        if includeMetalPost && needsOklabStylePass(recipe: recipe) {
            if let oklabOut = applyOklabStyleKernel(
                to: image,
                bounds: canonicalBounds,
                recipe: recipe,
                skinMask: alignedSkinMask,
                personMask: alignedPersonMask
            ) {
                image = oklabOut
            } else {
                image = applyFallbackStyleStage(to: image, bounds: canonicalBounds, recipe: recipe)
            }
        } else if !includeMetalPost && needsOklabStylePass(recipe: recipe) {
            image = applyFallbackStyleStage(to: image, bounds: canonicalBounds, recipe: recipe)
        }

        // Layer 4A — Linear-light bloom (`BRILHO`) / halation (`FILME`) source; added in the Layer 4B kernel
        let bloom = includeMetalPost ? makeOpticalBloomImage(from: image, recipe: recipe, bounds: canonicalBounds) : nil

        // Luminance Sharpening (clamped & cropped to finite extent)
        if recipe.sharpness > 0.004 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = image.clampedToExtent()
            sharpen.sharpness = Float(recipe.sharpness * 1.15)
            sharpen.radius = Self.sharpenRadius(for: canonicalBounds)
            if let out = sharpen.outputImage {
                image = out.cropped(to: canonicalBounds)
            }
        }

        // Layer 4B — Optical Texture (`PELE SUAVE` freq. separation, `FILME` micro-soft/curve), `GRANULAR` & Vignette
        if includeMetalPost && needsTextureGrainPass(recipe: recipe) {
            if let texOut = applyTextureGrainKernel(
                to: image,
                bounds: canonicalBounds,
                recipe: recipe,
                skinMask: alignedSkinMask,
                bloom: bloom,
                seed: seed
            ) {
                image = texOut
            } else {
                image = applyFallbackVignetteStage(to: image, bounds: canonicalBounds, recipe: recipe)
            }
        } else if !includeMetalPost && abs(recipe.vignette) > 0.002 {
            image = applyFallbackVignetteStage(to: image, bounds: canonicalBounds, recipe: recipe)
        }

        // Layer 5 — Strict finite extent & origin normalization
        return finalizeFiniteImage(image, fallbackBounds: canonicalBounds)
    }

    /// Sharpening radius tuned on the ~1500 px editor preview and scaled with the image, so a 12/24/48 MP
    /// export gets the same visual sharpening as the screen instead of a much finer (weaker-looking) one.
    static func sharpenRadius(for bounds: CGRect) -> Float {
        let longEdge = max(bounds.width, bounds.height)
        guard longEdge.isFinite, longEdge > 0 else { return 1.6 }
        return Float(1.6 * min(max(longEdge / 1500.0, 0.35), 8.0))
    }

    // MARK: - Live RGB Histogram (`CIAreaHistogram`)

    /// Computes a calibrated 64-bin RGB histogram using `CIAreaHistogram` with dynamic `inputScale`
    /// to avoid 8-bit saturation clipping on bright/dark photos.
    public func computeRGBHistogram(for image: CIImage, binCount: Int = 64) -> RGBHistogramData {
        let proxy = makePreviewProxy(from: image, maxLongEdge: 256)
        let extent = proxy.extent.integral
        guard !extent.isInfinite, !extent.isEmpty, extent.width > 1, extent.height > 1 else {
            return .empty
        }

        let safeBins = max(16, min(binCount, 256))
        let histFilter = CIFilter.areaHistogram()
        histFilter.inputImage = proxy
        histFilter.extent = extent
        histFilter.count = safeBins
        // Calibrate scale so typical distributions occupy ~0.05...0.85 in float32 without precision loss
        histFilter.scale = Float(safeBins) * 0.45

        guard let histImage = histFilter.outputImage else { return .empty }
        var floatBuffer = [Float](repeating: 0, count: safeBins * 4)
        ciContext.render(
            histImage,
            toBitmap: &floatBuffer,
            rowBytes: safeBins * 4 * MemoryLayout<Float>.size,
            bounds: CGRect(x: 0, y: 0, width: safeBins, height: 1),
            format: .RGBAf,
            colorSpace: displayColorSpace
        )

        var rBins = [Float](repeating: 0, count: safeBins)
        var gBins = [Float](repeating: 0, count: safeBins)
        var bBins = [Float](repeating: 0, count: safeBins)
        var peak: Float = 0.0001

        for i in 0..<safeBins {
            let r = max(0, floatBuffer[i * 4 + 0])
            let g = max(0, floatBuffer[i * 4 + 1])
            let b = max(0, floatBuffer[i * 4 + 2])
            rBins[i] = r
            gBins[i] = g
            bBins[i] = b
            // Ignore extreme pure-black/pure-white bin spikes when finding visual peak
            if i > 1 && i < safeBins - 2 {
                peak = max(peak, max(r, max(g, b)))
            }
        }

        for i in 0..<safeBins {
            rBins[i] = min(rBins[i] / peak, 1.0)
            gBins[i] = min(gBins[i] / peak, 1.0)
            bBins[i] = min(bBins[i] / peak, 1.0)
        }

        return RGBHistogramData(red: rBins, green: gBins, blue: bBins)
    }

    // MARK: - Proxies & Thumbnails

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

    /// Renders the image once into a GPU-friendly half-float bitmap so later renders stop re-decoding
    /// and re-downscaling the full-resolution source (48 MP lanczos on every slider tick).
    public func materialize(_ image: CIImage) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isEmpty,
              let cg = ciContext.createCGImage(image, from: extent, format: .RGBAh, colorSpace: workingColorSpace) else {
            return image
        }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }

    public func cachedPreview(forKey key: String) -> UIImage? {
        previewCache.object(forKey: key as NSString)
    }

    /// `renderUIImage` off the main thread, so Home / Edições / Export never block taps and scrolling.
    public func renderUIImageAsync(
        source: CIImage,
        recipe: EditRecipe,
        maxDimension: CGFloat = 640,
        cacheKey: String? = nil
    ) async -> UIImage? {
        let box = SendableCIImageBox(image: source)
        return await Task.detached(priority: .userInitiated) { [weak self] in
            self?.renderUIImage(source: box.image, recipe: recipe, maxDimension: maxDimension, cacheKey: cacheKey)
        }.value
    }

    /// Renders a thumbnail or preview `UIImage` for Studio cards, Home hero, and Export preview.
    public func renderUIImage(
        source: CIImage,
        recipe: EditRecipe,
        masks: SemanticMaskSet? = nil,
        maxDimension: CGFloat = 640,
        cacheKey: String? = nil
    ) -> UIImage? {
        if let cacheKey, let hit = previewCache.object(forKey: cacheKey as NSString) {
            return hit
        }

        return autoreleasepool {
            let proxy = makePreviewProxy(from: source, maxLongEdge: maxDimension)
            let processed = renderCIImage(
                source: proxy,
                recipe: recipe,
                masks: masks,
                applyGeometry: true,
                includeMetalPost: true,
                seed: 3.0
            )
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
                var results: [PhotographicStyleID: UIImage] = [:]
                results.reserveCapacity(styles.count)
                func key(_ style: PhotographicStyleID) -> String {
                    "style3_look_carousel_\(sourceKey)_\(style.rawValue)_\(Int(thumbnailDimension))"
                }
                for style in styles {
                    if let cached = self.previewCache.object(forKey: key(style) as NSString) {
                        results[style] = cached
                    }
                }
                guard results.count < styles.count else { return results }

                // Like Photos, thumbnails are not the photo with each style applied: one square crop of the
                // unstyled photo is drawn as a pale monochrome washed with the style's signature color.
                let tinyProxy = self.materialize(self.makePreviewProxy(from: box.image, maxLongEdge: thumbnailDimension * 1.4))
                var plain = baseRecipe
                plain.applyStyle(.standard)
                plain.textureMode = .standard
                plain.textureIntensity = 0.0
                plain.isGrainEnabled = false
                let base = self.renderCIImage(source: tinyProxy, recipe: plain, masks: nil, applyGeometry: true, includeMetalPost: false)
                let ext = base.extent
                guard !ext.isInfinite, !ext.isEmpty, let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return results }
                let side = min(ext.width, ext.height)
                let square = CGRect(x: ext.midX - side / 2, y: ext.midY - side / 2, width: side, height: side).integral
                let w = Int(square.width), h = Int(square.height)
                var pixels = [UInt8](repeating: 0, count: w * h * 4)
                self.ciContext.render(base, toBitmap: &pixels, rowBytes: w * 4, bounds: square, format: .RGBA8, colorSpace: srgb)

                for style in styles where results[style] == nil {
                    let styled = Data(style.thumbnailLook.render(rgba: pixels, width: w, height: h))
                    if let provider = CGDataProvider(data: styled as CFData),
                       let cgImage = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                             space: srgb, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                             provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                        let uiImage = UIImage(cgImage: cgImage)
                        self.previewCache.setObject(uiImage, forKey: key(style) as NSString)
                        results[style] = uiImage
                    }
                }
                return results
            }
        }.value
    }

    // MARK: - Finite Extent Helpers

    public func finiteExtent(of image: CIImage, fallback: CGRect) -> CGRect {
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

    public func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard !ext.isInfinite, !ext.isEmpty, ext.origin != .zero else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }

    public func finalizeFiniteImage(_ image: CIImage, fallbackBounds: CGRect) -> CIImage {
        let validExtent = finiteExtent(of: image, fallback: fallbackBounds)
        let cropped = image.cropped(to: validExtent)
        return normalizeOrigin(cropped)
    }

    private func alignMask(_ mask: CIImage, to bounds: CGRect) -> CIImage {
        let ext = mask.extent
        guard !ext.isInfinite, !ext.isEmpty, ext.width > 0, ext.height > 0 else {
            return CIImage(color: .black).cropped(to: bounds)
        }
        if abs(ext.origin.x - bounds.origin.x) < 0.5 &&
            abs(ext.origin.y - bounds.origin.y) < 0.5 &&
            abs(ext.width - bounds.width) < 0.5 &&
            abs(ext.height - bounds.height) < 0.5 {
            return mask.cropped(to: bounds)
        }
        let sx = bounds.width / ext.width
        let sy = bounds.height / ext.height
        return mask
            .transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: bounds.origin.x, y: bounds.origin.y))
            .cropped(to: bounds)
    }

    // MARK: - Stage Implementations

    public func applyGeometryStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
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

    // MARK: - Layer 3: Lazy Metal Oklab Selective Color Kernel

    private func needsOklabStylePass(recipe: EditRecipe) -> Bool {
        recipe.styleID != .standard
            || abs(recipe.normalizedStyleTone) > 0.002
            || abs(recipe.normalizedStyleColor) > 0.002
    }

    private func applyOklabStyleKernel(
        to input: CIImage,
        bounds: CGRect,
        recipe: EditRecipe,
        skinMask: CIImage?,
        personMask: CIImage?
    ) -> CIImage? {
        guard LuminaMetalKernelRegistry.shared.oklabStylePipeline != nil else { return nil }
        let placeholderMask = CIImage(color: .black).cropped(to: bounds)
        let args: [String: Any] = [
            LuminaOklabStyleProcessorKernel.argRecipeKey: recipe,
            LuminaOklabStyleProcessorKernel.argHasSkinMaskKey: skinMask != nil,
            LuminaOklabStyleProcessorKernel.argHasPersonMaskKey: personMask != nil
        ]
        return try? LuminaOklabStyleProcessorKernel.apply(
            withExtent: bounds,
            inputs: [input, skinMask ?? placeholderMask, personMask ?? placeholderMask],
            arguments: args
        ).cropped(to: bounds)
    }

    // MARK: - Layer 4A: Linear-Light Multi-Scale Optical Bloom (`BRILHO`) & Halation (`FILME`)

    /// Isolated, blurred highlights (unscaled). The Layer 4B Metal kernel adds them in linear light.
    /// Never blend this with `CIScreenBlendMode`: `1 - (1 - a)(1 - b)` inverts once HDR values exceed 1.0
    /// (bright skies turned brown with white halos around foliage).
    private func makeOpticalBloomImage(from input: CIImage, recipe: EditRecipe, bounds: CGRect) -> CIImage? {
        guard recipe.normalizedTextureIntensity > 0.005,
              recipe.textureMode == .glow || recipe.textureMode == .film else { return nil }
        let longEdge = max(bounds.width, bounds.height)
        guard longEdge > 1 else { return nil }

        // Soft-knee threshold in linear light (glow: broad highlights, film: speculars only), HDR capped
        let isGlow = recipe.textureMode == .glow
        let gain: CGFloat = isGlow ? 1.9 : 2.6
        let bias: CGFloat = isGlow ? -0.82 : -1.65
        let maxComp: CGFloat = isGlow ? 2.5 : 2.0
        let threshold = CIFilter.colorMatrix()
        threshold.inputImage = input
        threshold.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
        threshold.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
        threshold.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
        threshold.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        threshold.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)
        let isolated = (threshold.outputImage ?? input).applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputMaxComponents": CIVector(x: maxComp, y: maxComp, z: maxComp, w: 1)
        ]).cropped(to: bounds)

        func blurred(_ radius: Float) -> CIImage {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = isolated.clampedToExtent()
            blur.radius = radius
            return blur.outputImage?.cropped(to: bounds) ?? isolated
        }

        guard isGlow else {
            return blurred(min(max(Float(longEdge * 0.014), 2.5), 68.0))
        }
        // Short + medium halo; the kernel reads only .rgb, so the summed alpha is irrelevant
        let sum = CIFilter.additionCompositing()
        sum.inputImage = blurred(min(max(Float(longEdge * 0.007), 1.5), 42.0))
        sum.backgroundImage = blurred(min(max(Float(longEdge * 0.022), 4.0), 110.0))
        return sum.outputImage?.cropped(to: bounds)
    }

    // MARK: - Layer 4B: Lazy Metal Texture, Grain & Vignette Kernel

    public func effectiveGrainAmount(for recipe: EditRecipe) -> Float {
        if recipe.isGrainEnabled {
            let toggleStrength = max(Float(recipe.normalizedGrainIntensity), 0.35)
            return max(toggleStrength, Float(recipe.grainAmount))
        }
        return Float(recipe.grainAmount)
    }

    private func needsTextureGrainPass(recipe: EditRecipe) -> Bool {
        recipe.textureMode == .softSkin
            || recipe.textureMode == .film
            || (recipe.textureMode == .glow && recipe.normalizedTextureIntensity > 0.005)
            || effectiveGrainAmount(for: recipe) > 0.002
            || abs(recipe.vignette) > 0.002
    }

    private func applyTextureGrainKernel(
        to input: CIImage,
        bounds: CGRect,
        recipe: EditRecipe,
        skinMask: CIImage?,
        bloom: CIImage?,
        seed: Float
    ) -> CIImage? {
        guard LuminaMetalKernelRegistry.shared.textureGrainPipeline != nil else { return nil }
        let placeholderMask = CIImage(color: .black).cropped(to: bounds)
        let args: [String: Any] = [
            LuminaTextureGrainProcessorKernel.argHasBloomKey: bloom != nil,
            LuminaTextureGrainProcessorKernel.argRecipeKey: recipe,
            LuminaTextureGrainProcessorKernel.argHasSkinMaskKey: skinMask != nil,
            LuminaTextureGrainProcessorKernel.argFullExtentKey: bounds,
            LuminaTextureGrainProcessorKernel.argSeedKey: seed,
            LuminaTextureGrainProcessorKernel.argEffectiveGrainKey: effectiveGrainAmount(for: recipe)
        ]
        return try? LuminaTextureGrainProcessorKernel.apply(
            withExtent: bounds,
            inputs: [input, skinMask ?? placeholderMask, bloom ?? placeholderMask],
            arguments: args
        ).cropped(to: bounds)
    }

    // MARK: - Safe Core Image Fallbacks (Software / Non-Metal environments)

    private func applyFallbackStyleStage(to input: CIImage, bounds: CGRect, recipe: EditRecipe) -> CIImage {
        let profile = recipe.styleID.profile
        var image = input
        let weight = recipe.normalizedStylePalette

        if abs(recipe.normalizedStyleTone) > 0.002 {
            let gamma = CIFilter.gammaAdjust()
            gamma.inputImage = image
            let toneFactor = recipe.normalizedStyleTone * (0.45 + 0.55 * weight)
            gamma.power = Float(pow(2.0, -toneFactor * 0.45))
            image = gamma.outputImage?.cropped(to: bounds) ?? image
        }

        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.contrast = Float(1.0 + profile.oklabMidtoneContrast * weight * 0.7)
        if profile.isMonochrome {
            controls.saturation = Float(max(0.0, 1.0 - weight))
        } else {
            let sat = 1.0 + (profile.oklabChromaScale - 1.0) * weight + recipe.normalizedStyleColor * 0.42 * weight
            controls.saturation = Float(min(max(sat, 0.15), 1.75))
        }
        image = controls.outputImage?.cropped(to: bounds) ?? image
        return image.cropped(to: bounds)
    }

    private func applyFallbackVignetteStage(to input: CIImage, bounds: CGRect, recipe: EditRecipe) -> CIImage {
        let vig = CIFilter.vignette()
        vig.inputImage = input
        vig.intensity = Float(-recipe.vignette * 1.5)
        vig.radius = 1.6
        return vig.outputImage?.cropped(to: bounds) ?? input
    }
}
