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

/// Photographic Styles 3 — 16 curated looks split evenly across Undertones (8) and Moods (8).
public enum PhotographicStyleID: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    // Undertones (8)
    case standard
    case coolRose
    case neutral
    case amber
    case gold
    case roseGold
    case bright
    case natural

    // Moods (8)
    case dramatic
    case quiet
    case cozy
    case ethereal
    case vibrant
    case cinema
    case starkBW
    case luminousBW

    public var id: String { rawValue }

    public var category: PhotographicStyleCategory {
        switch self {
        case .standard, .coolRose, .neutral, .amber, .gold, .roseGold, .bright, .natural:
            return .undertone
        case .dramatic, .quiet, .cozy, .ethereal, .vibrant, .cinema, .starkBW, .luminousBW:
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

    /// Apple Photos carousel layout order: Undertones | Standard | Moods.
    public static var carouselOrder: [PhotographicStyleID] {
        nonStandardUndertones + [.standard] + moods
    }

    public var profile: PhotographicStyleProfile {
        PhotographicStyleProfile.profile(for: self)
    }
}

/// Pure Foundation geometry & proximity lens math for the interactive 2D Dot Matrix Pad.
public struct StylePad2DCoordinates: Equatable, Sendable {
    public let color: Double       // -1.0 ... +1.0 (X axis)
    public let tone: Double        // -1.0 ... +1.0 (Y axis)
    public let snappedToCenter: Bool

    public init(color: Double, tone: Double, snappedToCenter: Bool) {
        self.color = color
        self.tone = tone
        self.snappedToCenter = snappedToCenter
    }
}

public enum StylePad2DMath {
    /// Converts a drag position inside a pad of `(width, height)` into clamped `(color, tone)` in `-1...1`
    /// with an optional magnetic center detent around `(0, 0)`.
    public static func coordinates(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        detentRadius: Double = 0.08
    ) -> StylePad2DCoordinates {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        let safeX = x.isFinite ? x : width * 0.5
        let safeY = y.isFinite ? y : height * 0.5
        let rawColor = min(max((safeX / width) * 2.0 - 1.0, -1.0), 1.0)
        let rawTone = min(max(1.0 - (safeY / height) * 2.0, -1.0), 1.0)

        if hypot(rawColor, rawTone) < detentRadius {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        return StylePad2DCoordinates(color: rawColor, tone: rawTone, snappedToCenter: false)
    }

    /// Maps `(color, tone)` in `-1...1` to normalized `(nx, ny)` in `0...1` (UI top-left origin).
    public static func normalizedPoint(color: Double, tone: Double) -> (nx: Double, ny: Double) {
        let clampedColor = min(max(color.isFinite ? color : 0.0, -1.0), 1.0)
        let clampedTone = min(max(tone.isFinite ? tone : 0.0, -1.0), 1.0)
        return ((clampedColor + 1.0) * 0.5, (1.0 - clampedTone) * 0.5)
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

public struct PhotographicStyleProfile: Equatable, Hashable, Sendable {
    public let id: PhotographicStyleID
    public let displayName: String
    public let shortName: String
    public let subtitle: String
    public let category: PhotographicStyleCategory
    public let defaultTone: Double
    public let defaultColor: Double
    public let defaultPalette: Double
    public let temperatureShift: Double
    public let tintShift: Double
    public let contrastDelta: Double
    public let shadowLift: Double
    public let highlightRoll: Double
    public let saturationScale: Double
    public let isMonochrome: Bool
    /// 9 RGB stops (3x3 grid) driving the reactive MeshGradient in the 2D Tone x Color Pad.
    public let meshPalette: [RGBColorToken]

    public static func profile(for id: PhotographicStyleID) -> PhotographicStyleProfile {
        switch id {
        case .standard:
            return PhotographicStyleProfile(
                id: .standard,
                displayName: "Padrão",
                shortName: "Padrão",
                subtitle: "Equilíbrio óptico fiel",
                category: .undertone,
                defaultTone: 0.0,
                defaultColor: 0.0,
                defaultPalette: 0.5,
                temperatureShift: 0.0,
                tintShift: 0.0,
                contrastDelta: 0.0,
                shadowLift: 0.0,
                highlightRoll: 0.0,
                saturationScale: 1.0,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.28, green: 0.29, blue: 0.31), .init(red: 0.45, green: 0.45, blue: 0.47), .init(red: 0.62, green: 0.60, blue: 0.58),
                    .init(red: 0.21, green: 0.22, blue: 0.24), .init(red: 0.35, green: 0.35, blue: 0.36), .init(red: 0.50, green: 0.48, blue: 0.46),
                    .init(red: 0.13, green: 0.14, blue: 0.15), .init(red: 0.22, green: 0.22, blue: 0.23), .init(red: 0.33, green: 0.31, blue: 0.30)
                ]
            )

        case .coolRose:
            return PhotographicStyleProfile(
                id: .coolRose,
                displayName: "Rosa Frio",
                shortName: "Rosa Frio",
                subtitle: "Pele limpa com nuances frias",
                category: .undertone,
                defaultTone: 0.08,
                defaultColor: -0.15,
                defaultPalette: 0.65,
                temperatureShift: -0.14,
                tintShift: 0.18,
                contrastDelta: 0.04,
                shadowLift: 0.03,
                highlightRoll: -0.02,
                saturationScale: 0.96,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.45, green: 0.42, blue: 0.52), .init(red: 0.68, green: 0.54, blue: 0.62), .init(red: 0.80, green: 0.64, blue: 0.69),
                    .init(red: 0.28, green: 0.26, blue: 0.34), .init(red: 0.48, green: 0.38, blue: 0.44), .init(red: 0.63, green: 0.47, blue: 0.52),
                    .init(red: 0.15, green: 0.14, blue: 0.20), .init(red: 0.27, green: 0.21, blue: 0.26), .init(red: 0.40, green: 0.29, blue: 0.34)
                ]
            )

        case .neutral:
            return PhotographicStyleProfile(
                id: .neutral,
                displayName: "Neutro",
                shortName: "Neutro",
                subtitle: "Tons de pele calibrados e suaves",
                category: .undertone,
                defaultTone: 0.0,
                defaultColor: -0.05,
                defaultPalette: 0.55,
                temperatureShift: -0.02,
                tintShift: 0.01,
                contrastDelta: -0.04,
                shadowLift: 0.04,
                highlightRoll: -0.04,
                saturationScale: 0.92,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.42, green: 0.41, blue: 0.39), .init(red: 0.58, green: 0.56, blue: 0.53), .init(red: 0.72, green: 0.69, blue: 0.65),
                    .init(red: 0.28, green: 0.27, blue: 0.26), .init(red: 0.42, green: 0.40, blue: 0.38), .init(red: 0.56, green: 0.53, blue: 0.49),
                    .init(red: 0.16, green: 0.16, blue: 0.15), .init(red: 0.26, green: 0.25, blue: 0.24), .init(red: 0.36, green: 0.34, blue: 0.32)
                ]
            )

        case .amber:
            return PhotographicStyleProfile(
                id: .amber,
                displayName: "Âmbar",
                shortName: "Âmbar",
                subtitle: "Calor de tungstênio e filme solar",
                category: .undertone,
                defaultTone: -0.05,
                defaultColor: 0.22,
                defaultPalette: 0.7,
                temperatureShift: 0.26,
                tintShift: 0.04,
                contrastDelta: 0.06,
                shadowLift: 0.01,
                highlightRoll: -0.05,
                saturationScale: 1.06,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.58, green: 0.36, blue: 0.22), .init(red: 0.78, green: 0.50, blue: 0.26), .init(red: 0.89, green: 0.65, blue: 0.36),
                    .init(red: 0.39, green: 0.23, blue: 0.14), .init(red: 0.58, green: 0.35, blue: 0.18), .init(red: 0.74, green: 0.48, blue: 0.24),
                    .init(red: 0.20, green: 0.12, blue: 0.08), .init(red: 0.34, green: 0.20, blue: 0.11), .init(red: 0.48, green: 0.29, blue: 0.15)
                ]
            )

        case .gold:
            return PhotographicStyleProfile(
                id: .gold,
                displayName: "Ouro",
                shortName: "Ouro",
                subtitle: "Luminosidade dourada de fim de tarde",
                category: .undertone,
                defaultTone: 0.10,
                defaultColor: 0.18,
                defaultPalette: 0.68,
                temperatureShift: 0.22,
                tintShift: -0.04,
                contrastDelta: 0.03,
                shadowLift: 0.04,
                highlightRoll: -0.03,
                saturationScale: 1.04,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.60, green: 0.49, blue: 0.24), .init(red: 0.80, green: 0.67, blue: 0.34), .init(red: 0.90, green: 0.80, blue: 0.48),
                    .init(red: 0.40, green: 0.32, blue: 0.16), .init(red: 0.59, green: 0.48, blue: 0.23), .init(red: 0.75, green: 0.62, blue: 0.31),
                    .init(red: 0.22, green: 0.17, blue: 0.09), .init(red: 0.35, green: 0.28, blue: 0.13), .init(red: 0.49, green: 0.39, blue: 0.19)
                ]
            )

        case .roseGold:
            return PhotographicStyleProfile(
                id: .roseGold,
                displayName: "Ouro Rosa",
                shortName: "Ouro Rosa",
                subtitle: "Pêssego suave com brilho quente",
                category: .undertone,
                defaultTone: 0.12,
                defaultColor: 0.14,
                defaultPalette: 0.66,
                temperatureShift: 0.14,
                tintShift: 0.16,
                contrastDelta: 0.02,
                shadowLift: 0.05,
                highlightRoll: -0.02,
                saturationScale: 1.02,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.64, green: 0.42, blue: 0.39), .init(red: 0.82, green: 0.57, blue: 0.50), .init(red: 0.91, green: 0.71, blue: 0.62),
                    .init(red: 0.43, green: 0.27, blue: 0.26), .init(red: 0.62, green: 0.40, blue: 0.37), .init(red: 0.76, green: 0.53, blue: 0.47),
                    .init(red: 0.23, green: 0.15, blue: 0.15), .init(red: 0.37, green: 0.23, blue: 0.22), .init(red: 0.51, green: 0.33, blue: 0.30)
                ]
            )

        case .bright:
            return PhotographicStyleProfile(
                id: .bright,
                displayName: "Brilhante",
                shortName: "Brilhante",
                subtitle: "Altas luzes abertas e ar editorial",
                category: .undertone,
                defaultTone: 0.28,
                defaultColor: 0.05,
                defaultPalette: 0.6,
                temperatureShift: 0.04,
                tintShift: 0.02,
                contrastDelta: -0.06,
                shadowLift: 0.16,
                highlightRoll: 0.08,
                saturationScale: 1.03,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.64, green: 0.66, blue: 0.69), .init(red: 0.82, green: 0.80, blue: 0.76), .init(red: 0.93, green: 0.89, blue: 0.82),
                    .init(red: 0.46, green: 0.48, blue: 0.50), .init(red: 0.66, green: 0.64, blue: 0.60), .init(red: 0.80, green: 0.76, blue: 0.70),
                    .init(red: 0.28, green: 0.30, blue: 0.32), .init(red: 0.44, green: 0.43, blue: 0.41), .init(red: 0.58, green: 0.55, blue: 0.51)
                ]
            )

        case .natural:
            return PhotographicStyleProfile(
                id: .natural,
                displayName: "Natural",
                shortName: "Natural",
                subtitle: "Contraste orgânico de câmera 35mm",
                category: .undertone,
                defaultTone: 0.04,
                defaultColor: 0.02,
                defaultPalette: 0.55,
                temperatureShift: 0.05,
                tintShift: -0.02,
                contrastDelta: 0.05,
                shadowLift: 0.02,
                highlightRoll: -0.06,
                saturationScale: 0.98,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.34, green: 0.42, blue: 0.36), .init(red: 0.53, green: 0.58, blue: 0.49), .init(red: 0.72, green: 0.70, blue: 0.59),
                    .init(red: 0.22, green: 0.28, blue: 0.24), .init(red: 0.37, green: 0.41, blue: 0.35), .init(red: 0.54, green: 0.53, blue: 0.44),
                    .init(red: 0.12, green: 0.16, blue: 0.14), .init(red: 0.22, green: 0.25, blue: 0.21), .init(red: 0.34, green: 0.34, blue: 0.28)
                ]
            )

        case .dramatic:
            return PhotographicStyleProfile(
                id: .dramatic,
                displayName: "Dramático",
                shortName: "Dramático",
                subtitle: "Sombras profundas e microcontraste denso",
                category: .mood,
                defaultTone: -0.34,
                defaultColor: -0.08,
                defaultPalette: 0.78,
                temperatureShift: -0.06,
                tintShift: 0.02,
                contrastDelta: 0.26,
                shadowLift: -0.18,
                highlightRoll: -0.10,
                saturationScale: 0.94,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.22, green: 0.25, blue: 0.32), .init(red: 0.38, green: 0.36, blue: 0.38), .init(red: 0.56, green: 0.44, blue: 0.35),
                    .init(red: 0.12, green: 0.14, blue: 0.19), .init(red: 0.24, green: 0.22, blue: 0.24), .init(red: 0.38, green: 0.29, blue: 0.22),
                    .init(red: 0.05, green: 0.06, blue: 0.09), .init(red: 0.11, green: 0.10, blue: 0.12), .init(red: 0.19, green: 0.14, blue: 0.11)
                ]
            )

        case .quiet:
            return PhotographicStyleProfile(
                id: .quiet,
                displayName: "Silencioso",
                shortName: "Silencioso",
                subtitle: "Saturação contida e atmosfera serena",
                category: .mood,
                defaultTone: -0.12,
                defaultColor: -0.26,
                defaultPalette: 0.72,
                temperatureShift: -0.10,
                tintShift: -0.03,
                contrastDelta: -0.05,
                shadowLift: 0.06,
                highlightRoll: -0.12,
                saturationScale: 0.74,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.34, green: 0.39, blue: 0.43), .init(red: 0.49, green: 0.52, blue: 0.54), .init(red: 0.62, green: 0.62, blue: 0.60),
                    .init(red: 0.22, green: 0.26, blue: 0.29), .init(red: 0.34, green: 0.37, blue: 0.38), .init(red: 0.45, green: 0.46, blue: 0.45),
                    .init(red: 0.12, green: 0.15, blue: 0.17), .init(red: 0.20, green: 0.22, blue: 0.23), .init(red: 0.28, green: 0.29, blue: 0.28)
                ]
            )

        case .cozy:
            return PhotographicStyleProfile(
                id: .cozy,
                displayName: "Aconchegante",
                shortName: "Aconchego",
                subtitle: "Pretos macios e calor analógico",
                category: .mood,
                defaultTone: -0.08,
                defaultColor: 0.20,
                defaultPalette: 0.74,
                temperatureShift: 0.24,
                tintShift: 0.08,
                contrastDelta: -0.04,
                shadowLift: 0.10,
                highlightRoll: -0.14,
                saturationScale: 0.95,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.52, green: 0.35, blue: 0.27), .init(red: 0.70, green: 0.50, blue: 0.37), .init(red: 0.83, green: 0.65, blue: 0.49),
                    .init(red: 0.35, green: 0.23, blue: 0.18), .init(red: 0.51, green: 0.35, blue: 0.26), .init(red: 0.66, green: 0.48, blue: 0.36),
                    .init(red: 0.19, green: 0.13, blue: 0.10), .init(red: 0.30, green: 0.21, blue: 0.16), .init(red: 0.42, green: 0.30, blue: 0.23)
                ]
            )

        case .ethereal:
            return PhotographicStyleProfile(
                id: .ethereal,
                displayName: "Etéreo",
                shortName: "Etéreo",
                subtitle: "Difusão suave e luz diáfana",
                category: .mood,
                defaultTone: 0.32,
                defaultColor: -0.14,
                defaultPalette: 0.68,
                temperatureShift: -0.05,
                tintShift: 0.09,
                contrastDelta: -0.16,
                shadowLift: 0.20,
                highlightRoll: 0.12,
                saturationScale: 0.86,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.62, green: 0.66, blue: 0.74), .init(red: 0.78, green: 0.76, blue: 0.82), .init(red: 0.89, green: 0.84, blue: 0.82),
                    .init(red: 0.45, green: 0.49, blue: 0.57), .init(red: 0.62, green: 0.60, blue: 0.66), .init(red: 0.75, green: 0.69, blue: 0.68),
                    .init(red: 0.29, green: 0.32, blue: 0.39), .init(red: 0.43, green: 0.42, blue: 0.47), .init(red: 0.55, green: 0.50, blue: 0.50)
                ]
            )

        case .vibrant:
            return PhotographicStyleProfile(
                id: .vibrant,
                displayName: "Vibrante",
                shortName: "Vibrante",
                subtitle: "Cores vivas com separação limpa",
                category: .mood,
                defaultTone: 0.06,
                defaultColor: 0.36,
                defaultPalette: 0.76,
                temperatureShift: 0.06,
                tintShift: 0.03,
                contrastDelta: 0.10,
                shadowLift: 0.02,
                highlightRoll: 0.0,
                saturationScale: 1.24,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.20, green: 0.48, blue: 0.62), .init(red: 0.46, green: 0.60, blue: 0.44), .init(red: 0.85, green: 0.56, blue: 0.24),
                    .init(red: 0.14, green: 0.33, blue: 0.46), .init(red: 0.34, green: 0.44, blue: 0.33), .init(red: 0.68, green: 0.41, blue: 0.18),
                    .init(red: 0.08, green: 0.19, blue: 0.28), .init(red: 0.20, green: 0.27, blue: 0.21), .init(red: 0.44, green: 0.25, blue: 0.11)
                ]
            )

        case .cinema:
            return PhotographicStyleProfile(
                id: .cinema,
                displayName: "Cinema",
                shortName: "Cinema",
                subtitle: "Sombras petróleo e altas luzes âmbar",
                category: .mood,
                defaultTone: -0.22,
                defaultColor: 0.12,
                defaultPalette: 0.82,
                temperatureShift: 0.12,
                tintShift: -0.10,
                contrastDelta: 0.18,
                shadowLift: -0.06,
                highlightRoll: -0.14,
                saturationScale: 0.92,
                isMonochrome: false,
                meshPalette: [
                    .init(red: 0.14, green: 0.34, blue: 0.38), .init(red: 0.39, green: 0.43, blue: 0.38), .init(red: 0.78, green: 0.52, blue: 0.28),
                    .init(red: 0.09, green: 0.23, blue: 0.27), .init(red: 0.25, green: 0.29, blue: 0.27), .init(red: 0.57, green: 0.37, blue: 0.20),
                    .init(red: 0.05, green: 0.13, blue: 0.16), .init(red: 0.14, green: 0.17, blue: 0.16), .init(red: 0.34, green: 0.22, blue: 0.12)
                ]
            )

        case .starkBW:
            return PhotographicStyleProfile(
                id: .starkBW,
                displayName: "P&B Intenso",
                shortName: "P&B Intenso",
                subtitle: "Prata de alto contraste estilo darkroom",
                category: .mood,
                defaultTone: -0.28,
                defaultColor: 0.0,
                defaultPalette: 0.85,
                temperatureShift: 0.0,
                tintShift: 0.0,
                contrastDelta: 0.34,
                shadowLift: -0.22,
                highlightRoll: 0.08,
                saturationScale: 0.0,
                isMonochrome: true,
                meshPalette: [
                    .init(red: 0.30, green: 0.30, blue: 0.31), .init(red: 0.52, green: 0.52, blue: 0.53), .init(red: 0.76, green: 0.76, blue: 0.77),
                    .init(red: 0.16, green: 0.16, blue: 0.17), .init(red: 0.30, green: 0.30, blue: 0.31), .init(red: 0.48, green: 0.48, blue: 0.49),
                    .init(red: 0.05, green: 0.05, blue: 0.05), .init(red: 0.12, green: 0.12, blue: 0.13), .init(red: 0.22, green: 0.22, blue: 0.23)
                ]
            )

        case .luminousBW:
            return PhotographicStyleProfile(
                id: .luminousBW,
                displayName: "P&B Luminoso",
                shortName: "P&B Claro",
                subtitle: "Gradação tonal suave em papel baritado",
                category: .mood,
                defaultTone: 0.22,
                defaultColor: 0.0,
                defaultPalette: 0.78,
                temperatureShift: 0.04,
                tintShift: 0.0,
                contrastDelta: 0.08,
                shadowLift: 0.14,
                highlightRoll: 0.04,
                saturationScale: 0.0,
                isMonochrome: true,
                meshPalette: [
                    .init(red: 0.56, green: 0.55, blue: 0.53), .init(red: 0.74, green: 0.73, blue: 0.70), .init(red: 0.89, green: 0.88, blue: 0.85),
                    .init(red: 0.38, green: 0.37, blue: 0.36), .init(red: 0.56, green: 0.55, blue: 0.53), .init(red: 0.72, green: 0.71, blue: 0.68),
                    .init(red: 0.21, green: 0.21, blue: 0.20), .init(red: 0.34, green: 0.34, blue: 0.33), .init(red: 0.48, green: 0.47, blue: 0.45)
                ]
            )
        }
    }
}

public enum TextureMode: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case none
    case fineFilm
    case silverHalide
    case organicPaper
    case softGlow

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "Limpo"
        case .fineFilm: return "Filme 35mm"
        case .silverHalide: return "Prata 400"
        case .organicPaper: return "Matte"
        case .softGlow: return "Halation"
        }
    }

    public var recommendedGrainSize: Double {
        switch self {
        case .none: return 0.35
        case .fineFilm: return 0.32
        case .silverHalide: return 0.68
        case .organicPaper: return 0.50
        case .softGlow: return 0.25
        }
    }
}
