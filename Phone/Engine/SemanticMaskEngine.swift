import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import UIKit
import LuminaEditShared

/// Skin mask of one photo, aligned to its upright extent. `skinMask == nil` means "nobody in the picture":
/// the style and texture kernels then treat skin as exactly 0.
public struct SemanticMaskSet: @unchecked Sendable {
    public let skinMask: CIImage?

    public init(skinMask: CIImage?) {
        self.skinMask = skinMask
    }

    public static let empty = SemanticMaskSet(skinMask: nil)
}

/// Layer 2 — skin segmentation, computed once per photo in the background and cached:
/// 1. the `AVSemanticSegmentationMatte` saved in the HEIC/ProRAW (skin minus hair, teeth and glasses), or
/// 2. Vision person segmentation (or the detected face ovals) multiplied by an Oklab skin likelihood.
/// Eyes, eyebrows and mouth are always cut out so PELE SUAVE never blurs them.
public final class SemanticMaskEngine: @unchecked Sendable {
    public static let shared = SemanticMaskEngine()

    /// Long edge of the analysis bitmap. The viewport and the 48 MP export share this one mask.
    private static let analysisEdge: CGFloat = 1024
    /// Below this share of the frame Vision is reporting noise, not a person.
    private static let minimumPersonCoverage = 0.002

    private let cacheLock = NSLock()
    private var cache: [String: SemanticMaskSet] = [:]

    private init() {}

    private func cachedMasks(for key: String) -> SemanticMaskSet? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache[key]
    }

    private func store(_ masks: SemanticMaskSet, forKey key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cache.count > 24 {
            cache.removeAll()
        }
        cache[key] = masks
    }

    public func resolveMasks(for payload: IngestedPhotoPayload, cacheKey: String) async -> SemanticMaskSet {
        if let existing = cachedMasks(for: cacheKey) {
            return existing
        }
        let computed = await Task.detached(priority: .userInitiated) { [self] in
            autoreleasepool { computeMasks(for: payload) }
        }.value
        store(computed, forKey: cacheKey)
        return computed
    }

    /// Synchronous worker (call off the main thread). The returned mask is a small bitmap, so dragging a slider
    /// never runs segmentation, face detection or a full-resolution decode again.
    func computeMasks(for payload: IngestedPhotoPayload) -> SemanticMaskSet {
        let pipeline = ImagePipeline.shared
        let targetExtent = payload.ciImage.extent
        guard !targetExtent.isInfinite, !targetExtent.isEmpty else { return .empty }

        let analysis = pipeline.materialize(pipeline.makePreviewProxy(from: payload.ciImage, maxLongEdge: Self.analysisEdge))
        let bounds = analysis.extent
        guard !bounds.isInfinite, bounds.width >= 8, bounds.height >= 8 else { return .empty }

        let detector = CIDetector(
            ofType: CIDetectorTypeFace,
            context: pipeline.ciContext,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let faces = (detector?.features(in: analysis) as? [CIFaceFeature]) ?? []

        var skin: CIImage
        if let matte = payload.embeddedSkinMatte {
            skin = scaleMask(matte, to: bounds)
            for exclusion in [payload.embeddedHairMatte, payload.embeddedTeethMatte, payload.embeddedGlassesMatte].compactMap({ $0 }) {
                skin = multiply(skin, invert(scaleMask(exclusion, to: bounds), bounds: bounds), bounds: bounds)
            }
        } else if let person = personMask(in: analysis, bounds: bounds) {
            skin = multiply(person, skinLikelihood(of: analysis, bounds: bounds), bounds: bounds)
        } else if !faces.isEmpty, let ovals = faceOvals(faces, size: bounds.size) {
            skin = multiply(ovals, skinLikelihood(of: analysis, bounds: bounds), bounds: bounds)
        } else {
            return .empty
        }

        if !faces.isEmpty, let features = faceFeatures(faces, size: bounds.size) {
            skin = multiply(skin, invert(features, bounds: bounds), bounds: bounds)
        }

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = skin.clampedToExtent()
        blur.radius = max(1.5, Float(min(bounds.width, bounds.height) * 0.004))
        let feathered = (blur.outputImage ?? skin).cropped(to: bounds)

        return SemanticMaskSet(skinMask: scaleMask(pipeline.materialize(feathered), to: targetExtent))
    }

    // MARK: - Vision

    /// `nil` when Vision is unavailable or finds nobody.
    private func personMask(in image: CIImage, bounds: CGRect) -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try VNImageRequestHandler(ciImage: image, options: [:]).perform([request])
        } catch {
            return nil
        }
        guard let buffer = request.results?.first?.pixelBuffer,
              Self.coverage(of: buffer) >= Self.minimumPersonCoverage else { return nil }
        // Mask values are data, not colour: skip colour matching or 0.5 would arrive as 0.21
        return scaleMask(CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()]), to: bounds)
    }

    /// Share of the pixels that are more likely person than background.
    private static func coverage(of buffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0 else { return 0 }
        var hits = 0
        for y in 0..<height {
            let row = UnsafeRawBufferPointer(start: base + y * rowBytes, count: width)
            for value in row where value > 127 {
                hits += 1
            }
        }
        return Double(hits) / Double(width * height)
    }

    // MARK: - Skin Likelihood

    /// Oklab skin likelihood as a 3D lookup table. Entries are sRGB-encoded so the mask reads back linearly.
    private static let skinCubeSize = 33
    private static let skinCube: Data = {
        let n = skinCubeSize
        var values = [Float]()
        values.reserveCapacity(n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let scale = Double(n - 1)
                    let p = Oklab.skinLikelihood(srgb: (Double(r) / scale, Double(g) / scale, Double(b) / scale))
                    let v = Float(p <= 0.0031308 ? p * 12.92 : 1.055 * pow(p, 1 / 2.4) - 0.055)
                    values += [v, v, v, 1]
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }()

    private func skinLikelihood(of image: CIImage, bounds: CGRect) -> CIImage {
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = Float(Self.skinCubeSize)
        cube.cubeData = Self.skinCube
        cube.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        return (cube.outputImage ?? CIImage(color: .black)).cropped(to: bounds)
    }

    // MARK: - Face Geometry

    private func faceOvals(_ faces: [CIFaceFeature], size: CGSize) -> CIImage? {
        drawMask(size: size) { cg in
            for face in faces {
                let box = face.bounds
                cg.fillEllipse(in: CGRect(x: box.minX, y: size.height - box.maxY, width: box.width, height: box.height)
                    .insetBy(dx: 0, dy: -box.height * 0.08))
            }
        }
    }

    /// Eyes + eyebrows and mouth.
    private func faceFeatures(_ faces: [CIFaceFeature], size: CGSize) -> CIImage? {
        drawMask(size: size) { cg in
            for face in faces {
                let w = face.bounds.width
                let h = face.bounds.height
                func ellipse(_ point: CGPoint, dx: CGFloat, up: CGFloat, down: CGFloat) {
                    // Core Image is y-up, UIKit y-down
                    let y = size.height - point.y
                    cg.fillEllipse(in: CGRect(x: point.x - w * dx, y: y - h * up, width: w * dx * 2, height: h * (up + down)))
                }
                if face.hasLeftEyePosition { ellipse(face.leftEyePosition, dx: 0.14, up: 0.12, down: 0.06) }
                if face.hasRightEyePosition { ellipse(face.rightEyePosition, dx: 0.14, up: 0.12, down: 0.06) }
                if face.hasMouthPosition { ellipse(face.mouthPosition, dx: 0.18, up: 0.08, down: 0.08) }
            }
        }
    }

    /// White shapes on black, in UIKit coordinates.
    private func drawMask(size: CGSize, _ draw: (CGContext) -> Void) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.setFillColor(UIColor.white.cgColor)
            draw(cg)
        }
        return CIImage(image: image)?.cropped(to: CGRect(origin: .zero, size: size))
    }

    // MARK: - Mask Utilities (finite bounds)

    private func scaleMask(_ mask: CIImage, to target: CGRect) -> CIImage {
        let src = mask.extent
        guard !src.isInfinite, !src.isEmpty else {
            return CIImage(color: .black).cropped(to: target)
        }
        return mask
            .transformed(by: CGAffineTransform(translationX: -src.minX, y: -src.minY))
            .transformed(by: CGAffineTransform(scaleX: target.width / src.width, y: target.height / src.height))
            .transformed(by: CGAffineTransform(translationX: target.minX, y: target.minY))
            .cropped(to: target)
    }

    private func invert(_ mask: CIImage, bounds: CGRect) -> CIImage {
        let filter = CIFilter.colorInvert()
        filter.inputImage = mask
        return (filter.outputImage ?? mask).cropped(to: bounds)
    }

    private func multiply(_ a: CIImage, _ b: CIImage, bounds: CGRect) -> CIImage {
        let filter = CIFilter.multiplyCompositing()
        filter.inputImage = a
        filter.backgroundImage = b
        return (filter.outputImage ?? a).cropped(to: bounds)
    }
}
