import Foundation
import CoreImage
import Metal
import LuminaEditShared

// MARK: - Metal Uniform Bridges (Byte-for-Byte Matching `Shaders.metal`)

private struct LuminaOklabStyleUniforms {
    var styleTone: Float
    var styleColor: Float
    var stylePalette: Float
    var monochrome: Float

    var styleFamily: Int32
    var hasExternalSkinMask: Int32
    var hasExternalPersonMask: Int32
    var reserved0: Int32

    var skinShiftA: Float
    var skinShiftB: Float
    var skinLumaBias: Float
    var envShiftA: Float

    var envShiftB: Float
    var chromaScale: Float
    var midtoneContrast: Float
    var blackLift: Float

    var highlightRoll: Float
    var shadowTintA: Float
    var shadowTintB: Float
    var highlightTintA: Float

    var highlightTintB: Float
    var skinProtection: Float
    var skyShiftA: Float
    var skyShiftB: Float

    var inOffsetX: Float
    var inOffsetY: Float
    var skinOffsetX: Float
    var skinOffsetY: Float

    var personOffsetX: Float
    var personOffsetY: Float
    var midLift: Float
    var skyLift: Float
}

/// Offset from the output region to an input region in Metal's y-down texel space.
/// Core Image may hand a processor kernel an input larger than its ROI.
private func texelOffset(output: CGRect, input: CGRect) -> (x: Float, y: Float) {
    (Float(output.minX - input.minX), Float(input.maxY - output.maxY))
}

private struct LuminaTextureGrainUniforms {
    var textureMode: Int32
    var textureIntensity: Float
    var grainAmount: Float
    var grainSize: Float

    var vignette: Float
    var seed: Float
    var monochrome: Float
    var hasExternalSkinMask: Int32

    var fullWidth: Float
    var fullHeight: Float
    var tileOriginX: Float
    var tileOriginY: Float

    var inputOffsetX: Float
    var inputOffsetY: Float
    var resStep: Float
    var pad0: Float

    var skinOffsetX: Float
    var skinOffsetY: Float
    var bloomOffsetX: Float
    var bloomOffsetY: Float

    var bloomStrength: Float
    var bloomTintR: Float
    var bloomTintG: Float
    var bloomTintB: Float
}

// MARK: - Shared Thread-Safe Metal Pipeline State Cache

final class LuminaMetalKernelRegistry: @unchecked Sendable {
    static let shared = LuminaMetalKernelRegistry()

    let device: MTLDevice?
    let oklabStylePipeline: MTLComputePipelineState?
    let textureGrainPipeline: MTLComputePipelineState?

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        if let dev, let library = dev.makeDefaultLibrary() {
            if let oklabFn = library.makeFunction(name: "lumina_oklab_style_kernel") {
                self.oklabStylePipeline = try? dev.makeComputePipelineState(function: oklabFn)
            } else {
                self.oklabStylePipeline = nil
            }
            if let texFn = library.makeFunction(name: "lumina_texture_grain_kernel") {
                self.textureGrainPipeline = try? dev.makeComputePipelineState(function: texFn)
            } else {
                self.textureGrainPipeline = nil
            }
        } else {
            self.oklabStylePipeline = nil
            self.textureGrainPipeline = nil
        }
    }
}

// MARK: - Layer 3: Lazy Tiled `CIImageProcessorKernel` for Perceptual Oklab Selective Styles

/// Executes `lumina_oklab_style_kernel` directly inside Core Image's lazy GPU tile graph
/// (zero intermediate `CGImage`/`UIImage` copies, full float16 HDR headroom).
final class LuminaOklabStyleProcessorKernel: CIImageProcessorKernel {
    static let argRecipeKey = "recipe"
    static let argHasSkinMaskKey = "hasSkinMask"
    static let argHasPersonMaskKey = "hasPersonMask"

    override class var outputFormat: CIFormat { .RGBAh }

    override class func formatForInput(at input: Int32) -> CIFormat {
        .RGBAh
    }

    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        outputRect
    }

    override class func process(
        with inputs: [CIImageProcessorInput]?,
        arguments: [String: Any]?,
        output: CIImageProcessorOutput
    ) throws {
        guard let inputs,
              inputs.count >= 3,
              let inTex = inputs[0].metalTexture,
              let skinTex = inputs[1].metalTexture,
              let personTex = inputs[2].metalTexture,
              let outTex = output.metalTexture,
              let cmdBuf = output.metalCommandBuffer,
              let pipeline = LuminaMetalKernelRegistry.shared.oklabStylePipeline,
              let recipe = arguments?[argRecipeKey] as? EditRecipe else {
            return
        }

        let profile = recipe.styleID.profile
        let familyCode: Int32
        switch profile.category {
        case .standard: familyCode = 0
        case .undertone: familyCode = 1
        case .mood: familyCode = 2
        }

        let hasSkin = (arguments?[argHasSkinMaskKey] as? Bool) ?? false
        let hasPerson = (arguments?[argHasPersonMaskKey] as? Bool) ?? false
        let outRegion = output.region
        let inOff = texelOffset(output: outRegion, input: inputs[0].region)
        let skinOff = texelOffset(output: outRegion, input: inputs[1].region)
        let personOff = texelOffset(output: outRegion, input: inputs[2].region)

        var uniforms = LuminaOklabStyleUniforms(
            styleTone: Float(recipe.normalizedStyleTone),
            styleColor: Float(recipe.normalizedStyleColor),
            stylePalette: Float(recipe.normalizedStylePalette),
            monochrome: profile.isMonochrome ? 1.0 : 0.0,
            styleFamily: familyCode,
            hasExternalSkinMask: hasSkin ? 1 : 0,
            hasExternalPersonMask: hasPerson ? 1 : 0,
            reserved0: 0,
            skinShiftA: Float(profile.oklabSkinShiftA),
            skinShiftB: Float(profile.oklabSkinShiftB),
            skinLumaBias: Float(profile.oklabSkinLumaBias),
            envShiftA: Float(profile.oklabEnvShiftA),
            envShiftB: Float(profile.oklabEnvShiftB),
            chromaScale: Float(profile.oklabChromaScale),
            midtoneContrast: Float(profile.oklabMidtoneContrast),
            blackLift: Float(profile.oklabBlackLift),
            highlightRoll: Float(profile.oklabHighlightRoll),
            shadowTintA: Float(profile.oklabShadowTintA),
            shadowTintB: Float(profile.oklabShadowTintB),
            highlightTintA: Float(profile.oklabHighlightTintA),
            highlightTintB: Float(profile.oklabHighlightTintB),
            skinProtection: Float(profile.skinProtection),
            skyShiftA: Float(profile.oklabSkyShiftA),
            skyShiftB: Float(profile.oklabSkyShiftB),
            inOffsetX: inOff.x,
            inOffsetY: inOff.y,
            skinOffsetX: skinOff.x,
            skinOffsetY: skinOff.y,
            personOffsetX: personOff.x,
            personOffsetY: personOff.y,
            midLift: Float(profile.oklabMidLift),
            skyLift: Float(profile.oklabSkyLift)
        )

        guard let encoder = cmdBuf.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inTex, index: 0)
        encoder.setTexture(skinTex, index: 1)
        encoder.setTexture(personTex, index: 2)
        encoder.setTexture(outTex, index: 3)
        encoder.setBytes(&uniforms, length: MemoryLayout<LuminaOklabStyleUniforms>.stride, index: 0)

        let w = outTex.width
        let h = outTex.height
        let tw = max(1, pipeline.threadExecutionWidth)
        let th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let threadsPerGroup = MTLSize(width: tw, height: th, depth: 1)
        let threadgroups = MTLSize(
            width: (w + tw - 1) / tw,
            height: (h + th - 1) / th,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        encoder.endEncoding()
    }
}

// MARK: - Layer 4: Lazy Tiled `CIImageProcessorKernel` for Soft Skin, Film Micro-Soft, Grain & Vignette

/// Executes `lumina_texture_grain_kernel` inside Core Image's lazy GPU tile graph with
/// resolution-proportional spatial ROI padding and full-image UV coordinates (seamless on 48MP tiles).
final class LuminaTextureGrainProcessorKernel: CIImageProcessorKernel {
    static let argRecipeKey = "recipe"
    static let argHasSkinMaskKey = "hasSkinMask"
    static let argFullExtentKey = "fullExtent"
    static let argSeedKey = "seed"
    static let argEffectiveGrainKey = "effectiveGrain"
    static let argHasBloomKey = "hasBloom"

    override class var outputFormat: CIFormat { .RGBAh }

    override class func formatForInput(at input: Int32) -> CIFormat {
        .RGBAh
    }

    override class func roi(forInput input: Int32, arguments: [String: Any]?, outputRect: CGRect) -> CGRect {
        guard input == 0,
              let recipe = arguments?[argRecipeKey] as? EditRecipe,
              let fullExtent = arguments?[argFullExtentKey] as? CGRect else {
            return outputRect
        }
        guard recipe.textureMode == .softSkin || recipe.textureMode == .film else {
            return outputRect
        }
        let minDim = min(fullExtent.width, fullExtent.height)
        let resStep = min(max(minDim / 720.0, 1.0), 6.0)
        let pad = ceil(resStep * 5.0)
        return outputRect.insetBy(dx: -pad, dy: -pad).intersection(fullExtent)
    }

    override class func process(
        with inputs: [CIImageProcessorInput]?,
        arguments: [String: Any]?,
        output: CIImageProcessorOutput
    ) throws {
        guard let inputs,
              inputs.count >= 3,
              let inTex = inputs[0].metalTexture,
              let skinTex = inputs[1].metalTexture,
              let bloomTex = inputs[2].metalTexture,
              let outTex = output.metalTexture,
              let cmdBuf = output.metalCommandBuffer,
              let pipeline = LuminaMetalKernelRegistry.shared.textureGrainPipeline,
              let recipe = arguments?[argRecipeKey] as? EditRecipe,
              let fullExtent = arguments?[argFullExtentKey] as? CGRect else {
            return
        }

        let textureCode: Int32
        switch recipe.textureMode {
        case .standard: textureCode = 0
        case .softSkin: textureCode = 1
        case .glow: textureCode = 2
        case .film: textureCode = 3
        }

        let hasSkin = (arguments?[argHasSkinMaskKey] as? Bool) ?? false
        let seed = (arguments?[argSeedKey] as? Float) ?? 1.0
        let effectiveGrain = (arguments?[argEffectiveGrainKey] as? Float) ?? 0.0
        let minDim = Float(min(fullExtent.width, fullExtent.height))
        let resStep = min(max(minDim / 720.0, 1.0), 6.0)

        let inRegion = inputs[0].region
        let outRegion = output.region
        let skinOff = texelOffset(output: outRegion, input: inputs[1].region)
        let bloomOff = texelOffset(output: outRegion, input: inputs[2].region)

        // Linear-light bloom gain & tint (BRILHO neutral, FILME red-amber halation)
        let hasBloom = (arguments?[argHasBloomKey] as? Bool) ?? false
        let isMono = recipe.styleID.profile.isMonochrome
        let t = Float(recipe.normalizedTextureIntensity)
        var bloomStrength: Float = 0
        var tint: (Float, Float, Float) = (1, 1, 1)
        if hasBloom {
            switch recipe.textureMode {
            case .glow:
                bloomStrength = t * 0.19
                tint = (1.0, 1.0, 0.96)
            case .film:
                bloomStrength = t * 0.24
                tint = isMono ? (0.55, 0.55, 0.55) : (1.0, 0.36, 0.14)
            case .standard, .softSkin:
                break
            }
        }

        var uniforms = LuminaTextureGrainUniforms(
            textureMode: textureCode,
            textureIntensity: Float(recipe.normalizedTextureIntensity),
            grainAmount: effectiveGrain,
            grainSize: Float(recipe.normalizedGrainSize),
            vignette: Float(recipe.vignette),
            seed: seed,
            monochrome: recipe.styleID.profile.isMonochrome ? 1.0 : 0.0,
            hasExternalSkinMask: hasSkin ? 1 : 0,
            fullWidth: Float(max(fullExtent.width, 1.0)),
            fullHeight: Float(max(fullExtent.height, 1.0)),
            tileOriginX: Float(outRegion.origin.x - fullExtent.origin.x),
            tileOriginY: Float(fullExtent.maxY - outRegion.maxY),
            inputOffsetX: Float(outRegion.origin.x - inRegion.origin.x),
            inputOffsetY: Float(inRegion.maxY - outRegion.maxY),
            resStep: resStep,
            pad0: 0,
            skinOffsetX: skinOff.x,
            skinOffsetY: skinOff.y,
            bloomOffsetX: bloomOff.x,
            bloomOffsetY: bloomOff.y,
            bloomStrength: bloomStrength,
            bloomTintR: tint.0,
            bloomTintG: tint.1,
            bloomTintB: tint.2
        )

        guard let encoder = cmdBuf.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inTex, index: 0)
        encoder.setTexture(skinTex, index: 1)
        encoder.setTexture(outTex, index: 2)
        encoder.setTexture(bloomTex, index: 3)
        encoder.setBytes(&uniforms, length: MemoryLayout<LuminaTextureGrainUniforms>.stride, index: 0)

        let w = outTex.width
        let h = outTex.height
        let tw = max(1, pipeline.threadExecutionWidth)
        let th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        let threadsPerGroup = MTLSize(width: tw, height: th, depth: 1)
        let threadgroups = MTLSize(
            width: (w + tw - 1) / tw,
            height: (h + th - 1) / th,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        encoder.endEncoding()
    }
}
