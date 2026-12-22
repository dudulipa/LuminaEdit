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
    private func render(_ source: CIImage, _ recipe: EditRecipe, masks: SemanticMaskSet? = nil) -> (pixels: [SIMD4<Float>], width: Int) {
        let out = pipeline.renderCIImage(source: source, recipe: recipe, masks: masks, applyGeometry: true, includeMetalPost: true)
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

    /// RAW (edited with HDR headroom): export writes a fresh ISO 21496-1 gain map built from the edited picture,
    /// and the SDR base must not be a hard clip of the highlights.
    /// The simulator does not expand gain maps on read, so the HDR brightness itself is checked on device.
    func testHDRExportKeepsHighlightsAndWritesGainMap() throws {
        let size = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: size.width, y: 0),
            "inputColor0": CIColor(red: 0.05, green: 0.05, blue: 0.05),
            "inputColor1": CIColor(red: 3.0, green: 3.0, blue: 3.0, alpha: 1, colorSpace: pipeline.workingColorSpace)!
        ])!.outputImage!.cropped(to: size)
        let originalGainMap = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        let payload = IngestedPhotoPayload(ciImage: gradient, hdrGainMap: originalGainMap, isHDR: true, isRAW: true)

        for format in [ExportFormat.heic, ExportFormat.jpeg] {
            let url = try ExportService.exportToTemporaryFileSync(payload: payload, recipe: .neutral, masks: nil, format: format)
            defer { try? FileManager.default.removeItem(at: url) }

            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "\(format)")
            XCTAssertNotNil(
                CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeISOGainMap),
                "\(format): no gain map built from the edited HDR image"
            )
            let sdr = try XCTUnwrap(CIImage(contentsOf: url), "\(format)")

            // 60% along the ramp the HDR value is ~1.8; a clipped base would already be pure white there.
            let sdrAt60 = sample(sdr, x: size.width * 0.6, y: size.height * 0.5)
            XCTAssertLessThan(sdrAt60, 0.99, "\(format): SDR base hard-clips highlights (\(sdrAt60))")
        }
    }

    /// HEIC/JPEG are edited on their SDR base: the saved SDR picture is the edit as shown (no tone mapping),
    /// and the original gain map follows the crop onto the exported image.
    func testSDRGainMapExportKeepsEditedBaseAndAlignsGainMap() throws {
        let src = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 1200, height: 800))
        let gainMap = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        var cropped = EditRecipe.neutral
        cropped.cropRect.width = 0.5
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 800)
        XCTAssertEqual(ExportService.alignedGainMap(gainMap, to: bounds, recipe: cropped, pipeline: pipeline).extent, bounds)

        let payload = IngestedPhotoPayload(ciImage: src, hdrGainMap: gainMap, isHDR: true)
        for format in [ExportFormat.heic, ExportFormat.jpeg] {
            let url = try ExportService.exportToTemporaryFileSync(payload: payload, recipe: .neutral, masks: nil, format: format)
            defer { try? FileManager.default.removeItem(at: url) }
            let sdr = try XCTUnwrap(CIImage(contentsOf: url), "\(format)")
            let expected = sample(src, x: 600, y: 400)
            XCTAssertEqual(sample(sdr, x: 600, y: 400), expected, accuracy: 0.02, "\(format): SDR base changed")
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

    /// Neutral ramp 0 → 3.0 and Display P3 colours outside sRGB, every style with every texture at 100.
    func testNeutralAndWideGamutRampsStayFiniteAndMonotonic() {
        let grey = makeImage(width: 256, height: 8) { x, _ in
            let v = Float(x) / 255 * 3
            return SIMD4<Float>(v, v, v, 1)
        }
        let p3 = makeImage(width: 256, height: 8) { x, _ in
            let v = Float(x) / 255 * 3
            return SIMD4<Float>(-0.2247 * v, 1.0419 * v, -0.0786 * v, 1)
        }
        for style in PhotographicStyleID.allCases {
            for mode in textureModes {
                for (name, source) in [("grey", grey), ("p3", p3)] {
                    let out = render(source, recipe(style, texture: mode))
                    let row = Array(out.pixels[(out.width * 4)..<(out.width * 5)])
                    XCTAssertTrue(row.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(style)+\(mode) \(name)")
                    for x in 1..<row.count where luma(row[x]) < luma(row[x - 1]) - 0.004 * max(1, luma(row[x - 1])) {
                        XCTFail("\(style)+\(mode) \(name): inverted at \(x) (\(luma(row[x - 1])) -> \(luma(row[x])))")
                        break
                    }
                }
            }
        }
    }

    /// Pure black stays black and pure white stays neutral white with every texture at full strength.
    func testEndpointsSurviveEveryTexture() {
        for value: Float in [0, 1] {
            let src = makeImage(width: 48, height: 48) { _, _ in SIMD4<Float>(value, value, value, 1) }
            for style in PhotographicStyleID.allCases {
                for mode in textureModes {
                    let out = render(src, recipe(style, texture: mode))
                    let p = out.pixels[out.width * 24 + 24]
                    let label = "\(style)+\(mode) on \(value): \(p)"
                    XCTAssertLessThan(max(p.x, p.y, p.z) - min(p.x, p.y, p.z), 0.03, label)
                    if value == 0 {
                        XCTAssertLessThan(max(p.x, p.y, p.z), 0.012, label)
                    } else {
                        XCTAssertGreaterThan(min(p.x, p.y, p.z), 0.93, label)
                    }
                }
            }
        }
    }

    /// Skin-coloured sand with nobody in the picture: PELE SUAVE must not touch it.
    func testSoftSkinDoesNothingWithoutAPerson() {
        let sand = makeImage(width: 64, height: 64) { x, y in
            (x / 2 + y / 2).isMultiple(of: 2) ? SIMD4<Float>(0.62, 0.36, 0.24, 1) : SIMD4<Float>(0.57, 0.33, 0.22, 1)
        }
        let plain = render(sand, .neutral)
        let soft = render(sand, recipe(.standard, texture: .softSkin))
        for (a, b) in zip(plain.pixels, soft.pixels) {
            XCTAssertEqual(a.x, b.x, accuracy: 0.001)
        }

        let skin = SemanticMaskSet(skinMask: CIImage(color: .white).cropped(to: sand.extent))
        let smoothed = render(sand, recipe(.standard, texture: .softSkin), masks: skin)
        let difference = zip(plain.pixels, smoothed.pixels).map { abs($0.x - $1.x) }.max() ?? 0
        XCTAssertGreaterThan(difference, 0.003, "PELE SUAVE has no effect inside the skin mask")
    }

    func testMaskEngineReturnsNoSkinForAnEmptyScene() {
        let gradient = makeImage(width: 320, height: 240) { x, y in
            SIMD4<Float>(0.6 * Float(x) / 320, 0.4 * Float(y) / 240, 0.3, 1)
        }
        XCTAssertNil(SemanticMaskEngine.shared.computeMasks(for: IngestedPhotoPayload(ciImage: gradient)).skinMask)
    }

    /// The matte follows the photo: same extent, eyes excluded, background 0.
    func testEmbeddedSkinMatteIsAlignedToThePhoto() throws {
        let photo = MockDataSource.shared.ciImage(for: "portrait_garden")
        let payload = IngestedPhotoPayload(ciImage: photo, embeddedSkinMatte: MockDataSource.shared.skinMatte(for: "portrait_garden"))
        let mask = try XCTUnwrap(SemanticMaskEngine.shared.computeMasks(for: payload).skinMask)
        XCTAssertEqual(mask.extent, photo.extent)
        XCTAssertGreaterThan(sample(mask, x: 390, y: 1200 - 600), 0.9, "cheek")
        XCTAssertLessThan(sample(mask, x: 404, y: 1200 - 492), 0.35, "eye")
        XCTAssertLessThan(sample(mask, x: 60, y: 1200 - 200), 0.02, "background")
    }

    /// Crop, rotation and mirror move the mask exactly like the photo: soft skin only acts on the marked half.
    func testMaskFollowsGeometry() {
        let src = makeImage(width: 64, height: 32) { x, y in
            (x / 2 + y / 2).isMultiple(of: 2) ? SIMD4<Float>(0.62, 0.36, 0.24, 1) : SIMD4<Float>(0.57, 0.33, 0.22, 1)
        }
        let leftHalf = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
            .composited(over: CIImage(color: .black).cropped(to: src.extent))
        for (turns, flip) in [(0, false), (0, true), (1, false), (2, false), (3, true)] {
            var plainRecipe = EditRecipe.neutral
            plainRecipe.quarterTurns = turns
            plainRecipe.flipHorizontal = flip
            var softRecipe = recipe(.standard, texture: .softSkin)
            softRecipe.quarterTurns = turns
            softRecipe.flipHorizontal = flip
            let plain = render(src, plainRecipe)
            let soft = render(src, softRecipe, masks: SemanticMaskSet(skinMask: leftHalf))
            // Where the marked half lands, using the geometry stage itself on a white/black picture
            let marker = render(leftHalf, plainRecipe)
            var inside: Float = 0
            var outside: Float = 0
            for i in plain.pixels.indices {
                let change = abs(plain.pixels[i].x - soft.pixels[i].x)
                if marker.pixels[i].x > 0.5 { inside = max(inside, change) } else { outside = max(outside, change) }
            }
            XCTAssertGreaterThan(inside, 0.003, "turns \(turns) flip \(flip)")
            XCTAssertLessThan(outside, 0.001, "turns \(turns) flip \(flip)")
        }
    }

    /// Positive Altas Luzes brightens, and Brancos never clips HDR values.
    func testLightControlsReachHighlights() {
        let src = makeImage(width: 32, height: 8) { x, _ in
            x < 16 ? SIMD4<Float>(0.55, 0.55, 0.55, 1) : SIMD4<Float>(2.5, 2.5, 2.5, 1)
        }
        let base = render(src, .neutral)
        var brighter = EditRecipe.neutral
        brighter.highlights = 1
        XCTAssertGreaterThan(render(src, brighter).pixels[8].x, base.pixels[8].x + 0.01)
        for whites in [-1.0, 1.0] {
            var r = EditRecipe.neutral
            r.whites = whites
            XCTAssertGreaterThan(render(src, r).pixels[24].x, 1.5, "whites \(whites) clipped HDR")
        }
    }

    /// Semi-transparent pixels are edited on their straight colour, so edges get no dark or bright fringe.
    func testPremultipliedAlphaIsRespected() {
        let colour = SIMD3<Float>(0.40, 0.30, 0.22)
        let src = makeImage(width: 32, height: 8) { x, _ in
            let a: Float = x < 16 ? 1 : 0.5
            return SIMD4<Float>(colour * a, a)
        }
        for mode in [PhotoTextureMode.standard, .film] {
            let out = render(src, recipe(.gold, texture: mode))
            let opaque = out.pixels[out.width * 4 + 4]
            let half = out.pixels[out.width * 4 + 28]
            XCTAssertEqual(half.w, 0.5, accuracy: 0.01)
            XCTAssertEqual(half.x / half.w, opaque.x, accuracy: 0.02, "\(mode)")
            XCTAssertEqual(half.z / half.w, opaque.z, accuracy: 0.02, "\(mode)")
        }
    }

    /// Same picture at preview and export size: grain has the same strength and the average colour does not move.
    func testGrainMatchesBetweenPreviewAndExport() {
        func statistics(_ edge: Int) -> (mean: Float, deviation: Float) {
            let src = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: edge, height: edge))
            var r = EditRecipe.neutral
            r.isGrainEnabled = true
            r.grainIntensity = 100
            let values = render(src, r).pixels.map { luma($0) }
            let mean = values.reduce(0, +) / Float(values.count)
            return (mean, (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Float(values.count)).squareRoot())
        }
        let preview = statistics(750)
        let export = statistics(1500)
        XCTAssertGreaterThan(preview.deviation, 0.002)
        XCTAssertEqual(preview.mean, export.mean, accuracy: 0.004)
        XCTAssertEqual(export.deviation / preview.deviation, 1, accuracy: 0.35)
    }

    /// Display-referred (gamma-encoded Display P3) value of one pixel, 0...1.
    private func sample(_ image: CIImage, x: CGFloat, y: CGFloat) -> Float {
        var px = [Float](repeating: 0, count: 4)
        let rect = CGRect(x: image.extent.minX + x, y: image.extent.minY + y, width: 1, height: 1)
        pipeline.ciContext.render(image.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY)), toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: pipeline.displayColorSpace)
        return max(px[0], max(px[1], px[2]))
    }
}
