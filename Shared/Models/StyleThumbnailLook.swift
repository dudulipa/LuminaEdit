import Foundation

/// Carousel thumbnail look, measured from iPhone 18 Photos screen recordings (two photos, same values on both).
/// Photos does not show each style applied to the thumbnail: it shows the photo as a pale, low-contrast
/// monochrome that darkens toward the bottom, washed with the style's signature color from the top-right
/// corner (and, for a few styles, a second wash from the bottom-left corner). Values are Oklab.
public struct StyleThumbnailLook: Equatable, Sendable {
    /// Falloff radius of the top-right wash, in thumbnail units (side = 1).
    public let radius: Double
    public let cornerA: Double
    public let cornerB: Double
    public let cornerLightness: Double
    public let bottomLeftA: Double
    public let bottomLeftB: Double
    public let bottomLeftLightness: Double

    public init(radius: Double, cornerA: Double, cornerB: Double, cornerLightness: Double,
                bottomLeftA: Double = 0, bottomLeftB: Double = 0, bottomLeftLightness: Double = 0) {
        self.radius = radius
        self.cornerA = cornerA
        self.cornerB = cornerB
        self.cornerLightness = cornerLightness
        self.bottomLeftA = bottomLeftA
        self.bottomLeftB = bottomLeftB
        self.bottomLeftLightness = bottomLeftLightness
    }

    /// Renders the look over 8-bit sRGB RGBA pixels (row 0 = top). Alpha is kept.
    public func render(rgba: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard width > 1, height > 1, rgba.count >= width * height * 4 else { return rgba }
        var out = rgba
        for y in 0..<height {
            let v = Double(y) / Double(height - 1)
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)
                let i = (y * width + x) * 4
                let lightness = Oklab.from(srgb: (Double(rgba[i]) / 255, Double(rgba[i + 1]) / 255, Double(rgba[i + 2]) / 255)).l
                let dTR = hypot(1 - u, v) / radius
                let dBL = hypot(u, 1 - v) / 1.2
                let wTR = exp(-dTR * dTR)
                let wBL = exp(-dBL * dBL)
                // Pale monochrome base: lifted, half contrast, darker toward the bottom
                let l = 0.43 + 0.50 * lightness - 0.35 * v + cornerLightness * wTR + bottomLeftLightness * wBL
                let rgb = Oklab.toSRGB(l: l, a: cornerA * wTR + bottomLeftA * wBL, b: cornerB * wTR + bottomLeftB * wBL)
                out[i] = UInt8((rgb.0 * 255).rounded())
                out[i + 1] = UInt8((rgb.1 * 255).rounded())
                out[i + 2] = UInt8((rgb.2 * 255).rounded())
            }
        }
        return out
    }
}

public extension PhotographicStyleID {
    var thumbnailLook: StyleThumbnailLook {
        switch self {
        case .coolRose: return .init(radius: 0.65, cornerA: -0.024, cornerB: -0.046, cornerLightness: 0.014, bottomLeftA: 0.008, bottomLeftLightness: 0.008)
        case .neutral: return .init(radius: 0.40, cornerA: 0.002, cornerB: -0.027, cornerLightness: 0.006, bottomLeftA: 0.010, bottomLeftB: 0.005, bottomLeftLightness: 0.007)
        case .bright: return .init(radius: 0.75, cornerA: -0.009, cornerB: 0.022, cornerLightness: 0.145, bottomLeftA: 0.055, bottomLeftB: 0.003, bottomLeftLightness: -0.012)
        case .roseGold: return .init(radius: 0.90, cornerA: 0.028, cornerB: 0.033, cornerLightness: 0.025, bottomLeftA: -0.004, bottomLeftB: 0.005, bottomLeftLightness: -0.006)
        case .gold: return .init(radius: 0.80, cornerA: 0.018, cornerB: 0.103, cornerLightness: -0.019)
        case .amber: return .init(radius: 0.90, cornerA: 0.034, cornerB: 0.055, cornerLightness: -0.007)
        case .standard: return .init(radius: 0.90, cornerA: -0.012, cornerB: -0.016, cornerLightness: 0)
        case .vibrant: return .init(radius: 0.45, cornerA: 0.093, cornerB: 0.045, cornerLightness: -0.115, bottomLeftA: -0.025)
        case .natural: return .init(radius: 1.45, cornerA: -0.001, cornerB: -0.028, cornerLightness: 0.018, bottomLeftB: 0.018)
        case .luminous: return .init(radius: 0.65, cornerA: 0.028, cornerB: -0.021, cornerLightness: -0.068, bottomLeftA: -0.020, bottomLeftB: -0.007)
        case .dramatic: return .init(radius: 0.55, cornerA: -0.081, cornerB: -0.058, cornerLightness: -0.060, bottomLeftB: 0.014)
        case .quiet: return .init(radius: 0.85, cornerA: 0.015, cornerB: 0.050, cornerLightness: 0.028, bottomLeftA: -0.010)
        case .cozy: return .init(radius: 0.45, cornerA: 0.044, cornerB: 0.067, cornerLightness: -0.101)
        case .ethereal: return .init(radius: 0.80, cornerA: -0.004, cornerB: -0.050, cornerLightness: -0.005)
        case .mutedBW: return .init(radius: 0.40, cornerA: 0, cornerB: 0, cornerLightness: 0.042, bottomLeftLightness: 0.104)
        case .starkBW: return .init(radius: 0.70, cornerA: 0, cornerB: 0, cornerLightness: 0.078)
        }
    }
}

/// Oklab (D65) <-> sRGB, same matrices as the Metal style kernel.
enum Oklab {
    static func from(srgb c: (Double, Double, Double)) -> (l: Double, a: Double, b: Double) {
        func lin(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = lin(c.0), g = lin(c.1), b = lin(c.2)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    /// Clamped to 0...1 sRGB.
    static func toSRGB(l L: Double, a: Double, b: Double) -> (Double, Double, Double) {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        func enc(_ x: Double) -> Double {
            let c = min(max(x, 0), 1)
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        return (enc(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                enc(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                enc(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}
