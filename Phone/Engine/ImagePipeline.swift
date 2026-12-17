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
    var seed: Float
    var shadowWarmth: Float
    var highlightWarmth: Float
    var monochrome: Float
    var padding: Float = 0
}

/// Shared GPU-backed Core Image + Metal rendering engine.
/// Reuses a single `MTLDevice`, `MTLCommandQueue`, `CIContext`, and LUT cache across all frames.
public final class ImagePipeline: @unchecked Sendable {
    public static let shared = ImagePipeline()

    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public let ciContext: CIContext
    public let displayColorSpace: CGColorSpace

    private let computePipelineState: MTLComputePipelineState?
    private let lutCacheLock = NSLock()
    private var lutCache: [String: CubeLUTData] = [:]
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

        previewCache.countLimit = 48
    }

    // MARK: - LUT Cache Management

    public func registerLUT(_ lut: CubeLUTData, forKey fileName: String) {
        lutCacheLock.lock()
        lutCache[fileName] = lut
        lutCacheLock.unlock()
    }

    public func cachedLUT(forKey fileName: String) -> CubeLUTData? {
        lutCacheLock.lock()
        defer { lutCacheLock.unlock() }
        return lutCache[fileName]
    }

    // MARK: - Core Non-Destructive Pipeline

    /// Produces a processed `CIImage` in origin `(0, 0)` ready for live display or full-res export.
    public func renderCIImage(
        source: CIImage,
        recipe: EditRecipe,
        applyGeometry: Bool = true,
        includeMetalPost: Bool = true,
        seed: Float = 1.0
    ) -> CIImage {
        var image = normalizeOrigin(source)

        // 1. Geometry (rotation, flips, straighten, normalized crop)
        if applyGeometry {
            image = applyGeometryStage(to: image, recipe: recipe)
        }

        // 2. Light (Exposure, Highlights/Shadows, Contrast, Whites/Blacks)
        image = applyLightStage(to: image, recipe: recipe)

        // 3. Color (Temperature/Tint, Vibrance, Saturation)
        image = applyColorStage(to: image, recipe: recipe)

        // 4. Photographic Styles 3 Base Colorimetric Profile
        image = applyPhotographicStyleCoreStage(to: image, recipe: recipe)

        // 5. Optional 3D LUT (.cube) blended by presetIntensity
        if let lutName = recipe.lutFileName,
           let lutData = cachedLUT(forKey: lutName),
           recipe.presetIntensity > 0.001 {
            image = applyCubeLUT(lutData, intensity: recipe.presetIntensity, to: image)
        }

        // 6. Luminance Sharpening
        if recipe.sharpness > 0.004 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = image
            sharpen.sharpness = Float(recipe.sharpness * 1.15)
            sharpen.radius = 1.6
            if let out = sharpen.outputImage {
                image = out.cropped(to: image.extent)
            }
        }

        // 7. Custom Metal Shader Pass (2D Tone/Color curve, Smart Grain, Texture Mode, Optical Vignette)
        if includeMetalPost && needsMetalPostPass(recipe: recipe) {
            if let metalOutput = runMetalPostProcess(image: image, recipe: recipe, seed: seed) {
                image = metalOutput
            } else {
                image = applyFallbackVignette(to: image, recipe: recipe)
            }
        }

        return normalizeOrigin(image)
    }

    /// Downscales an image for fast 60/120fps interactive viewport rendering.
    public func makePreviewProxy(from source: CIImage, maxLongEdge: CGFloat = 1440) -> CIImage {
        let normalized = normalizeOrigin(source)
        let extent = normalized.extent
        let longEdge = max(extent.width, extent.height)
        guard longEdge > maxLongEdge, longEdge > 0 else { return normalized }
        let scale = maxLongEdge / longEdge
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = normalized
        filter.scale = Float(scale)
        filter.aspectRatio = 1.0
        return normalizeOrigin(filter.outputImage ?? normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
    }

    /// Renders a thumbnail or preview `UIImage` for Studio cards, Styles strip, and Presets.
    public func renderUIImage(
        source: CIImage,
        recipe: EditRecipe,
        maxDimension: CGFloat = 640,
        cacheKey: String? = nil
    ) -> UIImage? {
        if let cacheKey, let hit = previewCache.object(forKey: cacheKey as NSString) {
            return hit
        }

        let proxy = makePreviewProxy(from: source, maxLongEdge: maxDimension)
        let processed = renderCIImage(source: proxy, recipe: recipe, applyGeometry: true, includeMetalPost: true, seed: 3.0)
        guard let cgImage = ciContext.createCGImage(processed, from: processed.extent, format: .RGBA8, colorSpace: displayColorSpace) else {
            return nil
        }
        let uiImage = UIImage(cgImage: cgImage)
        if let cacheKey {
            previewCache.setObject(uiImage, forKey: cacheKey as NSString)
        }
        return uiImage
    }

    /// Full-resolution non-destructive export to HEIC, JPEG, or PNG data.
    public func exportData(
        source: CIImage,
        recipe: EditRecipe,
        configuration: ExportConfiguration
    ) -> Data? {
        let fullProcessed = renderCIImage(source: source, recipe: recipe, applyGeometry: true, includeMetalPost: true, seed: 7.0)
        let qualityOption: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: configuration.quality
        ]

        switch configuration.format {
        case .heic:
            if let heic = try? ciContext.heifRepresentation(
                of: fullProcessed,
                format: .RGBA8,
                colorSpace: displayColorSpace,
                options: qualityOption
            ) {
                return heic
            }
            return ciContext.jpegRepresentation(of: fullProcessed, colorSpace: displayColorSpace, options: qualityOption)

        case .jpeg:
            return ciContext.jpegRepresentation(of: fullProcessed, colorSpace: displayColorSpace, options: qualityOption)

        case .png:
            return ciContext.pngRepresentation(of: fullProcessed, format: .RGBA8, colorSpace: displayColorSpace, options: [:])
        }
    }

    // MARK: - Stage Implementations

    private func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard !ext.isInfinite, ext.origin != .zero else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }

    private func applyGeometryStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
        var image = normalizeOrigin(input)

        // Quarter turns (clockwise 90-degree increments)
        switch recipe.quarterTurns % 4 {
        case 1:
            image = image.oriented(.right)
        case 2:
            image = image.oriented(.down)
        case 3:
            image = image.oriented(.left)
        default:
            break
        }
        image = normalizeOrigin(image)

        // Flips
        if recipe.flipHorizontal {
            image = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
            image = normalizeOrigin(image)
        }
        if recipe.flipVertical {
            image = image.transformed(by: CGAffineTransform(scaleX: 1, y: -1))
            image = normalizeOrigin(image)
        }

        // Straighten angle with inscribed zoom so edges stay filled without black wedges
        if abs(recipe.straightenAngle) > 0.05 {
            let ext = image.extent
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

        // Normalized crop rectangle (UI top-left normalized -> Core Image bottom-left)
        if !recipe.cropRect.isFull {
            let ext = image.extent
            let r = recipe.cropRect.clamped()
            let cropX = ext.origin.x + CGFloat(r.x) * ext.width
            let cropW = max(1, CGFloat(r.width) * ext.width)
            let cropH = max(1, CGFloat(r.height) * ext.height)
            let cropY = ext.origin.y + (1.0 - CGFloat(r.y + r.height)) * ext.height
            let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH).intersection(ext)
            if !rect.isEmpty {
                image = image.cropped(to: rect)
                image = normalizeOrigin(image)
            }
        }

        return image
    }

    private func applyLightStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
        var image = input

        if abs(recipe.exposure) > 0.002 {
            let exposure = CIFilter.exposureAdjust()
            exposure.inputImage = image
            exposure.ev = Float(recipe.exposure)
            image = exposure.outputImage ?? image
        }

        if abs(recipe.highlights) > 0.002 || abs(recipe.shadows) > 0.002 {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = image
            // Core Image highlightAmount: 1.0 neutral, lower recovers bright highlights
            hs.highlightAmount = Float(min(max(1.0 + recipe.highlights * 0.55, 0.25), 1.35))
            hs.shadowAmount = Float(min(max(recipe.shadows * 0.85, -0.75), 0.95))
            image = hs.outputImage ?? image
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
            image = curve.outputImage ?? image
        }

        if abs(recipe.contrast) > 0.002 {
            let controls = CIFilter.colorControls()
            controls.inputImage = image
            controls.contrast = Float(1.0 + recipe.contrast * 0.45)
            image = controls.outputImage ?? image
        }

        return image
    }

    private func applyColorStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
        var image = input

        if abs(recipe.temperature) > 0.002 || abs(recipe.tint) > 0.002 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = image
            temp.neutral = CIVector(x: 6500, y: 0)
            let targetKelvin = 6500.0 - recipe.temperature * 2600.0
            let targetTint = -recipe.tint * 85.0
            temp.targetNeutral = CIVector(x: targetKelvin, y: targetTint)
            image = temp.outputImage ?? image
        }

        if abs(recipe.vibrance) > 0.002 {
            let vib = CIFilter.vibrance()
            vib.inputImage = image
            vib.amount = Float(recipe.vibrance * 0.9)
            image = vib.outputImage ?? image
        }

        if abs(recipe.saturation) > 0.002 {
            let sat = CIFilter.colorControls()
            sat.inputImage = image
            sat.saturation = Float(max(0.0, 1.0 + recipe.saturation))
            image = sat.outputImage ?? image
        }

        return image
    }

    private func applyPhotographicStyleCoreStage(to input: CIImage, recipe: EditRecipe) -> CIImage {
        let profile = recipe.styleID.profile
        guard recipe.styleID != .standard else { return input }

        var image = input
        let weight = min(max(recipe.stylePalette, 0.0), 1.0)
        guard weight > 0.005 else { return image }

        if abs(profile.temperatureShift) > 0.002 || abs(profile.tintShift) > 0.002 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = image
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(
                x: 6500.0 - profile.temperatureShift * weight * 1800.0,
                y: -profile.tintShift * weight * 65.0
            )
            image = temp.outputImage ?? image
        }

        if abs(profile.shadowLift) > 0.002 || abs(profile.highlightRoll) > 0.002 {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = image
            hs.highlightAmount = Float(min(max(1.0 + profile.highlightRoll * weight * 0.45, 0.35), 1.25))
            hs.shadowAmount = Float(min(max(profile.shadowLift * weight * 0.65, -0.55), 0.75))
            image = hs.outputImage ?? image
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
        image = controls.outputImage ?? image

        return image
    }

    private func applyCubeLUT(_ lut: CubeLUTData, intensity: Double, to input: CIImage) -> CIImage {
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(lut.dimension, forKey: "inputCubeDimension")
        filter.setValue(lut.rgbaFloat32Data, forKey: "inputCubeData")
        filter.setValue(displayColorSpace, forKey: "inputColorSpace")
        guard let lutOutput = filter.outputImage else { return input }

        if intensity >= 0.995 {
            return lutOutput
        }

        let alphaAdjust = CIFilter.colorMatrix()
        alphaAdjust.inputImage = lutOutput
        alphaAdjust.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(intensity))
        guard let blendedTop = alphaAdjust.outputImage else { return lutOutput }

        let composite = CIFilter.sourceOverCompositing()
        composite.inputImage = blendedTop
        composite.backgroundImage = input
        return composite.outputImage?.cropped(to: input.extent) ?? lutOutput
    }

    // MARK: - Metal Post-Processing Stage

    private func needsMetalPostPass(recipe: EditRecipe) -> Bool {
        abs(recipe.styleTone) > 0.002
            || abs(recipe.styleColor) > 0.002
            || abs(recipe.vignette) > 0.002
            || recipe.grainAmount > 0.002
            || recipe.textureMode != .none
            || recipe.styleID == .cinema
            || recipe.styleID == .dramatic
            || recipe.styleID == .cozy
            || recipe.styleID == .amber
    }

    private func runMetalPostProcess(image: CIImage, recipe: EditRecipe, seed: Float) -> CIImage? {
        guard let device,
              let commandQueue,
              let pipeline = computePipelineState else {
            return nil
        }

        let ext = image.extent.integral
        let width = Int(ext.width)
        let height = Int(ext.height)
        guard width > 0, height > 0 else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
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
            image,
            to: inTexture,
            commandBuffer: commandBuffer,
            bounds: ext,
            colorSpace: displayColorSpace
        )

        let (shadowWarmth, highlightWarmth) = splitToneParameters(for: recipe.styleID)
        let textureCode: Int32
        switch recipe.textureMode {
        case .none: textureCode = 0
        case .fineFilm: textureCode = 1
        case .silverHalide: textureCode = 2
        case .organicPaper: textureCode = 3
        case .softGlow: textureCode = 4
        }

        var uniforms = LuminaPostUniforms(
            styleTone: Float(recipe.styleTone),
            styleColor: Float(recipe.styleColor),
            stylePalette: Float(recipe.stylePalette),
            vignette: Float(recipe.vignette),
            grainAmount: Float(recipe.grainAmount),
            grainSize: Float(recipe.grainSize),
            textureMode: textureCode,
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

        let threadWidth = pipeline.threadExecutionWidth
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

        return CIImage(mtlTexture: outTexture, options: [.colorSpace: displayColorSpace])
    }

    private func splitToneParameters(for style: PhotographicStyleID) -> (shadow: Float, highlight: Float) {
        switch style {
        case .cinema: return (-0.75, 0.68)
        case .dramatic: return (-0.35, 0.20)
        case .amber, .gold: return (0.18, 0.52)
        case .cozy: return (0.36, 0.42)
        case .coolRose, .ethereal: return (-0.28, -0.10)
        case .roseGold: return (0.12, 0.34)
        default: return (0.0, 0.0)
        }
    }

    private func applyFallbackVignette(to input: CIImage, recipe: EditRecipe) -> CIImage {
        guard abs(recipe.vignette) > 0.002 else { return input }
        let vig = CIFilter.vignette()
        vig.inputImage = input
        vig.intensity = Float(-recipe.vignette * 1.6)
        vig.radius = 1.6
        return vig.outputImage?.cropped(to: input.extent) ?? input
    }
}
