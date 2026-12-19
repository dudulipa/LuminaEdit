import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import UIKit

/// Quality tier for semantic segmentation mask synthesis.
public enum SemanticMaskQuality: String, Sendable {
    case preview
    case export
}

/// Source level that produced the semantic masks for the current photo.
public enum SemanticMaskLevel: String, Sendable {
    case embeddedMatte   // Level 1: Native AVSemanticSegmentationMatte from HEIC/ProRAW
    case visionFallback  // Level 2: On-device Vision person segmentation + Face feature exclusion
    case none            // Fallback to perceptual Oklab skin-hue prior in Metal shader
}

/// Cached 3-level semantic masks aligned to the source photo's coordinate extent.
public struct SemanticMaskSet: @unchecked Sendable {
    public let skinMask: CIImage?
    public let personMask: CIImage?
    public let backgroundMask: CIImage?
    public let level: SemanticMaskLevel

    public static let empty = SemanticMaskSet(
        skinMask: nil,
        personMask: nil,
        backgroundMask: nil,
        level: .none
    )
}

/// Immutable sendable box for passing `CIImage` into detached Vision worker tasks under Swift 6 strict concurrency.
private struct SendableMaskCIImage: @unchecked Sendable {
    let image: CIImage
}

/// Layer 2 — 3-Level Semantic Segmentation Engine with per-photo caching:
/// - Level 1: Embedded `AVSemanticSegmentationMatte` (`.skin`, `.hair`, `.teeth`, `.glasses`).
/// - Level 2: On-device `VNGeneratePersonSegmentationRequest` (`.balanced` / `.accurate`) + `CIDetector(CIDetectorTypeFace)`
///   excluding eyes, eyebrows, hair, teeth, and background with edge-aware feathering.
/// - Level 3: `backgroundMask = 1.0 - personMask` for clean Undertone vs. Mood separation.
public final class SemanticMaskEngine: @unchecked Sendable {
    public static let shared = SemanticMaskEngine()

    private let cacheLock = NSLock()
    private var cache: [String: SemanticMaskSet] = [:]
    private let ciContext: CIContext

    private init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        } else {
            self.ciContext = CIContext(options: [.cacheIntermediates: false])
        }
    }

    public func cachedMasks(for cacheKey: String, quality: SemanticMaskQuality = .preview) -> SemanticMaskSet? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache["\(cacheKey)_\(quality.rawValue)"]
    }

    public func clearCache() {
        cacheLock.lock()
        cache.removeAll()
        cacheLock.unlock()
    }

    /// Resolves and caches semantic masks for the given photo payload (Level 1 embedded -> Level 2 Vision + Face -> Level 3 Background).
    public func resolveMasks(
        for payload: IngestedPhotoPayload,
        cacheKey: String,
        quality: SemanticMaskQuality = .preview
    ) async -> SemanticMaskSet {
        let fullKey = "\(cacheKey)_\(quality.rawValue)"
        if let existing = cachedMasks(for: cacheKey, quality: quality) {
            return existing
        }

        let targetExtent = payload.ciImage.extent
        guard !targetExtent.isInfinite, !targetExtent.isEmpty else {
            return .empty
        }

        // Level 1: Native embedded AVSemanticSegmentationMatte (highest priority)
        if let embeddedSkin = payload.embeddedSkinMatte {
            let result = buildLevel1Masks(
                skinMatte: embeddedSkin,
                hairMatte: payload.embeddedHairMatte,
                teethMatte: payload.embeddedTeethMatte,
                glassesMatte: payload.embeddedGlassesMatte,
                targetExtent: targetExtent
            )
            store(result, forKey: fullKey)
            return result
        }

        // Level 2: On-device Vision person segmentation + Core Image Face detector fallback
        let imageBox = SendableMaskCIImage(image: payload.ciImage)
        let computed = await Task.detached(priority: quality == .export ? .userInitiated : .utility) { [weak self] () -> SemanticMaskSet in
            guard let self else { return .empty }
            return autoreleasepool {
                self.buildLevel2VisionMasks(source: imageBox.image, targetExtent: targetExtent, quality: quality)
            }
        }.value

        store(computed, forKey: fullKey)
        return computed
    }

    // MARK: - Level 1: Embedded Semantic Segmentation Mattes

    private func buildLevel1Masks(
        skinMatte: CIImage,
        hairMatte: CIImage?,
        teethMatte: CIImage?,
        glassesMatte: CIImage?,
        targetExtent: CGRect
    ) -> SemanticMaskSet {
        var skin = scaleMask(skinMatte, to: targetExtent)

        // Subtract hair, teeth, and glasses mattes from the skin matte so Soft Skin never blurs hair/teeth/frames
        for exclusion in [hairMatte, teethMatte, glassesMatte].compactMap({ $0 }) {
            let scaledExclusion = scaleMask(exclusion, to: targetExtent)
            skin = subtractMask(base: skin, exclusion: scaledExclusion, bounds: targetExtent)
        }

        // Subtle feather on skin boundaries
        let featherRadius = max(1.5, min(Float(max(targetExtent.width, targetExtent.height) * 0.0025), 10.0))
        let featheredSkin = featherMask(skin, radius: featherRadius, bounds: targetExtent)

        // Build approximate person mask by unioning skin + hair + glasses + teeth
        var person = skin
        if let hairMatte {
            person = maxMask(person, scaleMask(hairMatte, to: targetExtent), bounds: targetExtent)
        }
        if let teethMatte {
            person = maxMask(person, scaleMask(teethMatte, to: targetExtent), bounds: targetExtent)
        }
        if let glassesMatte {
            person = maxMask(person, scaleMask(glassesMatte, to: targetExtent), bounds: targetExtent)
        }
        let featheredPerson = featherMask(person, radius: featherRadius * 1.4, bounds: targetExtent)
        let background = invertMask(featheredPerson, bounds: targetExtent)

        return SemanticMaskSet(
            skinMask: featheredSkin,
            personMask: featheredPerson,
            backgroundMask: background,
            level: .embeddedMatte
        )
    }

    // MARK: - Level 2 & 3: Vision Person Segmentation + CIDetector Face Feature Exclusion

    private func buildLevel2VisionMasks(
        source: CIImage,
        targetExtent: CGRect,
        quality: SemanticMaskQuality
    ) -> SemanticMaskSet {
        // Work at an efficient proxy resolution for Vision inference, then upscale cleanly to targetExtent
        let analysisMaxEdge: CGFloat = (quality == .export) ? 1024 : 512
        let longEdge = max(targetExtent.width, targetExtent.height)
        let scale = longEdge > analysisMaxEdge ? (analysisMaxEdge / longEdge) : 1.0
        let analysisImage: CIImage
        if scale < 0.999 {
            analysisImage = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        } else {
            analysisImage = source
        }
        let analysisExtent = analysisImage.extent.integral
        guard !analysisExtent.isEmpty, !analysisExtent.isInfinite else { return .empty }

        // 1. VNGeneratePersonSegmentationRequest (.balanced for preview, .accurate for export)
        let personRequest = VNGeneratePersonSegmentationRequest()
        personRequest.qualityLevel = (quality == .export) ? .accurate : .balanced
        personRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(ciImage: analysisImage, options: [:])
        var personMaskSmall: CIImage?
        do {
            try handler.perform([personRequest])
            if let pixelBuffer = personRequest.results?.first?.pixelBuffer {
                let rawMask = CIImage(cvPixelBuffer: pixelBuffer)
                personMaskSmall = scaleMask(rawMask, to: analysisExtent)
            }
        } catch {
            personMaskSmall = nil
        }

        // 2. CIDetector(CIDetectorTypeFace) to detect face oval & exclude eyes, eyebrows, and mouth/teeth
        let detector = CIDetector(
            ofType: CIDetectorTypeFace,
            context: ciContext,
            options: [CIDetectorAccuracy: quality == .export ? CIDetectorAccuracyHigh : CIDetectorAccuracyLow]
        )
        let features = (detector?.features(in: analysisImage) as? [CIFaceFeature]) ?? []

        // If neither person segmentation nor faces exist, return empty so Metal uses its smooth Oklab skin-hue prior
        guard personMaskSmall != nil || !features.isEmpty else {
            return .empty
        }

        // Build feathered skin mask: personMask (or face region) intersected with YCbCr skin likelihood, minus eye/brow/mouth ovals
        let ycbcrSkin = buildYCbCrSkinLikelihoodMask(for: analysisImage, bounds: analysisExtent)
        var skinSmall: CIImage
        if let personMaskSmall {
            skinSmall = multiplyMasks(personMaskSmall, ycbcrSkin, bounds: analysisExtent)
        } else {
            skinSmall = ycbcrSkin
        }

        if !features.isEmpty,
           let exclusionOverlay = renderFaceFeatureExclusionMask(features: features, in: analysisExtent.size) {
            // Multiply skin mask by (1 - exclusionOverlay) so eyes, brows, and teeth remain razor sharp
            let keepMask = invertMask(exclusionOverlay, bounds: analysisExtent)
            skinSmall = multiplyMasks(skinSmall, keepMask, bounds: analysisExtent)
        }

        let smallFeather = max(1.5, Float(min(analysisExtent.width, analysisExtent.height) * 0.008))
        let featheredSkinSmall = featherMask(skinSmall, radius: smallFeather, bounds: analysisExtent)
        let fullSkinMask = scaleMask(featheredSkinSmall, to: targetExtent)

        let fullPersonMask: CIImage?
        let fullBackgroundMask: CIImage?
        if let personMaskSmall {
            let featheredPersonSmall = featherMask(personMaskSmall, radius: smallFeather * 1.2, bounds: analysisExtent)
            let scaledPerson = scaleMask(featheredPersonSmall, to: targetExtent)
            fullPersonMask = scaledPerson
            fullBackgroundMask = invertMask(scaledPerson, bounds: targetExtent)
        } else {
            fullPersonMask = nil
            fullBackgroundMask = nil
        }

        return SemanticMaskSet(
            skinMask: fullSkinMask,
            personMask: fullPersonMask,
            backgroundMask: fullBackgroundMask,
            level: .visionFallback
        )
    }

    /// Core Image approximation of skin likelihood to combine with Vision person segmentation (Level 2).
    private func buildYCbCrSkinLikelihoodMask(for image: CIImage, bounds: CGRect) -> CIImage {
        // Compute warm skin score: R > G > B and mid-luminance via color matrix + clamp
        let score = CIFilter.colorMatrix()
        score.inputImage = image
        // Skin tends to have strong R-B and R-G chroma separation
        score.rVector = CIVector(x: 1.9, y: -0.7, z: -0.9, w: 0)
        score.gVector = CIVector(x: 1.9, y: -0.7, z: -0.9, w: 0)
        score.bVector = CIVector(x: 1.9, y: -0.7, z: -0.9, w: 0)
        score.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        score.biasVector = CIVector(x: 0.08, y: 0.08, z: 0.08, w: 0)

        let raw = (score.outputImage ?? image).applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
        ]).cropped(to: bounds)
        return raw
    }

    /// Draws soft white ellipses over eyes, eyebrows, and mouth/teeth in Core Image bottom-left coordinate space.
    private func renderFaceFeatureExclusionMask(features: [CIFaceFeature], in size: CGSize) -> CIImage? {
        guard size.width >= 8, size.height >= 8 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let maskUIImage = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.setFillColor(UIColor.white.cgColor)

            for face in features {
                let faceW = face.bounds.width
                let faceH = face.bounds.height

                // Convert Core Image bottom-left Y to UIKit top-left Y
                func toUIKit(_ pt: CGPoint) -> CGPoint {
                    CGPoint(x: pt.x, y: size.height - pt.y)
                }

                if face.hasLeftEyePosition {
                    let pt = toUIKit(face.leftEyePosition)
                    // Eye + eyebrow exclusion ellipse
                    let eyeRect = CGRect(x: pt.x - faceW * 0.14, y: pt.y - faceH * 0.12, width: faceW * 0.28, height: faceH * 0.18)
                    cg.fillEllipse(in: eyeRect)
                }
                if face.hasRightEyePosition {
                    let pt = toUIKit(face.rightEyePosition)
                    let eyeRect = CGRect(x: pt.x - faceW * 0.14, y: pt.y - faceH * 0.12, width: faceW * 0.28, height: faceH * 0.18)
                    cg.fillEllipse(in: eyeRect)
                }
                if face.hasMouthPosition {
                    let pt = toUIKit(face.mouthPosition)
                    let mouthRect = CGRect(x: pt.x - faceW * 0.18, y: pt.y - faceH * 0.08, width: faceW * 0.36, height: faceH * 0.16)
                    cg.fillEllipse(in: mouthRect)
                }
            }
        }

        return CIImage(image: maskUIImage)?.cropped(to: CGRect(origin: .zero, size: size))
    }

    // MARK: - Mask Utilities (Strictly Finite Bounds)

    private func scaleMask(_ mask: CIImage, to targetExtent: CGRect) -> CIImage {
        let src = mask.extent
        guard !src.isInfinite, !src.isEmpty, src.width > 0, src.height > 0 else {
            return CIImage(color: .black).cropped(to: targetExtent)
        }
        let sx = targetExtent.width / src.width
        let sy = targetExtent.height / src.height
        return mask
            .transformed(by: CGAffineTransform(translationX: -src.origin.x, y: -src.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: targetExtent.origin.x, y: targetExtent.origin.y))
            .cropped(to: targetExtent)
    }

    private func featherMask(_ mask: CIImage, radius: Float, bounds: CGRect) -> CIImage {
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = mask.clampedToExtent()
        blur.radius = radius
        return (blur.outputImage ?? mask).cropped(to: bounds)
    }

    private func invertMask(_ mask: CIImage, bounds: CGRect) -> CIImage {
        let inv = CIFilter.colorInvert()
        inv.inputImage = mask
        return (inv.outputImage ?? mask).cropped(to: bounds)
    }

    private func multiplyMasks(_ a: CIImage, _ b: CIImage, bounds: CGRect) -> CIImage {
        let mul = CIFilter.multiplyCompositing()
        mul.inputImage = a
        mul.backgroundImage = b
        return (mul.outputImage ?? a).cropped(to: bounds)
    }

    private func maxMask(_ a: CIImage, _ b: CIImage, bounds: CGRect) -> CIImage {
        let maxF = CIFilter.maximumCompositing()
        maxF.inputImage = a
        maxF.backgroundImage = b
        return (maxF.outputImage ?? a).cropped(to: bounds)
    }

    private func subtractMask(base: CIImage, exclusion: CIImage, bounds: CGRect) -> CIImage {
        let keep = invertMask(exclusion, bounds: bounds)
        return multiplyMasks(base, keep, bounds: bounds)
    }

    private func store(_ masks: SemanticMaskSet, forKey key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cache.count > 16 {
            cache.removeAll()
        }
        cache[key] = masks
    }
}
