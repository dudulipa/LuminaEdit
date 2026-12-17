import Foundation
import CoreImage
import UIKit
import LuminaEditShared

public struct MockPhotoAsset: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let location: String
    public let cameraTelemetry: String
    public let isFavorite: Bool
    public let capturedAt: Date
    public let width: Int
    public let height: Int
}

/// Deterministic, zero-personal-data procedural photography generator for CI screenshots & previews.
public final class MockDataSource: @unchecked Sendable {
    public static let shared = MockDataSource()

    private let cacheLock = NSLock()
    private var imageCache: [String: CIImage] = [:]

    private init() {}

    public var assets: [MockPhotoAsset] {
        let baseDate = Date(timeIntervalSince1970: 1_765_800_000)
        return [
            MockPhotoAsset(
                id: "alpine_dusk",
                title: "Cordilheira ao Poente",
                location: "Patagônia · 28mm",
                cameraTelemetry: "28mm · f/2.0 · 1/640s · ISO 100",
                isFavorite: true,
                capturedAt: baseDate.addingTimeInterval(-3600 * 4),
                width: 1200,
                height: 1500
            ),
            MockPhotoAsset(
                id: "desert_dunes",
                title: "Dunas de Ocre",
                location: "Atacama · 50mm",
                cameraTelemetry: "50mm · f/2.8 · 1/1250s · ISO 64",
                isFavorite: true,
                capturedAt: baseDate.addingTimeInterval(-3600 * 18),
                width: 1200,
                height: 1500
            ),
            MockPhotoAsset(
                id: "studio_amber",
                title: "Arco em Travertino",
                location: "Estúdio Sul · 35mm",
                cameraTelemetry: "35mm · f/1.8 · 1/250s · ISO 125",
                isFavorite: false,
                capturedAt: baseDate.addingTimeInterval(-3600 * 32),
                width: 1200,
                height: 1500
            ),
            MockPhotoAsset(
                id: "coastal_twilight",
                title: "Horizonte Atlântico",
                location: "Costa Vicentina · 24mm",
                cameraTelemetry: "24mm · f/4.0 · 1/80s · ISO 200",
                isFavorite: true,
                capturedAt: baseDate.addingTimeInterval(-3600 * 54),
                width: 1500,
                height: 1125
            ),
            MockPhotoAsset(
                id: "botanical_mist",
                title: "Névoa na Mata",
                location: "Serra da Mantiqueira · 85mm",
                cameraTelemetry: "85mm · f/2.0 · 1/320s · ISO 160",
                isFavorite: false,
                capturedAt: baseDate.addingTimeInterval(-3600 * 78),
                width: 1200,
                height: 1500
            ),
            MockPhotoAsset(
                id: "monolith_shadow",
                title: "Concreto & Luz Oblíqua",
                location: "Pavilhão Norte · 28mm",
                cameraTelemetry: "28mm · f/5.6 · 1/500s · ISO 80",
                isFavorite: false,
                capturedAt: baseDate.addingTimeInterval(-3600 * 110),
                width: 1200,
                height: 1500
            )
        ]
    }

    public func makeSampleProjects() -> [ProjectDocument] {
        let now = Date(timeIntervalSince1970: 1_765_900_000)
        return [
            ProjectDocument(
                id: UUID(uuidString: "B2000001-0000-4000-8000-000000000001")!,
                title: "Cordilheira ao Poente",
                source: .mockAsset(id: "alpine_dusk"),
                recipe: EditRecipe(
                    exposure: 0.20,
                    contrast: 0.14,
                    highlights: -0.25,
                    shadows: 0.20,
                    temperature: 0.18,
                    vibrance: 0.16,
                    sharpness: 0.18,
                    vignette: -0.18,
                    textureMode: .fineFilm,
                    grainAmount: 0.20,
                    grainSize: 0.34,
                    styleID: .cinema,
                    styleTone: -0.18,
                    styleColor: 0.14,
                    stylePalette: 0.72
                ),
                pixelWidth: 4032,
                pixelHeight: 5040,
                createdAt: now.addingTimeInterval(-7200),
                updatedAt: now.addingTimeInterval(-1200),
                isFavorite: true
            ),
            ProjectDocument(
                id: UUID(uuidString: "B2000001-0000-4000-8000-000000000002")!,
                title: "Dunas de Ocre",
                source: .mockAsset(id: "desert_dunes"),
                recipe: EditRecipe(
                    exposure: 0.10,
                    contrast: 0.22,
                    highlights: -0.18,
                    shadows: -0.06,
                    temperature: 0.24,
                    tint: 0.04,
                    sharpness: 0.22,
                    vignette: -0.14,
                    textureMode: .organicPaper,
                    grainAmount: 0.16,
                    grainSize: 0.40,
                    styleID: .amber,
                    styleTone: -0.06,
                    styleColor: 0.24,
                    stylePalette: 0.70,
                    aspectRatio: .fourByFive
                ),
                pixelWidth: 4032,
                pixelHeight: 5040,
                createdAt: now.addingTimeInterval(-28800),
                updatedAt: now.addingTimeInterval(-14400),
                isFavorite: true
            ),
            ProjectDocument(
                id: UUID(uuidString: "B2000001-0000-4000-8000-000000000003")!,
                title: "Concreto & Luz Oblíqua",
                source: .mockAsset(id: "monolith_shadow"),
                recipe: EditRecipe(
                    exposure: 0.05,
                    contrast: 0.38,
                    highlights: -0.10,
                    shadows: -0.22,
                    whites: 0.16,
                    blacks: -0.20,
                    saturation: -1.0,
                    sharpness: 0.30,
                    vignette: -0.24,
                    textureMode: .silverHalide,
                    grainAmount: 0.38,
                    grainSize: 0.58,
                    styleID: .starkBW,
                    styleTone: -0.28,
                    styleColor: 0.0,
                    stylePalette: 0.85
                ),
                pixelWidth: 4032,
                pixelHeight: 5040,
                createdAt: now.addingTimeInterval(-86400),
                updatedAt: now.addingTimeInterval(-43200),
                isFavorite: false
            ),
            ProjectDocument(
                id: UUID(uuidString: "B2000001-0000-4000-8000-000000000004")!,
                title: "Arco em Travertino",
                source: .mockAsset(id: "studio_amber"),
                recipe: EditRecipe(
                    exposure: 0.15,
                    contrast: 0.06,
                    highlights: -0.20,
                    shadows: 0.24,
                    temperature: 0.12,
                    tint: 0.08,
                    vibrance: 0.10,
                    textureMode: .softGlow,
                    grainAmount: 0.14,
                    grainSize: 0.30,
                    styleID: .roseGold,
                    styleTone: 0.12,
                    styleColor: 0.14,
                    stylePalette: 0.64
                ),
                pixelWidth: 4032,
                pixelHeight: 5040,
                createdAt: now.addingTimeInterval(-172800),
                updatedAt: now.addingTimeInterval(-95000),
                isFavorite: false
            )
        ]
    }

    public func makeSampleCustomPresets() -> [PresetItem] {
        let now = Date(timeIntervalSince1970: 1_765_850_000)
        return [
            PresetItem(
                id: UUID(uuidString: "C3000001-0000-4000-8000-000000000001")!,
                name: "Kodak 2383 Warm",
                category: "Importados",
                sourceKind: .cubeLUT,
                recipe: EditRecipe(
                    contrast: 0.16,
                    highlights: -0.18,
                    temperature: 0.14,
                    textureMode: .fineFilm,
                    grainAmount: 0.20,
                    styleID: .cinema,
                    styleTone: -0.14,
                    styleColor: 0.10,
                    stylePalette: 0.68,
                    lutTitle: "Kodak 2383 Warm",
                    lutFileName: "mock_kodak2383.cube"
                ),
                lutFileName: "mock_kodak2383.cube",
                lutDimension: 17,
                createdAt: now,
                updatedAt: now
            ),
            PresetItem(
                id: UUID(uuidString: "C3000001-0000-4000-8000-000000000002")!,
                name: "Leica M11 Editorial",
                category: "Importados",
                sourceKind: .xmp,
                recipe: EditRecipe(
                    exposure: 0.12,
                    contrast: 0.20,
                    highlights: -0.26,
                    shadows: 0.14,
                    blacks: -0.10,
                    temperature: 0.08,
                    vibrance: -0.06,
                    sharpness: 0.24,
                    vignette: -0.16,
                    styleID: .natural,
                    styleTone: 0.02,
                    styleColor: 0.04,
                    stylePalette: 0.60
                ),
                createdAt: now.addingTimeInterval(-3600),
                updatedAt: now.addingTimeInterval(-3600)
            )
        ]
    }

    /// Registers a deterministic synthetic 17x17x17 cinematic warm LUT in the pipeline for mock previews.
    public func registerMockLUTIfNeeded() {
        let key = "mock_kodak2383.cube"
        guard ImagePipeline.shared.cachedLUT(forKey: key) == nil else { return }
        let n = 17
        var rgba: [Float] = []
        rgba.reserveCapacity(n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let rf = Float(r) / Float(n - 1)
                    let gf = Float(g) / Float(n - 1)
                    let bf = Float(b) / Float(n - 1)
                    // Subtle filmic teal-shadow / warm-highlight S-curve
                    let sR = rf * rf * (3 - 2 * rf)
                    let sG = gf * gf * (3 - 2 * gf)
                    let sB = bf * bf * (3 - 2 * bf)
                    let outR = min(max(rf * 0.65 + sR * 0.35 + 0.025 * rf, 0), 1)
                    let outG = min(max(gf * 0.68 + sG * 0.32 + 0.008 * (1 - gf), 0), 1)
                    let outB = min(max(bf * 0.68 + sB * 0.32 + 0.03 * (1 - bf) - 0.02 * bf, 0), 1)
                    rgba.append(outR)
                    rgba.append(outG)
                    rgba.append(outB)
                    rgba.append(1.0)
                }
            }
        }
        let data = rgba.withUnsafeBufferPointer { Data(buffer: $0) }
        let lut = CubeLUTData(
            title: "Kodak 2383 Warm",
            dimension: n,
            domainMin: .zero,
            domainMax: .one,
            rgbaFloat32Data: data
        )
        ImagePipeline.shared.registerLUT(lut, forKey: key)
    }

    /// Generates a rich, gallery-grade procedural photograph in memory for the given mock asset ID.
    public func ciImage(for assetID: String) -> CIImage {
        cacheLock.lock()
        if let existing = imageCache[assetID] {
            cacheLock.unlock()
            return existing
        }
        cacheLock.unlock()

        let size: CGSize
        switch assetID {
        case "coastal_twilight":
            size = CGSize(width: 1200, height: 900)
        default:
            size = CGSize(width: 960, height: 1200)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let uiImage = renderer.image { ctx in
            let cg = ctx.cgContext
            switch assetID {
            case "alpine_dusk":
                drawAlpineDusk(in: cg, size: size)
            case "desert_dunes":
                drawDesertDunes(in: cg, size: size)
            case "studio_amber":
                drawStudioAmber(in: cg, size: size)
            case "coastal_twilight":
                drawCoastalTwilight(in: cg, size: size)
            case "botanical_mist":
                drawBotanicalMist(in: cg, size: size)
            case "monolith_shadow":
                drawMonolithShadow(in: cg, size: size)
            default:
                drawAlpineDusk(in: cg, size: size)
            }
        }

        let ci = CIImage(image: uiImage) ?? CIImage(color: .gray).cropped(to: CGRect(origin: .zero, size: size))
        cacheLock.lock()
        imageCache[assetID] = ci
        cacheLock.unlock()
        return ci
    }

    // MARK: - Procedural Photographic Compositions

    private func drawGradient(_ cg: CGContext, colors: [UIColor], locations: [CGFloat], start: CGPoint, end: CGPoint) {
        let cfColors = colors.map(\.cgColor) as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cfColors, locations: locations) else { return }
        cg.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func drawRadialGlow(_ cg: CGContext, center: CGPoint, radius: CGFloat, inner: UIColor, outer: UIColor) {
        let cfColors = [inner.cgColor, outer.cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cfColors, locations: [0.0, 1.0]) else { return }
        cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
    }

    private func drawAlpineDusk(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        // Atmospheric twilight sky
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.08, green: 0.12, blue: 0.22, alpha: 1),
                UIColor(red: 0.22, green: 0.24, blue: 0.36, alpha: 1),
                UIColor(red: 0.68, green: 0.42, blue: 0.32, alpha: 1),
                UIColor(red: 0.96, green: 0.72, blue: 0.44, alpha: 1)
            ],
            locations: [0.0, 0.35, 0.56, 0.70],
            start: CGPoint(x: w * 0.5, y: 0),
            end: CGPoint(x: w * 0.5, y: h * 0.75)
        )

        // Low golden sun disc & atmospheric scatter
        let sunCenter = CGPoint(x: w * 0.64, y: h * 0.53)
        drawRadialGlow(
            cg,
            center: sunCenter,
            radius: w * 0.58,
            inner: UIColor(red: 1.0, green: 0.86, blue: 0.62, alpha: 0.85),
            outer: UIColor(red: 0.95, green: 0.55, blue: 0.30, alpha: 0.0)
        )
        drawRadialGlow(
            cg,
            center: sunCenter,
            radius: w * 0.14,
            inner: UIColor(red: 1.0, green: 0.97, blue: 0.88, alpha: 0.95),
            outer: UIColor(red: 1.0, green: 0.82, blue: 0.50, alpha: 0.0)
        )

        // Distant mountain range (cool violet atmospheric haze)
        drawMountainRidge(
            cg, size: size,
            points: [(0.0, 0.58), (0.16, 0.48), (0.31, 0.54), (0.48, 0.42), (0.64, 0.51), (0.82, 0.44), (1.0, 0.52)],
            topColor: UIColor(red: 0.34, green: 0.29, blue: 0.38, alpha: 0.92),
            bottomColor: UIColor(red: 0.56, green: 0.44, blue: 0.44, alpha: 0.95)
        )

        // Warm valley mist band (clipped strictly to valley band)
        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: h * 0.52, width: w, height: h * 0.20))
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.92, green: 0.66, blue: 0.45, alpha: 0.0),
                UIColor(red: 0.92, green: 0.66, blue: 0.45, alpha: 0.34),
                UIColor(red: 0.18, green: 0.18, blue: 0.24, alpha: 0.0)
            ],
            locations: [0.0, 0.5, 1.0],
            start: CGPoint(x: 0, y: h * 0.52),
            end: CGPoint(x: 0, y: h * 0.72)
        )
        cg.restoreGState()

        // Midground jagged peak with warm sunlit flank
        drawMountainRidge(
            cg, size: size,
            points: [(0.0, 0.64), (0.20, 0.55), (0.38, 0.63), (0.56, 0.52), (0.76, 0.61), (0.91, 0.55), (1.0, 0.62)],
            topColor: UIColor(red: 0.19, green: 0.18, blue: 0.25, alpha: 1),
            bottomColor: UIColor(red: 0.28, green: 0.23, blue: 0.26, alpha: 1)
        )

        // Foreground deep pine-slate silhouette & reflective alpine tarn
        drawMountainRidge(
            cg, size: size,
            points: [(0.0, 0.74), (0.24, 0.69), (0.46, 0.77), (0.72, 0.71), (1.0, 0.75)],
            topColor: UIColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 1),
            bottomColor: UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1)
        )

        // Reflective water shimmer clipped strictly to lower foreground lake
        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: h * 0.80, width: w, height: h * 0.20))
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.10, green: 0.12, blue: 0.18, alpha: 1),
                UIColor(red: 0.26, green: 0.21, blue: 0.23, alpha: 1),
                UIColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1)
            ],
            locations: [0.0, 0.45, 1.0],
            start: CGPoint(x: 0, y: h * 0.80),
            end: CGPoint(x: 0, y: h)
        )
        drawRadialGlow(
            cg,
            center: CGPoint(x: w * 0.62, y: h * 0.88),
            radius: w * 0.34,
            inner: UIColor(red: 0.96, green: 0.68, blue: 0.40, alpha: 0.55),
            outer: UIColor(red: 0.94, green: 0.66, blue: 0.40, alpha: 0.0)
        )
        cg.restoreGState()
    }

    private func drawMountainRidge(
        _ cg: CGContext,
        size: CGSize,
        points: [(CGFloat, CGFloat)],
        topColor: UIColor,
        bottomColor: UIColor
    ) {
        let w = size.width, h = size.height
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: h))
        for (px, py) in points {
            path.addLine(to: CGPoint(x: px * w, y: py * h))
        }
        path.addLine(to: CGPoint(x: w, y: h))
        path.closeSubpath()

        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        drawGradient(
            cg,
            colors: [topColor, bottomColor],
            locations: [0.0, 1.0],
            start: CGPoint(x: 0, y: h * 0.40),
            end: CGPoint(x: 0, y: h)
        )
        cg.restoreGState()
    }

    private func drawDesertDunes(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        // Clear arid sky
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.24, green: 0.36, blue: 0.52, alpha: 1),
                UIColor(red: 0.54, green: 0.62, blue: 0.68, alpha: 1),
                UIColor(red: 0.90, green: 0.80, blue: 0.68, alpha: 1)
            ],
            locations: [0.0, 0.48, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: h * 0.48)
        )

        // Back dune sunlit ochre
        let dune1 = CGMutablePath()
        dune1.move(to: CGPoint(x: 0, y: h))
        dune1.addLine(to: CGPoint(x: 0, y: h * 0.44))
        dune1.addCurve(to: CGPoint(x: w, y: h * 0.48), control1: CGPoint(x: w * 0.32, y: h * 0.34), control2: CGPoint(x: w * 0.68, y: h * 0.56))
        dune1.addLine(to: CGPoint(x: w, y: h))
        dune1.closeSubpath()
        cg.saveGState()
        cg.addPath(dune1)
        cg.clip()
        drawGradient(
            cg,
            colors: [UIColor(red: 0.91, green: 0.72, blue: 0.50, alpha: 1), UIColor(red: 0.72, green: 0.48, blue: 0.30, alpha: 1)],
            locations: [0, 1],
            start: CGPoint(x: 0, y: h * 0.36),
            end: CGPoint(x: w, y: h * 0.72)
        )
        cg.restoreGState()

        // Main S-curve dune split into sunlit crest & deep cool-terracotta shadow
        let dune2 = CGMutablePath()
        dune2.move(to: CGPoint(x: 0, y: h))
        dune2.addLine(to: CGPoint(x: 0, y: h * 0.62))
        dune2.addCurve(to: CGPoint(x: w * 0.62, y: h * 0.52), control1: CGPoint(x: w * 0.25, y: h * 0.58), control2: CGPoint(x: w * 0.42, y: h * 0.48))
        dune2.addCurve(to: CGPoint(x: w, y: h * 0.64), control1: CGPoint(x: w * 0.78, y: h * 0.55), control2: CGPoint(x: w * 0.90, y: h * 0.60))
        dune2.addLine(to: CGPoint(x: w, y: h))
        dune2.closeSubpath()
        cg.saveGState()
        cg.addPath(dune2)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.95, green: 0.76, blue: 0.52, alpha: 1),
                UIColor(red: 0.78, green: 0.50, blue: 0.30, alpha: 1),
                UIColor(red: 0.36, green: 0.22, blue: 0.18, alpha: 1)
            ],
            locations: [0.0, 0.52, 1.0],
            start: CGPoint(x: w * 0.1, y: h * 0.50),
            end: CGPoint(x: w * 0.85, y: h)
        )
        cg.restoreGState()

        // Dramatic shadow ridge sweeping foreground right
        let shadowSlope = CGMutablePath()
        shadowSlope.move(to: CGPoint(x: w * 0.62, y: h * 0.52))
        shadowSlope.addCurve(to: CGPoint(x: w * 0.18, y: h), control1: CGPoint(x: w * 0.54, y: h * 0.72), control2: CGPoint(x: w * 0.36, y: h * 0.85))
        shadowSlope.addLine(to: CGPoint(x: w, y: h))
        shadowSlope.addLine(to: CGPoint(x: w, y: h * 0.64))
        shadowSlope.closeSubpath()
        cg.saveGState()
        cg.addPath(shadowSlope)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.42, green: 0.25, blue: 0.21, alpha: 0.94),
                UIColor(red: 0.20, green: 0.14, blue: 0.16, alpha: 0.98)
            ],
            locations: [0.0, 1.0],
            start: CGPoint(x: w * 0.62, y: h * 0.52),
            end: CGPoint(x: w * 0.7, y: h)
        )
        cg.restoreGState()
    }

    private func drawStudioAmber(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        // Warm travertine plaster wall
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.85, green: 0.78, blue: 0.69, alpha: 1),
                UIColor(red: 0.72, green: 0.62, blue: 0.53, alpha: 1),
                UIColor(red: 0.44, green: 0.35, blue: 0.29, alpha: 1)
            ],
            locations: [0.0, 0.58, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: w, y: h)
        )

        // Recessed classical arch niche
        let archW = w * 0.56
        let archX = (w - archW) * 0.5
        let archTopY = h * 0.16
        let archPath = CGMutablePath()
        archPath.move(to: CGPoint(x: archX, y: h * 0.84))
        archPath.addLine(to: CGPoint(x: archX, y: archTopY + archW * 0.5))
        archPath.addArc(center: CGPoint(x: w * 0.5, y: archTopY + archW * 0.5), radius: archW * 0.5, startAngle: .pi, endAngle: 0, clockwise: false)
        archPath.addLine(to: CGPoint(x: archX + archW, y: h * 0.84))
        archPath.closeSubpath()

        cg.saveGState()
        cg.addPath(archPath)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.26, green: 0.20, blue: 0.17, alpha: 1),
                UIColor(red: 0.58, green: 0.44, blue: 0.34, alpha: 1),
                UIColor(red: 0.86, green: 0.70, blue: 0.54, alpha: 1)
            ],
            locations: [0.0, 0.55, 1.0],
            start: CGPoint(x: archX, y: archTopY),
            end: CGPoint(x: archX + archW, y: h * 0.82)
        )
        cg.restoreGState()

        // Sculptural terracotta ceramic sphere inside the arch
        let sphereRadius = w * 0.16
        let sphereCenter = CGPoint(x: w * 0.52, y: h * 0.66)
        cg.saveGState()
        cg.addEllipse(in: CGRect(x: sphereCenter.x - sphereRadius, y: sphereCenter.y - sphereRadius, width: sphereRadius * 2, height: sphereRadius * 2))
        cg.clip()
        drawRadialGlow(
            cg,
            center: CGPoint(x: sphereCenter.x - sphereRadius * 0.35, y: sphereCenter.y - sphereRadius * 0.35),
            radius: sphereRadius * 1.85,
            inner: UIColor(red: 0.96, green: 0.78, blue: 0.62, alpha: 1),
            outer: UIColor(red: 0.42, green: 0.22, blue: 0.15, alpha: 1)
        )
        cg.restoreGState()

        // Diagonal afternoon window light beam across wall
        let beam = CGMutablePath()
        beam.move(to: CGPoint(x: 0, y: h * 0.10))
        beam.addLine(to: CGPoint(x: w * 0.78, y: h * 0.44))
        beam.addLine(to: CGPoint(x: w * 0.64, y: h * 0.84))
        beam.addLine(to: CGPoint(x: 0, y: h * 0.48))
        beam.closeSubpath()
        cg.saveGState()
        cg.addPath(beam)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 1.0, green: 0.90, blue: 0.72, alpha: 0.30),
                UIColor(red: 1.0, green: 0.84, blue: 0.60, alpha: 0.05)
            ],
            locations: [0.0, 1.0],
            start: CGPoint(x: 0, y: h * 0.2),
            end: CGPoint(x: w * 0.75, y: h * 0.75)
        )
        cg.restoreGState()
    }

    private func drawCoastalTwilight(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        let horizonY = h * 0.56

        // Sky (clipped above horizon)
        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: 0, width: w, height: horizonY))
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.07, green: 0.16, blue: 0.28, alpha: 1),
                UIColor(red: 0.18, green: 0.34, blue: 0.48, alpha: 1),
                UIColor(red: 0.72, green: 0.56, blue: 0.54, alpha: 1),
                UIColor(red: 0.95, green: 0.76, blue: 0.56, alpha: 1)
            ],
            locations: [0.0, 0.45, 0.82, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: horizonY)
        )
        cg.restoreGState()

        // Ocean reflection (clipped below horizon)
        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: horizonY, width: w, height: h - horizonY))
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.48, green: 0.42, blue: 0.44, alpha: 1),
                UIColor(red: 0.14, green: 0.24, blue: 0.34, alpha: 1),
                UIColor(red: 0.05, green: 0.10, blue: 0.16, alpha: 1)
            ],
            locations: [0.0, 0.42, 1.0],
            start: CGPoint(x: 0, y: horizonY),
            end: CGPoint(x: 0, y: h)
        )
        cg.restoreGState()

        // Glowing sun reflection shimmer on water
        drawRadialGlow(
            cg,
            center: CGPoint(x: w * 0.44, y: horizonY),
            radius: w * 0.34,
            inner: UIColor(red: 1.0, green: 0.86, blue: 0.64, alpha: 0.65),
            outer: UIColor(red: 0.95, green: 0.68, blue: 0.45, alpha: 0.0)
        )

        // Headland silhouette on the right
        let cliff = CGMutablePath()
        cliff.move(to: CGPoint(x: w * 0.62, y: horizonY + 8))
        cliff.addLine(to: CGPoint(x: w * 0.72, y: horizonY - h * 0.10))
        cliff.addLine(to: CGPoint(x: w * 0.86, y: horizonY - h * 0.14))
        cliff.addLine(to: CGPoint(x: w, y: horizonY - h * 0.08))
        cliff.addLine(to: CGPoint(x: w, y: horizonY + 12))
        cliff.closeSubpath()
        cg.setFillColor(UIColor(red: 0.08, green: 0.11, blue: 0.16, alpha: 0.95).cgColor)
        cg.addPath(cliff)
        cg.fillPath()
    }

    private func drawBotanicalMist(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.11, green: 0.20, blue: 0.16, alpha: 1),
                UIColor(red: 0.20, green: 0.34, blue: 0.26, alpha: 1),
                UIColor(red: 0.08, green: 0.14, blue: 0.12, alpha: 1)
            ],
            locations: [0.0, 0.46, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: w, y: h)
        )

        // Dappled golden forest bokeh orbs
        let orbs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.28, 0.24, 0.26, 0.42),
            (0.68, 0.20, 0.22, 0.34),
            (0.52, 0.44, 0.30, 0.30),
            (0.22, 0.62, 0.20, 0.22),
            (0.76, 0.56, 0.24, 0.28)
        ]
        for (ox, oy, rad, alpha) in orbs {
            drawRadialGlow(
                cg,
                center: CGPoint(x: w * ox, y: h * oy),
                radius: w * rad,
                inner: UIColor(red: 0.88, green: 0.84, blue: 0.58, alpha: alpha),
                outer: UIColor(red: 0.42, green: 0.58, blue: 0.40, alpha: 0.0)
            )
        }

        // Crisp dark botanical silhouettes in foreground
        for i in 0..<5 {
            let x = w * (0.14 + CGFloat(i) * 0.19)
            let leaf = CGMutablePath()
            leaf.move(to: CGPoint(x: x, y: h))
            leaf.addQuadCurve(to: CGPoint(x: x + w * 0.06, y: h * (0.36 + CGFloat(i % 2) * 0.14)), control: CGPoint(x: x - w * 0.05, y: h * 0.68))
            leaf.addQuadCurve(to: CGPoint(x: x + w * 0.12, y: h), control: CGPoint(x: x + w * 0.14, y: h * 0.70))
            leaf.closeSubpath()
            cg.setFillColor(UIColor(red: 0.05, green: 0.10, blue: 0.08, alpha: 0.78).cgColor)
            cg.addPath(leaf)
            cg.fillPath()
        }
    }

    private func drawMonolithShadow(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        // Bright sunlit concrete sky & wall
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.86, green: 0.85, blue: 0.82, alpha: 1),
                UIColor(red: 0.68, green: 0.67, blue: 0.64, alpha: 1)
            ],
            locations: [0.0, 1.0],
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: w, y: h)
        )

        // Brutalist architectural block 1
        let block1 = CGMutablePath()
        block1.move(to: CGPoint(x: 0, y: h * 0.16))
        block1.addLine(to: CGPoint(x: w * 0.66, y: h * 0.30))
        block1.addLine(to: CGPoint(x: w * 0.66, y: h))
        block1.addLine(to: CGPoint(x: 0, y: h))
        block1.closeSubpath()
        cg.saveGState()
        cg.addPath(block1)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.34, green: 0.34, blue: 0.33, alpha: 1),
                UIColor(red: 0.16, green: 0.16, blue: 0.17, alpha: 1)
            ],
            locations: [0.0, 1.0],
            start: CGPoint(x: 0, y: h * 0.16),
            end: CGPoint(x: w * 0.66, y: h)
        )
        cg.restoreGState()

        // Crisp illuminated right concrete facet
        let block2 = CGMutablePath()
        block2.move(to: CGPoint(x: w * 0.66, y: h * 0.30))
        block2.addLine(to: CGPoint(x: w, y: h * 0.20))
        block2.addLine(to: CGPoint(x: w, y: h))
        block2.addLine(to: CGPoint(x: w * 0.66, y: h))
        block2.closeSubpath()
        cg.saveGState()
        cg.addPath(block2)
        cg.clip()
        drawGradient(
            cg,
            colors: [
                UIColor(red: 0.94, green: 0.92, blue: 0.88, alpha: 1),
                UIColor(red: 0.72, green: 0.70, blue: 0.66, alpha: 1)
            ],
            locations: [0.0, 1.0],
            start: CGPoint(x: w * 0.66, y: h * 0.20),
            end: CGPoint(x: w, y: h)
        )
        cg.restoreGState()

        // Hard architectural shadow slash
        let slash = CGMutablePath()
        slash.move(to: CGPoint(x: w * 0.32, y: h * 0.44))
        slash.addLine(to: CGPoint(x: w, y: h * 0.72))
        slash.addLine(to: CGPoint(x: w, y: h))
        slash.addLine(to: CGPoint(x: w * 0.14, y: h))
        slash.closeSubpath()
        cg.setFillColor(UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 0.82).cgColor)
        cg.addPath(slash)
        cg.fillPath()
    }
}
