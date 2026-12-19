import XCTest
import CoreImage
import ImageIO
@testable import LuminaEdit
import LuminaEditShared

/// Runs the real Core Image + Metal pipeline (host app, simulator GPU) on HDR / wide-gamut pixels.
/// Guards against the solarization bug: bright skies turning brown with white halos around foliage.
final class StyleEngineSafetyTests: XCTestCase {
    private let pipeline = ImagePipeline.shared
    private let textureModes: [PhotoTextureMode] = [.standard, .glow, .film, .softSkin]

    override func setUp() {
        super.setUp()
        // Without the Metal kernels the pipeline silently falls back and these tests would prove nothing.
        XCTAssertNotNil(LuminaMetalKernelRegistry.shared.oklabStylePipeline)
        XCTAssertNotNil(LuminaMetalKernelRegistry.shared.textureGrainPipeline)
    }

    // MARK: - Helpers

    private func makeImage(width: Int, height: Int, _ pixel: (Int, Int) -> SIMD4<Float>) -> CIImage {
        var data = [Float]()
        data.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let p = pixel(x, y)
                data += [p.x, p.y, p.z, p.w]
            }
        }
        let bytes = data.withUnsafeBufferPointer { Data(buffer: $0) }
        return CIImage(
            bitmapData: bytes,
            bytesPerRow: width * 16,
            size: CGSize(width: width, height: height),
            format: .RGBAf,
            colorSpace: pipeline.workingColorSpace
        )
    }

    /// Renders through the full pipeline and reads back linear extended-sRGB floats (row-major, top row first).
    private func render(_ source: CIImage, _ recipe: EditRecipe) -> (pixels: [SIMD4<Float>], width: Int) {
        let out = pipeline.renderCIImage(source: source, recipe: recipe, masks: nil, applyGeometry: true, includeMetalPost: true)
        let w = Int(out.extent.width)
        let h = Int(out.extent.height)
        var buf = [Float](repeating: 0, count: w * h * 4)
        pipeline.ciContext.render(
            out,
            toBitmap: &buf,
            rowBytes: w * 16,
            bounds: out.extent,
            format: .RGBAf,
            colorSpace: pipeline.workingColorSpace
        )
        let pixels = (0..<(w * h)).map { SIMD4<Float>(buf[$0 * 4], buf[$0 * 4 + 1], buf[$0 * 4 + 2], buf[$0 * 4 + 3]) }
        return (pixels, w)
    }

    private func luma(_ p: SIMD4<Float>) -> Float { 0.2126 * p.x + 0.7152 * p.y + 0.0722 * p.z }

    private func recipe(_ style: PhotographicStyleID, texture: PhotoTextureMode, intensity: Double = 100) -> EditRecipe {
        var r = EditRecipe.neutral
        r.applyStyle(style)
        r.textureMode = texture
        r.textureIntensity = texture == .standard ? 0 : intensity
        r.isGrainEnabled = false
        return r
    }

    /// Sky-blue ramp 0 → 3.0 (HDR), e.g. column 255 = (2.4, 2.6, 3.0).
    private lazy var skyRamp: CIImage = makeImage(width: 256, height: 8) { x, _ in
        let v = Float(x) / 255.0 * 3.0
        return SIMD4<Float>(v * 0.8, v * 0.8667, v, 1)
    }

    // MARK: - Tests

    func testStandardIsBitExactBypass() {
        let src = makeImage(width: 64, height: 4) { x, _ in
            x == 0 ? SIMD4<Float>(-0.15, 0.85, 1.15, 1) : SIMD4<Float>(Float(x) / 21.0, Float(x) / 25.0, Float(x) / 30.0, 1)
        }
        let input = render(src, EditRecipe.neutral)
        var palette0 = recipe(.amber, texture: .standard)
        palette0.stylePalette = 0
        let output = render(src, palette0)
        for (a, b) in zip(input.pixels, output.pixels) {
            let tol = 0.003 * max(1, abs(a.x), abs(a.y), abs(a.z))
            XCTAssertEqual(a.x, b.x, accuracy: tol)
            XCTAssertEqual(a.y, b.y, accuracy: tol)
            XCTAssertEqual(a.z, b.z, accuracy: tol)
        }
        // PADRÃO with neutral pad must not touch the source at all
        let ramp = render(skyRamp, EditRecipe.neutral)
        for x in 0..<ramp.width {
            let v = Float(x) / 255.0 * 3.0
            XCTAssertEqual(ramp.pixels[ramp.width * 4 + x].z, v, accuracy: 0.003 * max(1, v))
        }
    }

    func testHDRRampStaysFiniteAndMonotonicForEveryStyleAndTexture() {
        // nil = the style's own defaults; otherwise extreme Tom/Cor corners at full palette
        let pads: [(tone: Double, color: Double)?] = [nil, (-50, -50), (50, 50)]
        for style in PhotographicStyleID.allCases {
            for mode in textureModes {
                for pad in pads {
                    var r = recipe(style, texture: mode)
                    if let pad {
                        r.styleTone = pad.tone
                        r.styleColor = style.profile.isMonochrome ? 0 : pad.color
                        r.stylePalette = 100
                    }
                    let out = render(skyRamp, r)
                    let row = Array(out.pixels[(out.width * 4)..<(out.width * 5)])
                    let label = "\(style.rawValue)+\(mode) pad=\(String(describing: pad))"
                    for p in row {
                        XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite, "non-finite in \(label)")
                    }
                    for x in 1..<row.count {
                        let prev = luma(row[x - 1])
                        let cur = luma(row[x])
                        if cur < prev - 0.004 * max(1, prev) {
                            XCTFail("luminance inverted at x=\(x) (\(prev) -> \(cur)) in \(label)")
                            break
                        }
                    }
                    // A 3.0 sky must never end up darker than a 0.9 midtone
                    XCTAssertGreaterThan(luma(row[255]), luma(row[77]), label)
                }
            }
        }
    }

    func testBrightSkyBehindFoliageNeverSolarizes() {
        // Right half HDR sky with thin dark "leaf" lines, left half dark foliage
        let src = makeImage(width: 192, height: 48) { x, y in
            let leaf = x < 96 || (x % 9 == 0) || (y % 13 == 0 && x < 140)
            return leaf ? SIMD4<Float>(0.03, 0.05, 0.02, 1) : SIMD4<Float>(2.4, 2.6, 3.0, 1)
        }
        let cases: [(PhotographicStyleID, PhotoTextureMode, Double)] = [
            (.roseGold, .glow, 30), (.roseGold, .glow, 100), (.amber, .glow, 100),
            (.dramatic, .film, 100), (.starkBW, .film, 100), (.luminous, .glow, 100)
        ]
        for (style, mode, intensity) in cases {
            let out = render(src, recipe(style, texture: mode, intensity: intensity))
            for y in 0..<48 {
                for x in 96..<192 {
                    let leaf = (x % 9 == 0) || (y % 13 == 0 && x < 140)
                    guard !leaf else { continue }
                    let p = out.pixels[y * out.width + x]
                    XCTAssertGreaterThanOrEqual(min(p.x, p.y, p.z), 1.0, "sky darkened/solarized at (\(x),\(y)) \(style.rawValue)+\(mode) \(intensity): \(p)")
                    if min(p.x, p.y, p.z) < 1.0 { return }
                }
            }
        }
    }

    func testPureWhiteAndBlackStayNeutral() {
        let src = makeImage(width: 32, height: 4) { x, _ in x < 16 ? SIMD4<Float>(1, 1, 1, 1) : SIMD4<Float>(0, 0, 0, 1) }
        for style in PhotographicStyleID.allCases {
            let out = render(src, recipe(style, texture: .standard))
            for p in [out.pixels[out.width + 8], out.pixels[out.width + 24]] {
                XCTAssertLessThan(abs(p.x - p.z), 0.02, "\(style.rawValue) tints endpoint: \(p)")
                XCTAssertLessThan(abs(p.x - p.y), 0.02, "\(style.rawValue) tints endpoint: \(p)")
            }
        }
    }

    func testWideGamutAndGrainStayFinite() {
        let samples: [SIMD4<Float>] = [
            SIMD4<Float>(-0.15, 0.85, 1.15, 1), SIMD4<Float>(2.4, 2.6, 3.0, 1), SIMD4<Float>(0, 0, 0, 1), SIMD4<Float>(1, 1, 1, 1), SIMD4<Float>(6, 0.2, -0.05, 1)
        ]
        let src = makeImage(width: 40, height: 8) { x, _ in samples[x / 8] }
        for style in PhotographicStyleID.allCases {
            for mode in textureModes {
                var r = recipe(style, texture: mode)
                r.isGrainEnabled = true
                r.vignette = -0.5
                for p in render(src, r).pixels {
                    XCTAssertTrue(p.x.isFinite && p.y.isFinite && p.z.isFinite, "\(style.rawValue)+\(mode)+grain: \(p)")
                }
            }
        }
    }

    /// Reference-capture behaviour: B&W styles are fully monochrome at their default palette,
    /// and colour styles move a saturated red far less than a neutral grey.
    func testMonochromeIsNeutralAndSaturatedColorsKeepLightness() {
        let red = SIMD4<Float>(0.62, 0.07, 0.05, 1)
        let grey = SIMD4<Float>(0.18, 0.18, 0.18, 1)
        let src = makeImage(width: 32, height: 4) { x, _ in x < 16 ? red : grey }
        let base = render(src, recipe(.standard, texture: .standard))
        for style in PhotographicStyleID.allCases where style != .standard {
            let out = render(src, recipe(style, texture: .standard))
            let r = out.pixels[out.width + 8]
            let g = out.pixels[out.width + 24]
            if style.profile.isMonochrome {
                XCTAssertLessThan(abs(r.x - r.z), 0.01, "\(style.rawValue) leaks colour: \(r)")
                XCTAssertGreaterThan(luma(r), luma(base.pixels[base.width + 8]), "\(style.rawValue) should brighten reds like an orange filter")
            } else {
                let dRed = abs(luma(r) - luma(base.pixels[base.width + 8]))
                let dGrey = abs(luma(g) - luma(base.pixels[base.width + 24]))
                XCTAssertLessThanOrEqual(dRed, dGrey + 0.015, "\(style.rawValue) relights saturated red more than grey")
            }
        }
    }

    /// Full 48 MP export through the real tiled export context, HEIC (with gain map) and JPEG,
    /// with the heaviest textures on. Catches crashes in the render/write path before they reach a device.
    func testFullResolution48MPExportWritesDecodableFile() throws {
        let size = CGRect(x: 0, y: 0, width: 8000, height: 6000)
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: 0, y: size.height),
            "inputColor0": CIColor(red: 0.05, green: 0.04, blue: 0.08),
            "inputColor1": CIColor(red: 2.2, green: 2.0, blue: 1.6, alpha: 1, colorSpace: pipeline.workingColorSpace)!
        ])!.outputImage!.cropped(to: size)
        let gainMap = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 2016, height: 1512))
        let payload = IngestedPhotoPayload(ciImage: gradient, hdrGainMap: gainMap, isHDR: true)

        let cases: [(PhotographicStyleID, PhotoTextureMode, ExportFormat)] = [
            (.dramatic, .film, .heic),
            (.gold, .softSkin, .jpeg),
            (.roseGold, .glow, .heic)
        ]
        for (style, texture, format) in cases {
            var r = recipe(style, texture: texture, intensity: 80)
            r.isGrainEnabled = true
            let url = try ExportService.exportToTemporaryFileSync(payload: payload, recipe: r, masks: nil, format: format)
            defer { try? FileManager.default.removeItem(at: url) }
            let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "\(style)+\(texture) wrote no image")
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
            XCTAssertGreaterThanOrEqual(props[kCGImagePropertyPixelWidth] as? Int ?? 0, 7900, "\(style)+\(texture) \(format)")
            XCTAssertGreaterThanOrEqual(props[kCGImagePropertyPixelHeight] as? Int ?? 0, 5900, "\(style)+\(texture) \(format)")
        }
    }
}
