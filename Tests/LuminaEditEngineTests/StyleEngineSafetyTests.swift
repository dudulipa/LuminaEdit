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

    /// Grain must not clip wide-gamut colours: a Display P3 green has a negative red channel in extended sRGB.
    func testGrainKeepsWideGamutColours() {
        let p3Green = SIMD4<Float>(-0.2247, 1.0419, -0.0786, 1)
        let src = makeImage(width: 64, height: 64) { _, _ in p3Green }
        var r = recipe(.standard, texture: .standard)
        r.isGrainEnabled = true
        r.grainIntensity = 100
        let out = render(src, r)
        let meanRed = out.pixels.map(\.x).reduce(0, +) / Float(out.pixels.count)
        XCTAssertLessThan(meanRed, -0.15, "grain clipped the P3 green's negative red channel: \(meanRed)")
    }

    /// Sharpening scales with the image so the saved photo matches the ~1500 px editor preview.
    func testSharpenRadiusScalesWithResolution() {
        XCTAssertEqual(ImagePipeline.sharpenRadius(for: CGRect(x: 0, y: 0, width: 1500, height: 1125)), 1.6, accuracy: 0.001)
        XCTAssertEqual(ImagePipeline.sharpenRadius(for: CGRect(x: 0, y: 0, width: 6000, height: 4500)), 6.4, accuracy: 0.001)
    }

    /// HDR export writes a fresh gain map built from the edited picture: reading the file back as HDR
    /// must give brightness above SDR white, and the SDR base must not be a hard clip of the highlights.
    func testHDRExportKeepsHighlightsAndWritesGainMap() throws {
        let size = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: size.width, y: 0),
            "inputColor0": CIColor(red: 0.05, green: 0.05, blue: 0.05),
            "inputColor1": CIColor(red: 3.0, green: 3.0, blue: 3.0, alpha: 1, colorSpace: pipeline.workingColorSpace)!
        ])!.outputImage!.cropped(to: size)
        let originalGainMap = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        let payload = IngestedPhotoPayload(ciImage: gradient, hdrGainMap: originalGainMap, isHDR: true)

        for format in [ExportFormat.heic, ExportFormat.jpeg] {
            let url = try ExportService.exportToTemporaryFileSync(payload: payload, recipe: .neutral, masks: nil, format: format)
            defer { try? FileManager.default.removeItem(at: url) }

            let hdr = try XCTUnwrap(CIImage(contentsOf: url, options: [.expandToHDR: true]), "\(format)")
            let sdr = try XCTUnwrap(CIImage(contentsOf: url), "\(format)")
            let hdrPeak = peak(of: hdr)
            XCTAssertGreaterThan(hdrPeak, 1.3, "\(format): no HDR brightness came back (peak \(hdrPeak))")

            // 60% along the ramp the HDR value is ~1.8; a clipped base would already be pure white there.
            let sdrAt60 = sample(sdr, x: size.width * 0.6, y: size.height * 0.5)
            XCTAssertLessThan(sdrAt60, 0.99, "\(format): SDR base hard-clips highlights (\(sdrAt60))")
        }
    }

    /// The saved photo keeps the original capture date and location instead of "today, no place".
    func testExportKeepsCaptureDateAndLocation() throws {
        let src = CIImage(color: CIColor(red: 0.4, green: 0.3, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 300))
        let metadata: [String: Any] = [
            kCGImagePropertyOrientation as String: 6,
            kCGImagePropertyExifDictionary as String: [
                kCGImagePropertyExifDateTimeOriginal as String: "2026:12:01 10:20:30",
                kCGImagePropertyExifPixelXDimension as String: 4032
            ],
            kCGImagePropertyGPSDictionary as String: [
                kCGImagePropertyGPSLatitude as String: 22.9068,
                kCGImagePropertyGPSLatitudeRef as String: "S",
                kCGImagePropertyGPSLongitude as String: 43.1729,
                kCGImagePropertyGPSLongitudeRef as String: "W"
            ]
        ]
        let payload = IngestedPhotoPayload(ciImage: src, sourceMetadata: metadata)
        for format in [ExportFormat.heic, ExportFormat.jpeg] {
            let url = try ExportService.exportToTemporaryFileSync(payload: payload, recipe: .neutral, masks: nil, format: format)
            defer { try? FileManager.default.removeItem(at: url) }
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
            let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
            XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String, "2026:12:01 10:20:30", "\(format)")
            let gps = props[kCGImagePropertyGPSDictionary as String] as? [String: Any]
            XCTAssertEqual(gps?[kCGImagePropertyGPSLatitudeRef as String] as? String, "S", "\(format)")
            XCTAssertEqual((props[kCGImagePropertyOrientation as String] as? Int) ?? 1, 1, "\(format): pixels are already upright")
        }
    }

    /// Temporary diagnostics: which gain-map flavours the simulator writes and reads back.
    func testZZDiagnoseGainMapSupport() throws {
        let size = CGRect(x: 0, y: 0, width: 600, height: 400)
        let hdr = CIImage(color: CIColor(red: 2.5, green: 2.5, blue: 2.5, alpha: 1, colorSpace: pipeline.workingColorSpace)!).cropped(to: size)
        let sdr = CIImage(color: CIColor(red: 0.9, green: 0.9, blue: 0.9)).cropped(to: size)
        let gain = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 150, height: 100))
        let variants: [(String, [CIImageRepresentationOption: Any])] = [
            ("hdrImage", [.hdrImage: hdr]),
            ("hdrImage+headroom", [.hdrImage: hdr, CIImageRepresentationOption(rawValue: "kCIImageRepresentationHDRHeadroom"): 2.5]),
            ("hdrGainMapImage", [.hdrGainMapImage: gain])
        ]
        for (name, opts) in variants {
            for ext in ["heic", "jpg"] {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("diag_\(name)_\(UUID().uuidString).\(ext)")
                defer { try? FileManager.default.removeItem(at: url) }
                do {
                    if ext == "heic" {
                        try pipeline.ciContext.writeHEIFRepresentation(of: sdr, to: url, format: .RGBA8, colorSpace: pipeline.displayColorSpace, options: opts)
                    } else {
                        try pipeline.ciContext.writeJPEGRepresentation(of: sdr, to: url, colorSpace: pipeline.displayColorSpace, options: opts)
                    }
                } catch {
                    print("GAINMAP-DIAG \(name) \(ext): write error \(error)")
                    continue
                }
                let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
                let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap) != nil
                let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil
                let expanded = CIImage(contentsOf: url, options: [.expandToHDR: true]).map { peak(of: $0) } ?? -1
                let headroom = CIImage(contentsOf: url, options: [.expandToHDR: true])?.contentHeadroom ?? -1
                print("GAINMAP-DIAG \(name) \(ext): iso=\(iso) apple=\(apple) expandedPeak=\(expanded) headroom=\(headroom)")
            }
        }
    }

    private func peak(of image: CIImage) -> Float {
        let filter = CIFilter(name: "CIAreaMaximum", parameters: [
            kCIInputImageKey: image,
            kCIInputExtentKey: CIVector(cgRect: image.extent)
        ])!
        var px = [Float](repeating: 0, count: 4)
        pipeline.ciContext.render(filter.outputImage!, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: pipeline.workingColorSpace)
        return max(px[0], max(px[1], px[2]))
    }

    /// Display-referred (gamma-encoded Display P3) value of one pixel, 0...1.
    private func sample(_ image: CIImage, x: CGFloat, y: CGFloat) -> Float {
        var px = [Float](repeating: 0, count: 4)
        let rect = CGRect(x: image.extent.minX + x, y: image.extent.minY + y, width: 1, height: 1)
        pipeline.ciContext.render(image.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY)), toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: pipeline.displayColorSpace)
        return max(px[0], max(px[1], px[2]))
    }
}
