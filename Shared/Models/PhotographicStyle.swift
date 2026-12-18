import Foundation

/// Pure Foundation RGB color token (0...1 per channel) so `Shared/` never imports SwiftUI/UIKit.
public struct RGBColorToken: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public enum PhotographicStyleCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case undertone
    case mood

    public var displayName: String {
        switch self {
        case .undertone: return "Subtons"
        case .mood: return "Atmosferas"
        }
    }
}

/// Photographic Styles 3 (iPhone 18 Pro) — 16 official looks split across Undertones (7) and Moods (9).
public enum PhotographicStyleID: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    // Undertones / Subtons (7)
    case standard
    case coolRose
    case neutral
    case roseGold
    case gold
    case amber
    case bright

    // Moods / Atmosferas (9)
    case vibrant
    case natural
    case luminous
    case dramatic
    case quiet
    case cozy
    case ethereal
    case mutedBW
    case starkBW

    public var id: String { rawValue }

    /// Backward-compatible decoder mapping removed v1 style identifiers (`cinema`, `luminousBW`) safely.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "standard"
        if let direct = PhotographicStyleID(rawValue: raw) {
            self = direct
            return
        }
        switch raw {
        case "cinema":
            self = .dramatic
        case "luminousBW":
            self = .mutedBW
        default:
            self = .standard
        }
    }

    public var category: PhotographicStyleCategory {
        switch self {
        case .standard, .coolRose, .neutral, .roseGold, .gold, .amber, .bright:
            return .undertone
        case .vibrant, .natural, .luminous, .dramatic, .quiet, .cozy, .ethereal, .mutedBW, .starkBW:
            return .mood
        }
    }

    public static var undertones: [PhotographicStyleID] {
        allCases.filter { $0.category == .undertone }
    }

    public static var nonStandardUndertones: [PhotographicStyleID] {
        undertones.filter { $0 != .standard }
    }

    public static var moods: [PhotographicStyleID] {
        allCases.filter { $0.category == .mood }
    }

    /// Official Apple Photos carousel order: Subtons (6) | Padrão (1) | Atmosferas (9).
    public static var carouselOrder: [PhotographicStyleID] {
        nonStandardUndertones + [.standard] + moods
    }

    public var profile: PhotographicStyleProfile {
        PhotographicStyleProfile.profile(for: self)
    }
}

public struct PhotographicStyleProfile: Equatable, Hashable, Sendable {
    public let id: PhotographicStyleID
    public let displayName: String
    public let shortName: String
    public let uppercaseLabel: String
    public let subtitle: String
    public let category: PhotographicStyleCategory
    public let isMonochrome: Bool

    /// Official 2D Pad & Palette defaults on `-100...100` (Tone, Color) and `0...100` (Palette).
    public let defaultTone: Double
    public let defaultColor: Double
    public let defaultPaletteIntensity: Double

    /// Optical colorimetric base profile.
    public let temperatureShift: Double
    public let tintShift: Double
    public let contrastDelta: Double
    public let shadowLift: Double
    public let highlightRoll: Double
    public let saturationScale: Double

    /// 4 corner colors [topLeading, topTrailing, bottomLeading, bottomTrailing] for the 2D Pad.
    public let padPalette: [RGBColorToken]

    /// 9 RGB stops (3x3 grid) synthesized from `padPalette` for smooth `MeshGradient` interpolation.
    public var meshPalette: [RGBColorToken] {
        guard padPalette.count == 4 else { return Array(repeating: .init(red: 0.3, green: 0.3, blue: 0.3), count: 9) }
        let tl = padPalette[0]
        let tr = padPalette[1]
        let bl = padPalette[2]
        let br = padPalette[3]
        func mix(_ a: RGBColorToken, _ b: RGBColorToken, t: Double = 0.5) -> RGBColorToken {
            RGBColorToken(
                red: a.red + (b.red - a.red) * t,
                green: a.green + (b.green - a.green) * t,
                blue: a.blue + (b.blue - a.blue) * t
            )
        }
        let tm = mix(tl, tr)
        let ml = mix(tl, bl)
        let mr = mix(tr, br)
        let bm = mix(bl, br)
        let center = mix(ml, mr)
        return [tl, tm, tr, ml, center, mr, bl, bm, br]
    }

    public static func profile(for id: PhotographicStyleID) -> PhotographicStyleProfile {
        switch id {
        // MARK: - Subtons (7)
        case .standard:
            return PhotographicStyleProfile(
                id: .standard,
                displayName: "Padrão",
                shortName: "Padrão",
                uppercaseLabel: "PADRÃO",
                subtitle: "Equilíbrio óptico fiel",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 0,
                defaultColor: 0,
                defaultPaletteIntensity: 50,
                temperatureShift: 0.0,
                tintShift: 0.0,
                contrastDelta: 0.0,
                shadowLift: 0.0,
                highlightRoll: 0.0,
                saturationScale: 1.0,
                padPalette: [
                    .init(red: 0.36, green: 0.37, blue: 0.40),
                    .init(red: 0.64, green: 0.62, blue: 0.60),
                    .init(red: 0.14, green: 0.15, blue: 0.17),
                    .init(red: 0.34, green: 0.32, blue: 0.31)
                ]
            )

        case .coolRose:
            return PhotographicStyleProfile(
                id: .coolRose,
                displayName: "Rosa Frio",
                shortName: "Rosa Frio",
                uppercaseLabel: "ROSA FRIO",
                subtitle: "Pele limpa com nuances rosadas frias",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 8,
                defaultColor: -15,
                defaultPaletteIntensity: 65,
                temperatureShift: -0.14,
                tintShift: 0.18,
                contrastDelta: 0.04,
                shadowLift: 0.03,
                highlightRoll: -0.02,
                saturationScale: 0.96,
                padPalette: [
                    .init(red: 0.48, green: 0.44, blue: 0.56),
                    .init(red: 0.84, green: 0.64, blue: 0.72),
                    .init(red: 0.16, green: 0.15, blue: 0.22),
                    .init(red: 0.42, green: 0.29, blue: 0.36)
                ]
            )

        case .neutral:
            return PhotographicStyleProfile(
                id: .neutral,
                displayName: "Neutro",
                shortName: "Neutro",
                uppercaseLabel: "NEUTRO",
                subtitle: "Tons de pele calibrados e suaves",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 0,
                defaultColor: -6,
                defaultPaletteIntensity: 55,
                temperatureShift: -0.02,
                tintShift: 0.01,
                contrastDelta: -0.04,
                shadowLift: 0.04,
                highlightRoll: -0.04,
                saturationScale: 0.92,
                padPalette: [
                    .init(red: 0.44, green: 0.43, blue: 0.41),
                    .init(red: 0.74, green: 0.71, blue: 0.67),
                    .init(red: 0.17, green: 0.17, blue: 0.16),
                    .init(red: 0.38, green: 0.35, blue: 0.33)
                ]
            )

        case .roseGold:
            return PhotographicStyleProfile(
                id: .roseGold,
                displayName: "Ouro Rosa",
                shortName: "Ouro Rosa",
                uppercaseLabel: "OURO ROSA",
                subtitle: "Pêssego suave com brilho quente",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 12,
                defaultColor: 14,
                defaultPaletteIntensity: 66,
                temperatureShift: 0.14,
                tintShift: 0.16,
                contrastDelta: 0.02,
                shadowLift: 0.05,
                highlightRoll: -0.02,
                saturationScale: 1.02,
                padPalette: [
                    .init(red: 0.66, green: 0.43, blue: 0.40),
                    .init(red: 0.93, green: 0.72, blue: 0.62),
                    .init(red: 0.24, green: 0.16, blue: 0.16),
                    .init(red: 0.52, green: 0.34, blue: 0.30)
                ]
            )

        case .gold:
            return PhotographicStyleProfile(
                id: .gold,
                displayName: "Ouro",
                shortName: "Ouro",
                uppercaseLabel: "OURO",
                subtitle: "Luminosidade dourada de fim de tarde",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 10,
                defaultColor: 18,
                defaultPaletteIntensity: 68,
                temperatureShift: 0.22,
                tintShift: -0.04,
                contrastDelta: 0.03,
                shadowLift: 0.04,
                highlightRoll: -0.03,
                saturationScale: 1.04,
                padPalette: [
                    .init(red: 0.58, green: 0.47, blue: 0.24),
                    .init(red: 0.93, green: 0.81, blue: 0.46),
                    .init(red: 0.22, green: 0.18, blue: 0.10),
                    .init(red: 0.52, green: 0.40, blue: 0.18)
                ]
            )

        case .amber:
            return PhotographicStyleProfile(
                id: .amber,
                displayName: "Âmbar",
                shortName: "Âmbar",
                uppercaseLabel: "ÂMBAR",
                subtitle: "Calor de tungstênio e luz solar intensa",
                category: .undertone,
                isMonochrome: false,
                defaultTone: -5,
                defaultColor: 22,
                defaultPaletteIntensity: 70,
                temperatureShift: 0.26,
                tintShift: 0.04,
                contrastDelta: 0.06,
                shadowLift: 0.01,
                highlightRoll: -0.05,
                saturationScale: 1.06,
                padPalette: [
                    .init(red: 0.56, green: 0.35, blue: 0.20),
                    .init(red: 0.92, green: 0.64, blue: 0.32),
                    .init(red: 0.21, green: 0.12, blue: 0.08),
                    .init(red: 0.50, green: 0.29, blue: 0.14)
                ]
            )

        case .bright:
            return PhotographicStyleProfile(
                id: .bright,
                displayName: "Brilhante",
                shortName: "Brilhante",
                uppercaseLabel: "BRILHANTE",
                subtitle: "Altas luzes abertas e pele iluminada",
                category: .undertone,
                isMonochrome: false,
                defaultTone: 26,
                defaultColor: 6,
                defaultPaletteIntensity: 62,
                temperatureShift: 0.04,
                tintShift: 0.02,
                contrastDelta: -0.06,
                shadowLift: 0.16,
                highlightRoll: 0.08,
                saturationScale: 1.03,
                padPalette: [
                    .init(red: 0.64, green: 0.66, blue: 0.70),
                    .init(red: 0.94, green: 0.89, blue: 0.80),
                    .init(red: 0.28, green: 0.30, blue: 0.33),
                    .init(red: 0.58, green: 0.54, blue: 0.49)
                ]
            )

        // MARK: - Atmosferas (9)
        case .vibrant:
            return PhotographicStyleProfile(
                id: .vibrant,
                displayName: "Vibrante",
                shortName: "Vibrante",
                uppercaseLabel: "VIBRANTE",
                subtitle: "Cores vivas com separação limpa",
                category: .mood,
                isMonochrome: false,
                defaultTone: 6,
                defaultColor: 34,
                defaultPaletteIntensity: 76,
                temperatureShift: 0.06,
                tintShift: 0.03,
                contrastDelta: 0.10,
                shadowLift: 0.02,
                highlightRoll: 0.0,
                saturationScale: 1.24,
                padPalette: [
                    .init(red: 0.20, green: 0.50, blue: 0.66),
                    .init(red: 0.88, green: 0.56, blue: 0.22),
                    .init(red: 0.08, green: 0.20, blue: 0.30),
                    .init(red: 0.46, green: 0.26, blue: 0.12)
                ]
            )

        case .natural:
            return PhotographicStyleProfile(
                id: .natural,
                displayName: "Natural",
                shortName: "Natural",
                uppercaseLabel: "NATURAL",
                subtitle: "Contraste orgânico de câmera 35mm",
                category: .mood,
                isMonochrome: false,
                defaultTone: 4,
                defaultColor: 2,
                defaultPaletteIntensity: 58,
                temperatureShift: 0.05,
                tintShift: -0.02,
                contrastDelta: 0.06,
                shadowLift: 0.02,
                highlightRoll: -0.06,
                saturationScale: 0.98,
                padPalette: [
                    .init(red: 0.34, green: 0.44, blue: 0.38),
                    .init(red: 0.74, green: 0.72, blue: 0.58),
                    .init(red: 0.13, green: 0.18, blue: 0.15),
                    .init(red: 0.36, green: 0.35, blue: 0.28)
                ]
            )

        case .luminous:
            return PhotographicStyleProfile(
                id: .luminous,
                displayName: "Luminoso",
                shortName: "Luminoso",
                uppercaseLabel: "LUMINOSO",
                subtitle: "Claridade arejada e realces radiantes",
                category: .mood,
                isMonochrome: false,
                defaultTone: 30,
                defaultColor: 10,
                defaultPaletteIntensity: 70,
                temperatureShift: 0.08,
                tintShift: -0.02,
                contrastDelta: -0.08,
                shadowLift: 0.20,
                highlightRoll: 0.10,
                saturationScale: 1.08,
                padPalette: [
                    .init(red: 0.54, green: 0.68, blue: 0.76),
                    .init(red: 0.96, green: 0.88, blue: 0.68),
                    .init(red: 0.22, green: 0.32, blue: 0.38),
                    .init(red: 0.56, green: 0.48, blue: 0.34)
                ]
            )

        case .dramatic:
            return PhotographicStyleProfile(
                id: .dramatic,
                displayName: "Dramático",
                shortName: "Dramático",
                uppercaseLabel: "DRAMÁTICO",
                subtitle: "Sombras profundas e microcontraste denso",
                category: .mood,
                isMonochrome: false,
                defaultTone: -32,
                defaultColor: -8,
                defaultPaletteIntensity: 78,
                temperatureShift: -0.06,
                tintShift: 0.02,
                contrastDelta: 0.26,
                shadowLift: -0.18,
                highlightRoll: -0.10,
                saturationScale: 0.94,
                padPalette: [
                    .init(red: 0.18, green: 0.28, blue: 0.36),
                    .init(red: 0.68, green: 0.48, blue: 0.30),
                    .init(red: 0.05, green: 0.08, blue: 0.12),
                    .init(red: 0.24, green: 0.16, blue: 0.11)
                ]
            )

        case .quiet:
            return PhotographicStyleProfile(
                id: .quiet,
                displayName: "Silencioso",
                shortName: "Silencioso",
                uppercaseLabel: "SILENCIOSO",
                subtitle: "Saturação contida e atmosfera serena",
                category: .mood,
                isMonochrome: false,
                defaultTone: -12,
                defaultColor: -26,
                defaultPaletteIntensity: 72,
                temperatureShift: -0.10,
                tintShift: -0.03,
                contrastDelta: -0.05,
                shadowLift: 0.06,
                highlightRoll: -0.12,
                saturationScale: 0.74,
                padPalette: [
                    .init(red: 0.35, green: 0.40, blue: 0.45),
                    .init(red: 0.64, green: 0.63, blue: 0.60),
                    .init(red: 0.13, green: 0.16, blue: 0.19),
                    .init(red: 0.30, green: 0.30, blue: 0.29)
                ]
            )

        case .cozy:
            return PhotographicStyleProfile(
                id: .cozy,
                displayName: "Aconchegante",
                shortName: "Aconchego",
                uppercaseLabel: "ACONCHEGANTE",
                subtitle: "Pretos macios e calor analógico",
                category: .mood,
                isMonochrome: false,
                defaultTone: -8,
                defaultColor: 20,
                defaultPaletteIntensity: 74,
                temperatureShift: 0.24,
                tintShift: 0.08,
                contrastDelta: -0.04,
                shadowLift: 0.10,
                highlightRoll: -0.14,
                saturationScale: 0.95,
                padPalette: [
                    .init(red: 0.54, green: 0.36, blue: 0.27),
                    .init(red: 0.85, green: 0.66, blue: 0.48),
                    .init(red: 0.20, green: 0.13, blue: 0.10),
                    .init(red: 0.44, green: 0.31, blue: 0.22)
                ]
            )

        case .ethereal:
            return PhotographicStyleProfile(
                id: .ethereal,
                displayName: "Etéreo",
                shortName: "Etéreo",
                uppercaseLabel: "ETÉREO",
                subtitle: "Difusão suave e luz diáfana",
                category: .mood,
                isMonochrome: false,
                defaultTone: 32,
                defaultColor: -14,
                defaultPaletteIntensity: 68,
                temperatureShift: -0.05,
                tintShift: 0.09,
                contrastDelta: -0.16,
                shadowLift: 0.20,
                highlightRoll: 0.12,
                saturationScale: 0.86,
                padPalette: [
                    .init(red: 0.62, green: 0.66, blue: 0.76),
                    .init(red: 0.90, green: 0.84, blue: 0.82),
                    .init(red: 0.29, green: 0.32, blue: 0.40),
                    .init(red: 0.56, green: 0.50, blue: 0.50)
                ]
            )

        case .mutedBW:
            return PhotographicStyleProfile(
                id: .mutedBW,
                displayName: "P&B Suave",
                shortName: "P&B Suave",
                uppercaseLabel: "P&B SUAVE",
                subtitle: "Gradação tonal macia em papel baritado",
                category: .mood,
                isMonochrome: true,
                defaultTone: 18,
                defaultColor: 0,
                defaultPaletteIntensity: 78,
                temperatureShift: 0.02,
                tintShift: 0.0,
                contrastDelta: 0.06,
                shadowLift: 0.14,
                highlightRoll: -0.04,
                saturationScale: 0.0,
                padPalette: [
                    .init(red: 0.64, green: 0.64, blue: 0.63),
                    .init(red: 0.84, green: 0.84, blue: 0.82),
                    .init(red: 0.24, green: 0.24, blue: 0.24),
                    .init(red: 0.40, green: 0.40, blue: 0.39)
                ]
            )

        case .starkBW:
            return PhotographicStyleProfile(
                id: .starkBW,
                displayName: "P&B Intenso",
                shortName: "P&B Intenso",
                uppercaseLabel: "P&B INTENSO",
                subtitle: "Prata de alto contraste estilo darkroom",
                category: .mood,
                isMonochrome: true,
                defaultTone: -26,
                defaultColor: 0,
                defaultPaletteIntensity: 85,
                temperatureShift: 0.0,
                tintShift: 0.0,
                contrastDelta: 0.34,
                shadowLift: -0.22,
                highlightRoll: 0.08,
                saturationScale: 0.0,
                padPalette: [
                    .init(red: 0.52, green: 0.52, blue: 0.53),
                    .init(red: 0.78, green: 0.78, blue: 0.79),
                    .init(red: 0.06, green: 0.06, blue: 0.07),
                    .init(red: 0.20, green: 0.20, blue: 0.21)
                ]
            )
        }
    }
}

/// Pure Foundation geometry & proximity lens math for the interactive 2D Dot Matrix Pad (`-100...100`).
public struct StylePad2DCoordinates: Equatable, Sendable {
    public let color: Double       // -100.0 ... +100.0 (X axis; locked to 0 for monochrome)
    public let tone: Double        // -100.0 ... +100.0 (Y axis)
    public let snappedToCenter: Bool

    public init(color: Double, tone: Double, snappedToCenter: Bool) {
        self.color = color
        self.tone = tone
        self.snappedToCenter = snappedToCenter
    }
}

public enum StylePad2DMath {
    /// Converts a drag position inside a pad of `(width, height)` into clamped `(color, tone)` in `-100...100`
    /// with optional X-axis locking for monochrome styles and a magnetic center detent around `(0, 0)`.
    public static func coordinates(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        isMonochrome: Bool = false,
        detentRadius: Double = 8.0
    ) -> StylePad2DCoordinates {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        let safeX = x.isFinite ? x : width * 0.5
        let safeY = y.isFinite ? y : height * 0.5
        let rawColor = isMonochrome ? 0.0 : min(max(((safeX / width) * 2.0 - 1.0) * 100.0, -100.0), 100.0)
        let rawTone = min(max((1.0 - (safeY / height) * 2.0) * 100.0, -100.0), 100.0)

        let dist = isMonochrome ? abs(rawTone) : hypot(rawColor, rawTone)
        if dist < detentRadius {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        return StylePad2DCoordinates(color: rawColor, tone: rawTone, snappedToCenter: false)
    }

    /// Maps `(color, tone)` in `-100...100` to normalized `(nx, ny)` in `0...1` (UI top-left origin).
    public static func normalizedPoint(color: Double, tone: Double, isMonochrome: Bool = false) -> (nx: Double, ny: Double) {
        let clampedColor = isMonochrome ? 0.0 : min(max(color.isFinite ? color : 0.0, -100.0), 100.0)
        let clampedTone = min(max(tone.isFinite ? tone : 0.0, -100.0), 100.0)
        return ((clampedColor / 100.0 + 1.0) * 0.5, (1.0 - clampedTone / 100.0) * 0.5)
    }

    /// Smooth raised-cosine / Gaussian proximity falloff in `0...1` driving the Dot Matrix lens wave.
    public static func lensInfluence(distance: Double, radius: Double) -> Double {
        guard distance.isFinite, radius.isFinite, radius > 0 else { return 0.0 }
        let d = max(distance, 0.0)
        guard d < radius else { return 0.0 }
        let t = d / radius
        let cosine = 0.5 * (1.0 + cos(.pi * t))
        let gaussian = exp(-2.4 * t * t)
        return min(max(cosine * 0.55 + gaussian * 0.45, 0.0), 1.0)
    }
}
