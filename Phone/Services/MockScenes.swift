import CoreImage
import UIKit

/// Two procedural scenes that stress the style engine in CI screenshots: a bright sky with clouds and foliage,
/// and a synthetic portrait with its own skin matte. Everything is drawn in code: no photo, no real person.
extension MockDataSource {

    /// Small deterministic generator, so every CI run draws the same pixels.
    private struct SeededRandom {
        var state: UInt64
        mutating func next() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat((state >> 33) & 0xFF_FFFF) / CGFloat(0xFF_FFFF)
        }
    }

    private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: min(r, 1), green: min(g, 1), blue: min(b, 1), alpha: a)
    }

    // MARK: - Bright Valley (sky, clouds, foliage)

    private static func hash(_ x: UInt32, _ y: UInt32) -> Float {
        var h = x &* 374_761_393 &+ y &* 668_265_263
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Float((h ^ (h >> 16)) & 0xFFFF) / 65_535
    }

    private static func noise(_ x: Float, _ y: Float) -> Float {
        let ix = UInt32(x), iy = UInt32(y)
        var fx = x - Float(ix), fy = y - Float(iy)
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        let a = hash(ix, iy), b = hash(ix &+ 1, iy), c = hash(ix, iy &+ 1), d = hash(ix &+ 1, iy &+ 1)
        return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
    }

    /// `x` and `y` must be positive.
    private static func fbm(_ x: Float, _ y: Float) -> Float {
        var px = x, py = y, amplitude: Float = 0.5, sum: Float = 0
        for _ in 0..<5 {
            sum += amplitude * noise(px, py)
            px = px * 2.03 + 17
            py = py * 2.03 + 31
            amplitude *= 0.5
        }
        return sum
    }

    /// Clouds are soft, so a 320 px layer scaled up is indistinguishable from a full-size one.
    private func cloudySky() -> CGImage? {
        let w = 320, h = 260
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            let v = Float(y) / Float(h)
            let t = v < 0.55 ? v / 0.55 : (v - 0.55) / 0.45
            let top: SIMD3<Float> = v < 0.55 ? [0.16, 0.40, 0.74] : [0.42, 0.66, 0.90]
            let bottom: SIMD3<Float> = v < 0.55 ? [0.42, 0.66, 0.90] : [0.80, 0.90, 0.97]
            let sky = top + (bottom - top) * t
            for x in 0..<w {
                let px = Float(x) / Float(w) * 5.2 + 3
                let py = v * 7.5 + 2
                let density = Self.fbm(px, py)
                let towardsSun = Self.fbm(px - 0.16, py - 0.24)
                let c = min(max((density + 0.10 * sin(v * 3.1) - 0.49) / 0.14, 0), 1)
                let cover = c * c * (3 - 2 * c)
                let lit = min(max(0.80 + (density - towardsSun) * 2.2, 0), 1)
                let cloud = SIMD3<Float>(0.70, 0.75, 0.82) + SIMD3<Float>(0.30, 0.25, 0.175) * lit
                let color = sky * (1 - cover) + cloud * cover
                for channel in 0..<3 {
                    bytes[(y * w + x) * 4 + channel] = UInt8(min(max(color[channel], 0), 1) * 255)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    func drawValleyNoon(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        var random = SeededRandom(state: 11)

        cg.interpolationQuality = .high
        if let sky = cloudySky() {
            UIImage(cgImage: sky).draw(in: CGRect(x: 0, y: 0, width: w, height: h * 0.62))
        }

        func ridge(_ base: CGFloat, _ amplitude: CGFloat, _ frequency: CGFloat, _ phase: CGFloat, _ x: CGFloat) -> CGFloat {
            (base + amplitude * (sin(x / w * frequency + phase) * 0.6 + sin(x / w * frequency * 2.3 + phase * 1.7) * 0.4)) * h
        }
        func hill(_ base: CGFloat, _ amplitude: CGFloat, _ frequency: CGFloat, _ phase: CGFloat, _ top: UIColor, _ bottom: UIColor) {
            cg.saveGState()
            cg.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: CGFloat(0), through: w, by: 8) {
                cg.addLine(to: CGPoint(x: x, y: ridge(base, amplitude, frequency, phase, x)))
            }
            cg.addLine(to: CGPoint(x: w, y: h))
            cg.closePath()
            cg.clip()
            drawGradient(cg, colors: [top, bottom], locations: [0, 1], start: CGPoint(x: 0, y: (base - amplitude) * h), end: CGPoint(x: 0, y: (base + 0.30) * h))
            cg.restoreGState()
        }
        func tree(_ cx: CGFloat, _ base: CGFloat, _ height: CGFloat, _ brightness: CGFloat) {
            cg.setFillColor(rgb(0.24, 0.18, 0.13).cgColor)
            cg.addLines(between: [
                CGPoint(x: cx - height * 0.05, y: base), CGPoint(x: cx + height * 0.05, y: base),
                CGPoint(x: cx + height * 0.02, y: base - height * 0.8), CGPoint(x: cx - height * 0.02, y: base - height * 0.8)
            ])
            cg.fillPath()

            var clusters: [(x: CGFloat, y: CGFloat, r: CGFloat)] = []
            for _ in 0..<9 {
                let angle = random.next() * 2 * .pi
                let radius = 0.62 * random.next().squareRoot()
                clusters.append((cx + cos(angle) * radius * height * 0.52,
                                 base - height * 1.02 + sin(angle) * radius * height * 0.44,
                                 height * (0.20 + 0.10 * random.next())))
            }
            clusters.sort { $0.y > $1.y }
            for cluster in clusters {
                cg.setFillColor(rgb(0.36 * 0.36 * brightness, 0.52 * 0.36 * brightness, 0.18 * 0.36 * brightness).cgColor)
                cg.fillEllipse(in: CGRect(x: cluster.x - cluster.r, y: cluster.y - cluster.r * 0.85, width: cluster.r * 2, height: cluster.r * 1.7))
                for _ in 0..<Int(min(520, max(24, height * 2))) {
                    let angle = random.next() * 2 * .pi
                    let radius = random.next().squareRoot() * 1.08
                    let ox = cos(angle) * radius
                    let oy = sin(angle) * radius * 0.85
                    let light = 0.5 - 0.5 * (oy * 0.75 + ox * 0.5) // sun from the upper left
                    let k = (0.34 + 0.72 * light * light + 0.16 * random.next()) * brightness * 1.5
                    let q = max(1.6, height * 0.016) * (0.7 + 0.8 * random.next())
                    cg.setFillColor(rgb(0.40 * k, 0.54 * k, 0.17 * k).cgColor)
                    cg.fillEllipse(in: CGRect(x: cluster.x + ox * cluster.r - q, y: cluster.y + oy * cluster.r - q * 0.7, width: q * 2, height: q * 1.4))
                }
            }
        }

        hill(0.545, 0.020, 7, 0.4, rgb(0.56, 0.70, 0.82), rgb(0.60, 0.74, 0.80))
        hill(0.575, 0.022, 5, 2.2, rgb(0.40, 0.57, 0.60), rgb(0.44, 0.60, 0.52))
        hill(0.625, 0.020, 4, 4.0, rgb(0.33, 0.50, 0.27), rgb(0.40, 0.56, 0.26))
        for i in 0..<26 {
            let x = (CGFloat(i) + 0.5 * random.next()) / 26 * w
            tree(x, ridge(0.625, 0.020, 4, 4.0, x) + 6, 24 + 20 * random.next(), 0.80)
        }
        hill(0.71, 0.025, 3.2, 1.2, rgb(0.47, 0.62, 0.24), rgb(0.30, 0.47, 0.15))
        tree(w * 0.80, h * 0.80, 250, 1.0)
        tree(w * 0.60, h * 0.735, 90, 0.95)
        tree(w * 0.10, h * 0.75, 120, 0.95)

        // Grass blades and flowers, larger towards the viewer
        for _ in 0..<5200 {
            let depth = random.next()
            let y = h * (0.74 + 0.27 * depth)
            let x = random.next() * w
            let near = (y / h - 0.70) / 0.30
            let length = 6 + 34 * near
            let k = 0.55 + 0.65 * random.next()
            cg.setStrokeColor(rgb(0.42 * k, 0.60 * k, 0.20 * k).cgColor)
            cg.setLineWidth(0.6 + 1.3 * near)
            cg.move(to: CGPoint(x: x, y: y))
            cg.addLine(to: CGPoint(x: x + (random.next() - 0.5) * length * 0.7, y: y - length))
            cg.strokePath()
        }
        let petals = [rgb(0.98, 0.97, 0.94), rgb(0.96, 0.81, 0.28), rgb(0.89, 0.36, 0.28)]
        for _ in 0..<90 {
            let y = h * (0.78 + 0.21 * random.next())
            let x = random.next() * w
            let q = 1.0 + 2.6 * (y / h - 0.76) / 0.24
            cg.setFillColor(petals[min(Int(random.next() * 3), 2)].cgColor)
            cg.fillEllipse(in: CGRect(x: x - q, y: y - q * 0.8, width: q * 2, height: q * 1.6))
        }
    }

    // MARK: - Synthetic Portrait

    /// Shapes on a 960 x 1200 canvas, shared by the picture and its skin matte so both line up exactly.
    private enum PortraitShape {
        static func bezier(_ start: (CGFloat, CGFloat), _ curves: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)]) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: start.0, y: start.1))
            for c in curves {
                path.addCurve(to: CGPoint(x: c.4, y: c.5), control1: CGPoint(x: c.0, y: c.1), control2: CGPoint(x: c.2, y: c.3))
            }
            path.closeSubpath()
            return path
        }

        static var hairBack: CGPath {
            bezier((480, 232), [(640, 226, 716, 330, 712, 480), (710, 640, 742, 760, 700, 860), (640, 900, 330, 900, 262, 860), (218, 760, 252, 640, 250, 480), (246, 330, 320, 226, 480, 232)])
        }
        static var hairFront: CGPath {
            bezier((500, 262), [(640, 262, 712, 380, 690, 560), (684, 640, 700, 720, 690, 800), (668, 720, 662, 620, 652, 540), (640, 440, 590, 366, 500, 330), (440, 372, 350, 410, 316, 520), (300, 620, 306, 720, 276, 800), (262, 700, 262, 620, 268, 540), (262, 380, 360, 262, 500, 262)])
        }
        static var neck: CGPath {
            bezier((398, 700), [(404, 800, 396, 850, 372, 900), (420, 960, 540, 960, 590, 900), (566, 850, 556, 800, 562, 700)])
        }
        static var torso: CGPath {
            bezier((372, 892), [(300, 930, 170, 950, 120, 1040), (90, 1100, 80, 1160, 76, 1200), (76, 1200, 884, 1200, 884, 1200), (880, 1160, 870, 1100, 840, 1040), (790, 950, 660, 930, 590, 892), (560, 960, 410, 960, 372, 892)])
        }
        static var face: CGPath {
            bezier((480, 300), [(598, 300, 654, 392, 650, 506), (648, 610, 606, 708, 540, 752), (508, 772, 452, 772, 420, 752), (354, 708, 312, 610, 310, 506), (306, 392, 362, 300, 480, 300)])
        }
        static var upperLip: CGPath {
            bezier((424, 682), [(446, 668, 466, 660, 480, 668), (494, 660, 516, 668, 538, 682), (510, 686, 452, 686, 424, 682)])
        }
        static var lowerLip: CGPath {
            bezier((424, 682), [(452, 686, 510, 686, 538, 682), (520, 712, 442, 712, 424, 682)])
        }
        static var lipLine: CGPath {
            bezier((422, 682), [(452, 688, 510, 688, 540, 682), (510, 683, 452, 683, 422, 682)])
        }
        static let eyeCenters = [CGPoint(x: 404, y: 492), CGPoint(x: 556, y: 492)]
        static func eye(_ c: CGPoint) -> CGPath {
            bezier((c.x - 42, c.y + 4), [(c.x - 22, c.y - 22, c.x + 20, c.y - 24, c.x + 42, c.y), (c.x + 20, c.y + 18, c.x - 18, c.y + 18, c.x - 42, c.y + 4)])
        }
        static func lash(_ c: CGPoint) -> CGPath {
            bezier((c.x - 46, c.y + 4), [(c.x - 24, c.y - 29, c.x + 22, c.y - 31, c.x + 47, c.y - 2), (c.x + 22, c.y - 22, c.x - 22, c.y - 20, c.x - 46, c.y + 4)])
        }
        static func brow(_ c: CGPoint) -> CGPath {
            bezier((c.x - 54, c.y - 42), [(c.x - 26, c.y - 64, c.x + 22, c.y - 64, c.x + 54, c.y - 42), (c.x + 22, c.y - 51, c.x - 24, c.y - 51, c.x - 54, c.y - 42)])
        }
    }

    private func fill(_ cg: CGContext, _ path: CGPath, _ color: UIColor) {
        cg.addPath(path)
        cg.setFillColor(color.cgColor)
        cg.fillPath()
    }

    /// Soft elliptical light or shadow, optionally kept inside `clip`.
    private func shade(_ cg: CGContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: UIColor, clip: CGPath? = nil) {
        cg.saveGState()
        if let clip {
            cg.addPath(clip)
            cg.clip()
        }
        cg.translateBy(x: x, y: y)
        cg.scaleBy(x: rx, y: ry)
        drawRadialGlow(cg, center: .zero, radius: 1, inner: color, outer: color.withAlphaComponent(0))
        cg.restoreGState()
    }

    func drawPortraitGarden(in cg: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        cg.scaleBy(x: w / 960, y: h / 1200)

        // Out-of-focus garden
        drawGradient(
            cg,
            colors: [rgb(0.86, 0.90, 0.80), rgb(0.52, 0.64, 0.38), rgb(0.30, 0.42, 0.22), rgb(0.20, 0.29, 0.16)],
            locations: [0, 0.35, 0.75, 1], start: .zero, end: CGPoint(x: 0, y: 1200)
        )
        var random = SeededRandom(state: 5)
        for _ in 0..<46 {
            let x = random.next() * 960, y = random.next() * 960
            let q = 26 + 46 * random.next()
            let b = 0.55 + 0.45 * random.next()
            cg.setFillColor(rgb(0.86 * b + 0.1, 0.93 * b, 0.55 * b, 0.10 + 0.16 * random.next()).cgColor)
            cg.fillEllipse(in: CGRect(x: x - q, y: y - q, width: q * 2, height: q * 2))
        }

        let neck = PortraitShape.neck, torso = PortraitShape.torso, face = PortraitShape.face
        fill(cg, PortraitShape.hairBack, rgb(0.17, 0.10, 0.065))
        fill(cg, neck, rgb(0.74, 0.52, 0.40))
        shade(cg, 480, 735, 170, 120, rgb(0.44, 0.26, 0.18, 0.85), clip: neck)
        fill(cg, torso, rgb(0.86, 0.84, 0.79))
        shade(cg, 840, 1110, 420, 300, rgb(0.52, 0.52, 0.52, 0.55), clip: torso)
        shade(cg, 200, 1000, 300, 160, rgb(1, 0.99, 0.95, 0.7), clip: torso)
        shade(cg, 480, 960, 170, 70, rgb(0.55, 0.52, 0.47, 0.5), clip: torso)

        // Key light from the left, soft shadow on the right
        fill(cg, face, rgb(0.86, 0.645, 0.51))
        shade(cg, 390, 440, 260, 270, rgb(0.97, 0.80, 0.67, 0.75), clip: face)
        shade(cg, 660, 560, 210, 330, rgb(0.58, 0.36, 0.26, 0.80), clip: face)
        shade(cg, 480, 800, 260, 110, rgb(0.60, 0.38, 0.28, 0.6), clip: face)
        shade(cg, 388, 592, 80, 58, rgb(0.93, 0.55, 0.46, 0.50), clip: face)
        shade(cg, 584, 592, 68, 56, rgb(0.80, 0.44, 0.36, 0.45), clip: face)
        shade(cg, 505, 560, 34, 95, rgb(0.62, 0.39, 0.29, 0.55), clip: face)
        shade(cg, 476, 520, 20, 110, rgb(1, 0.88, 0.77, 0.55), clip: face)
        shade(cg, 478, 592, 24, 22, rgb(1, 0.90, 0.80, 0.65), clip: face)
        shade(cg, 480, 622, 52, 16, rgb(0.50, 0.28, 0.21, 0.65), clip: face)
        shade(cg, 462, 620, 11, 8, rgb(0.24, 0.11, 0.08, 0.95), clip: face)
        shade(cg, 500, 620, 11, 8, rgb(0.24, 0.11, 0.08, 0.95), clip: face)

        for c in PortraitShape.eyeCenters {
            shade(cg, c.x, c.y - 6, 66, 44, rgb(0.62, 0.40, 0.30, 0.55), clip: face)
            let eye = PortraitShape.eye(c)
            fill(cg, eye, rgb(0.95, 0.94, 0.92))
            shade(cg, c.x, c.y - 18, 50, 22, rgb(0.45, 0.38, 0.36, 0.6), clip: eye)
            cg.saveGState()
            cg.addPath(eye)
            cg.clip()
            fill(cg, CGPath(ellipseIn: CGRect(x: c.x - 18, y: c.y - 20, width: 36, height: 36), transform: nil), rgb(0.30, 0.19, 0.10))
            fill(cg, CGPath(ellipseIn: CGRect(x: c.x - 9, y: c.y - 11, width: 18, height: 18), transform: nil), rgb(0.03, 0.02, 0.02))
            cg.restoreGState()
            shade(cg, c.x, c.y + 6, 14, 9, rgb(0.60, 0.40, 0.20, 0.6), clip: eye)
            fill(cg, CGPath(ellipseIn: CGRect(x: c.x - 10, y: c.y - 13, width: 8, height: 8), transform: nil), .white)
            fill(cg, PortraitShape.lash(c), rgb(0.09, 0.05, 0.035))
            fill(cg, PortraitShape.brow(c), rgb(0.20, 0.12, 0.08, 0.9))
        }

        fill(cg, PortraitShape.upperLip, rgb(0.66, 0.30, 0.28))
        fill(cg, PortraitShape.lowerLip, rgb(0.78, 0.40, 0.37))
        shade(cg, 474, 697, 34, 9, rgb(0.97, 0.72, 0.68, 0.7))
        shade(cg, 481, 722, 60, 14, rgb(0.58, 0.36, 0.27, 0.45), clip: face)
        fill(cg, PortraitShape.lipLine, rgb(0.30, 0.11, 0.10))

        let hair = PortraitShape.hairFront
        fill(cg, hair, rgb(0.20, 0.12, 0.075))
        shade(cg, 390, 330, 190, 90, rgb(0.52, 0.34, 0.20, 0.7), clip: hair)
        cg.setLineWidth(2)
        for i in 0..<90 {
            let t = random.next()
            let k = 0.6 + 0.9 * random.next()
            cg.setStrokeColor(rgb(0.30 * k, 0.19 * k, 0.115 * k, 0.47).cgColor)
            if i.isMultiple(of: 2) {
                cg.move(to: CGPoint(x: 496 - 20 * t, y: 268 + 44 * t))
                cg.addCurve(to: CGPoint(x: 280 + 30 * t, y: 560), control1: CGPoint(x: 380 - 20 * t, y: 300 + 50 * t), control2: CGPoint(x: 272 + 30 * t, y: 420))
                cg.addCurve(to: CGPoint(x: 264 + 30 * t, y: 850), control1: CGPoint(x: 272 + 26 * t, y: 660), control2: CGPoint(x: 270 + 22 * t, y: 740))
            } else {
                cg.move(to: CGPoint(x: 504 + 20 * t, y: 268 + 44 * t))
                cg.addCurve(to: CGPoint(x: 692 - 34 * t, y: 560), control1: CGPoint(x: 620 - 20 * t, y: 300 + 50 * t), control2: CGPoint(x: 690 - 36 * t, y: 420))
                cg.addCurve(to: CGPoint(x: 704 - 40 * t, y: 850), control1: CGPoint(x: 700 - 34 * t, y: 660), control2: CGPoint(x: 690 - 20 * t, y: 740))
            }
            cg.strokePath()
        }
    }

    /// Stands in for the skin matte an iPhone stores in the HEIC (Vision is not reliable on the CI simulator).
    func skinMatte(for assetID: String) -> CIImage? {
        guard assetID == "portrait_garden" else { return nil }
        let size = CGSize(width: 480, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            fill(cg, CGPath(rect: CGRect(origin: .zero, size: size), transform: nil), .black)
            cg.scaleBy(x: 0.5, y: 0.5)
            fill(cg, PortraitShape.neck, .white)
            fill(cg, PortraitShape.torso, .black)
            fill(cg, PortraitShape.face, .white)
            var features = [PortraitShape.hairFront, PortraitShape.upperLip, PortraitShape.lowerLip]
            for c in PortraitShape.eyeCenters {
                features += [PortraitShape.eye(c), PortraitShape.lash(c), PortraitShape.brow(c)]
            }
            for path in features {
                fill(cg, path, .black)
            }
        }
        return CIImage(image: image)
    }
}
