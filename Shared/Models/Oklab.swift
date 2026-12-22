import Foundation

/// Oklab (D65), same matrices as the Metal style kernel.
public enum Oklab {
    public static func from(srgb c: (Double, Double, Double)) -> (l: Double, a: Double, b: Double) {
        func lin(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = lin(c.0), g = lin(c.1), b = lin(c.2)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    /// 0...1 likelihood that a colour is human skin, from very dark to very fair. Neutral greys score 0.
    /// Only meaningful inside a detected person: sand and wood share these hues.
    public static func skinLikelihood(srgb: (Double, Double, Double)) -> Double {
        func step(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
            let t = min(max((x - e0) / (e1 - e0), 0), 1)
            return t * t * (3 - 2 * t)
        }
        let lab = from(srgb: srgb)
        let chroma = hypot(lab.a, lab.b)
        let hue = atan2(lab.b, lab.a) // skin spans roughly 0.35...1.18 rad
        return step(0.10, 0.36, hue) * (1 - step(1.12, 1.36, hue))
            * step(0.014, 0.034, chroma) * (1 - step(0.150, 0.215, chroma))
            * step(0.18, 0.30, lab.l) * (1 - step(0.94, 0.99, lab.l))
    }
}
