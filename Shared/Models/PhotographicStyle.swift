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

/// Official Photographic Styles 3 family taxonomy (`SUBTONS` | `PADRÃO` (nil) | `AMBIENTE`).
public enum PhotographicStyleCategory: String, Codable, CaseIterable, Sendable, Hashable {
    case undertone
    case standard
    case mood

    public var displayName: String {
        switch self {
        case .undertone: return "Subtons"
        case .standard: return "Padrão"
        case .mood: return "Ambiente"
        }
    }

    /// Uppercase badge displayed beneath `ESTILOS` (`nil` for `PADRÃO`).
    public var badgeTitle: String? {
        switch self {
        case .undertone: return "SUBTONS"
        case .standard: return nil
        case .mood: return "AMBIENTE"
        }
    }
}

/// Official 16 Photographic Styles 3 (iPhone 18 Pro / iOS 27) in exact carousel order (left -> right):
/// 6 SUBTONS | DIVISOR | PADRÃO | DIVISOR | 9 AMBIENTE.
public enum PhotographicStyleID: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    // 1...6 — SUBTONS
    case coolRose
    case neutral
    case bright
    case roseGold
    case gold
    case amber

    // 7 — PADRÃO
    case standard

    // 8...16 — AMBIENTE
    case natural
    case vibrant
    case luminous
    case dramatic
    case quiet
    case cozy
    case ethereal
    case mutedBW
    case starkBW

    public var id: String { rawValue }

    /// Backward-compatible decoder supporting raw IDs, legacy v1 IDs (`cinema`, `luminousBW`), and Apple `cast` names.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "standard"
        if let direct = PhotographicStyleID(rawValue: raw) {
            self = direct
            return
        }
        if let byCast = PhotographicStyleID.from(castName: raw) {
            self = byCast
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
        case .coolRose, .neutral, .bright, .roseGold, .gold, .amber:
            return .undertone
        case .standard:
            return .standard
        case .natural, .vibrant, .luminous, .dramatic, .quiet, .cozy, .ethereal, .mutedBW, .starkBW:
            return .mood
        }
    }

    public var familyBadgeTitle: String? {
        category.badgeTitle
    }

    /// Left 6 Undertone styles in exact carousel order.
    public static var undertones: [PhotographicStyleID] {
        [.coolRose, .neutral, .bright, .roseGold, .gold, .amber]
    }

    /// Alias preserving source compatibility.
    public static var nonStandardUndertones: [PhotographicStyleID] {
        undertones
    }

    /// Right 9 Mood / Ambiente styles in exact carousel order.
    public static var moods: [PhotographicStyleID] {
        [.vibrant, .natural, .luminous, .dramatic, .quiet, .cozy, .ethereal, .mutedBW, .starkBW]
    }

    /// Exact iPhone 18 Pro carousel order (left -> right):
    /// `[coolRose, neutral, bright, roseGold, gold, amber] | [standard] | [vibrant, natural, luminous, dramatic, quiet, cozy, ethereal, mutedBW, starkBW]`
    public static var carouselOrder: [PhotographicStyleID] {
        undertones + [.standard] + moods
    }

    /// Maps Apple MakerApple tag `0x0054` (`"84"`) `_4` identifier (`1...16`) to the official style.
    public static func from(makerAppleID: Int) -> PhotographicStyleID? {
        allCases.first { $0.profile.makerAppleID == makerAppleID }
    }

    /// Maps Apple `SemanticStyle` internal `cast` string (e.g. `"GoldWarm"`, `"Long Gray"`, `"StarkBW"`) to the official style.
    public static func from(castName: String) -> PhotographicStyleID? {
        let normalized = castName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")

        return allCases.first { style in
            let candidate = style.profile.castName
                .lowercased()
                .replacingOccurrences(of: " ", with: "")
            return candidate == normalized || style.rawValue.lowercased() == normalized
        }
    }

    public var profile: PhotographicStyleProfile {
        PhotographicStyleProfile.profile(for: self)
    }
}

/// Complete calibrated profile for each of the 16 Photographic Styles 3:
/// - PT-BR naming & family taxonomy
/// - Apple MakerApple tag 84 (`_4`) and `SemanticStyle` `cast` mapping
/// - Normalized (`-1...1` / `0...1`) and UI (`-50...50` / `0...100`) defaults + paired default Texture & Grain
/// - Perceptual Oklab (D65) color-shaping parameters with skin/environment separation
/// - 4-corner 2D Pad visual gradient palette
public struct PhotographicStyleProfile: Equatable, Hashable, Sendable {
    public let id: PhotographicStyleID
    public let displayName: String
    public let shortName: String
    public let uppercaseLabel: String
    public let subtitle: String
    public let category: PhotographicStyleCategory
    public let castName: String
    public let makerAppleID: Int
    public let isMonochrome: Bool

    /// Normalized defaults (`-1.0...1.0` for Tone/Color, `0.0...1.0` for Palette).
    public let defaultNormalizedTone: Double
    public let defaultNormalizedColor: Double
    public let defaultNormalizedPalette: Double

    /// Paired default optical Texture & Grain for this style.
    public let defaultTextureMode: PhotoTextureMode
    public let defaultTextureIntensity: Double // 0...100
    public let defaultGrainEnabled: Bool

    /// UI-scale defaults (`-50...+50` for Tone/Color, `0...100` for Palette).
    public var defaultTone: Double { defaultNormalizedTone * 50.0 }
    public var defaultColor: Double { isMonochrome ? 0.0 : defaultNormalizedColor * 50.0 }
    public var defaultPaletteIntensity: Double { defaultNormalizedPalette * 100.0 }

    /// Perceptual Oklab (D65) color engine parameters.
    public let oklabSkinShiftA: Double      // red-green axis bias for skin mask
    public let oklabSkinShiftB: Double      // yellow-blue axis bias for skin mask
    public let oklabSkinLumaBias: Double    // midtone lightness lift/drop for skin
    public let oklabEnvShiftA: Double       // environment / background a-axis bias
    public let oklabEnvShiftB: Double       // environment / background b-axis bias
    public let oklabChromaScale: Double     // perceptual chroma multiplier (0.0 for mono)
    public let oklabMidtoneContrast: Double // S-curve contrast shaping in Oklab L
    public let oklabBlackLift: Double       // organic black toe lift in Oklab L
    public let oklabHighlightRoll: Double   // highlight rolloff / brightness headroom
    public let oklabShadowTintA: Double     // shadow split-tone a-axis
    public let oklabShadowTintB: Double     // shadow split-tone b-axis
    public let oklabHighlightTintA: Double  // highlight split-tone a-axis
    public let oklabHighlightTintB: Double  // highlight split-tone b-axis
    /// Midtone lightness lift (bell-shaped in Oklab L), fitted to iPhone reference captures.
    public var oklabMidLift: Double = 0
    /// Sky-only Oklab cast and lightness lift (blue-sky prior in the kernel), fitted to iPhone reference captures.
    public var oklabSkyShiftA: Double = 0
    public var oklabSkyShiftB: Double = 0
    public var oklabSkyLift: Double = 0
    public let skinProtection: Double       // 0...1 attenuation of aggressive mood casts on skin

    /// 4 corner colors `[topLeading, topTrailing, bottomLeading, bottomTrailing]` for the 2D Pad.
    public let padPalette: [RGBColorToken]

    /// 9 RGB stops (3×3 grid) synthesized from `padPalette` for smooth `MeshGradient` interpolation.
    public var meshPalette: [RGBColorToken] {
        guard padPalette.count == 4 else {
            return Array(repeating: .init(red: 0.3, green: 0.3, blue: 0.3), count: 9)
        }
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
        // MARK: - 1...6 SUBTONS
        case .coolRose:
            return PhotographicStyleProfile(
                id: .coolRose,
                displayName: "Rosa Frio",
                shortName: "Rosa Frio",
                uppercaseLabel: "ROSA FRIO",
                subtitle: "Subtom rosado frio com pele luminosa e fundo neutro",
                category: .undertone,
                castName: "Cool",
                makerAppleID: 5,
                isMonochrome: false,
                defaultNormalizedTone: 0.35,
                defaultNormalizedColor: -0.10,
                defaultNormalizedPalette: 0.75,
                defaultTextureMode: .softSkin,
                defaultTextureIntensity: 30,
                defaultGrainEnabled: false,
                oklabSkinShiftA: -0.0167,
                oklabSkinShiftB: 0.0175,
                oklabSkinLumaBias: 0.0021,
                oklabEnvShiftA: 0.0003,
                oklabEnvShiftB: -0.0125,
                oklabChromaScale: 0.6994,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.1245,
                oklabHighlightRoll: -0.0312,
                oklabShadowTintA: -0.0111,
                oklabShadowTintB: -0.0128,
                oklabHighlightTintA: -0.0016,
                oklabHighlightTintB: -0.0235,
                oklabMidLift: 0.0309,
                oklabSkyShiftA: -0.0015,
                oklabSkyShiftB: 0.0116,
                oklabSkyLift: -0.0003,
                skinProtection: 0.25,
                padPalette: [
                    .init(red: 0.52, green: 0.48, blue: 0.58),
                    .init(red: 0.88, green: 0.67, blue: 0.76),
                    .init(red: 0.16, green: 0.15, blue: 0.22),
                    .init(red: 0.44, green: 0.29, blue: 0.37)
                ]
            )

        case .neutral:
            return PhotographicStyleProfile(
                id: .neutral,
                displayName: "Neutro",
                shortName: "Neutro",
                uppercaseLabel: "NEUTRO",
                subtitle: "Subtons de pele equilibrados com meios-tons limpos",
                category: .undertone,
                castName: "Neutral",
                makerAppleID: 2,
                isMonochrome: false,
                defaultNormalizedTone: 0.40,
                defaultNormalizedColor: -0.10,
                defaultNormalizedPalette: 0.80,
                defaultTextureMode: .standard,
                defaultTextureIntensity: 0,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0068,
                oklabSkinShiftB: -0.0167,
                oklabSkinLumaBias: -0.0139,
                oklabEnvShiftA: 0.0007,
                oklabEnvShiftB: 0.0018,
                oklabChromaScale: 0.9669,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.0919,
                oklabHighlightRoll: -0.0879,
                oklabShadowTintA: -0.0047,
                oklabShadowTintB: -0.0213,
                oklabHighlightTintA: -0.0052,
                oklabHighlightTintB: -0.0317,
                oklabMidLift: 0.0485,
                oklabSkyShiftA: 0.0064,
                oklabSkyShiftB: 0.0205,
                oklabSkyLift: 0.0012,
                skinProtection: 0.30,
                padPalette: [
                    .init(red: 0.48, green: 0.47, blue: 0.45),
                    .init(red: 0.78, green: 0.75, blue: 0.70),
                    .init(red: 0.18, green: 0.18, blue: 0.17),
                    .init(red: 0.40, green: 0.38, blue: 0.35)
                ]
            )

        case .bright:
            return PhotographicStyleProfile(
                id: .bright,
                displayName: "Luminoso",
                shortName: "Luminoso",
                uppercaseLabel: "LUMINOSO",
                subtitle: "Pele iluminada com altas luzes limpas e ar fresco",
                category: .undertone,
                castName: "BrightPop",
                makerAppleID: 16,
                isMonochrome: false,
                defaultNormalizedTone: 0.18,
                defaultNormalizedColor: 0.00,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .softSkin,
                defaultTextureIntensity: 25,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0021,
                oklabSkinShiftB: 0.0024,
                oklabSkinLumaBias: 0.0071,
                oklabEnvShiftA: 0.001,
                oklabEnvShiftB: 0.0022,
                oklabChromaScale: 1.0095,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.0676,
                oklabHighlightRoll: -0.03,
                oklabShadowTintA: -0.011,
                oklabShadowTintB: -0.0194,
                oklabHighlightTintA: 0.0009,
                oklabHighlightTintB: -0.0001,
                oklabMidLift: 0.0056,
                oklabSkyShiftA: 0.0001,
                oklabSkyShiftB: -0.0048,
                oklabSkyLift: -0.0064,
                skinProtection: 0.30,
                padPalette: [
                    .init(red: 0.66, green: 0.68, blue: 0.72),
                    .init(red: 0.96, green: 0.91, blue: 0.80),
                    .init(red: 0.28, green: 0.30, blue: 0.33),
                    .init(red: 0.58, green: 0.54, blue: 0.48)
                ]
            )

        case .roseGold:
            return PhotographicStyleProfile(
                id: .roseGold,
                displayName: "Ouro Rosa",
                shortName: "Ouro Rosa",
                uppercaseLabel: "OURO ROSA",
                subtitle: "Calor pêssego rosado suave nos subtons de pele",
                category: .undertone,
                castName: "BlushWarm",
                makerAppleID: 3,
                isMonochrome: false,
                defaultNormalizedTone: -0.20,
                defaultNormalizedColor: -0.20,
                defaultNormalizedPalette: 0.75,
                defaultTextureMode: .glow,
                defaultTextureIntensity: 30,
                defaultGrainEnabled: false,
                oklabSkinShiftA: -0.0031,
                oklabSkinShiftB: -0.0117,
                oklabSkinLumaBias: 0.0286,
                oklabEnvShiftA: 0.0056,
                oklabEnvShiftB: 0.0029,
                oklabChromaScale: 1.0995,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.171,
                oklabHighlightRoll: 0.0283,
                oklabShadowTintA: 0.0026,
                oklabShadowTintB: 0.0066,
                oklabHighlightTintA: 0.0076,
                oklabHighlightTintB: 0.0077,
                oklabMidLift: -0.0257,
                oklabSkyShiftA: 0.0008,
                oklabSkyShiftB: 0.0063,
                oklabSkyLift: -0.0065,
                skinProtection: 0.20,
                padPalette: [
                    .init(red: 0.64, green: 0.44, blue: 0.42),
                    .init(red: 0.95, green: 0.73, blue: 0.64),
                    .init(red: 0.22, green: 0.15, blue: 0.16),
                    .init(red: 0.54, green: 0.34, blue: 0.31)
                ]
            )

        case .gold:
            return PhotographicStyleProfile(
                id: .gold,
                displayName: "Dourado",
                shortName: "Dourado",
                uppercaseLabel: "DOURADO",
                subtitle: "Luminosidade dourada quente com pele natural",
                category: .undertone,
                castName: "GoldWarm",
                makerAppleID: 14,
                isMonochrome: false,
                defaultNormalizedTone: 0.20,
                defaultNormalizedColor: 0.10,
                defaultNormalizedPalette: 0.85,
                defaultTextureMode: .softSkin,
                defaultTextureIntensity: 30,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0072,
                oklabSkinShiftB: 0.0006,
                oklabSkinLumaBias: -0.005,
                oklabEnvShiftA: -0.0038,
                oklabEnvShiftB: -0.0061,
                oklabChromaScale: 0.9918,
                oklabMidtoneContrast: -0.25,
                oklabBlackLift: -0.0817,
                oklabHighlightRoll: 0.0398,
                oklabShadowTintA: 0.0231,
                oklabShadowTintB: 0.031,
                oklabHighlightTintA: 0.0167,
                oklabHighlightTintB: 0.0223,
                oklabMidLift: 0.0391,
                oklabSkyShiftA: 0.0034,
                oklabSkyShiftB: 0.0015,
                oklabSkyLift: 0.0058,
                skinProtection: 0.20,
                padPalette: [
                    .init(red: 0.64, green: 0.60, blue: 0.44),
                    .init(red: 0.95, green: 0.78, blue: 0.22),
                    .init(red: 0.21, green: 0.19, blue: 0.14),
                    .init(red: 0.48, green: 0.34, blue: 0.08)
                ]
            )

        case .amber:
            return PhotographicStyleProfile(
                id: .amber,
                displayName: "Âmbar",
                shortName: "Âmbar",
                uppercaseLabel: "ÂMBAR",
                subtitle: "Subtom bronzeado âmbar com calor solar intenso",
                category: .undertone,
                castName: "TanWarm",
                makerAppleID: 4,
                isMonochrome: false,
                defaultNormalizedTone: 0.20,
                defaultNormalizedColor: 0.20,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .glow,
                defaultTextureIntensity: 35,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0055,
                oklabSkinShiftB: -0.0007,
                oklabSkinLumaBias: 0.0157,
                oklabEnvShiftA: 0.0017,
                oklabEnvShiftB: 0.0014,
                oklabChromaScale: 0.9368,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.1099,
                oklabHighlightRoll: 0.0007,
                oklabShadowTintA: 0.0029,
                oklabShadowTintB: 0.0051,
                oklabHighlightTintA: 0.0116,
                oklabHighlightTintB: 0.0129,
                oklabMidLift: -0.0107,
                oklabSkyShiftA: -0.005,
                oklabSkyShiftB: -0.0034,
                oklabSkyLift: -0.0063,
                skinProtection: 0.20,
                padPalette: [
                    .init(red: 0.58, green: 0.38, blue: 0.22),
                    .init(red: 0.94, green: 0.65, blue: 0.28),
                    .init(red: 0.20, green: 0.12, blue: 0.08),
                    .init(red: 0.50, green: 0.28, blue: 0.12)
                ]
            )

        // MARK: - 7 PADRÃO
        case .standard:
            return PhotographicStyleProfile(
                id: .standard,
                displayName: "Padrão",
                shortName: "Padrão",
                uppercaseLabel: "PADRÃO",
                subtitle: "Equilíbrio óptico fiel da câmera",
                category: .standard,
                castName: "Standard",
                makerAppleID: 1,
                isMonochrome: false,
                defaultNormalizedTone: 0.00,
                defaultNormalizedColor: 0.00,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .standard,
                defaultTextureIntensity: 0,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0,
                oklabSkinShiftB: 0.0,
                oklabSkinLumaBias: 0.0,
                oklabEnvShiftA: 0.0,
                oklabEnvShiftB: 0.0,
                oklabChromaScale: 1.0,
                oklabMidtoneContrast: 0.0,
                oklabBlackLift: 0.0,
                oklabHighlightRoll: 0.0,
                oklabShadowTintA: 0.0,
                oklabShadowTintB: 0.0,
                oklabHighlightTintA: 0.0,
                oklabHighlightTintB: 0.0,
                skinProtection: 0.50,
                padPalette: [
                    .init(red: 0.42, green: 0.43, blue: 0.46),
                    .init(red: 0.72, green: 0.70, blue: 0.67),
                    .init(red: 0.14, green: 0.15, blue: 0.17),
                    .init(red: 0.35, green: 0.33, blue: 0.31)
                ]
            )

        // MARK: - 8...16 AMBIENTE
        case .natural:
            return PhotographicStyleProfile(
                id: .natural,
                displayName: "Natural",
                shortName: "Natural",
                uppercaseLabel: "NATURAL",
                subtitle: "Contraste orgânico autêntico com cores contidas",
                category: .mood,
                castName: "NoFilter",
                makerAppleID: 6,
                isMonochrome: false,
                defaultNormalizedTone: -0.70,
                defaultNormalizedColor: -0.15,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .standard,
                defaultTextureIntensity: 0,
                defaultGrainEnabled: false,
                oklabSkinShiftA: -0.0051,
                oklabSkinShiftB: -0.0041,
                oklabSkinLumaBias: 0.0306,
                oklabEnvShiftA: 0.003,
                oklabEnvShiftB: 0.0018,
                oklabChromaScale: 1.0276,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.1261,
                oklabHighlightRoll: 0.0114,
                oklabShadowTintA: -0.0012,
                oklabShadowTintB: -0.0029,
                oklabHighlightTintA: -0.0058,
                oklabHighlightTintB: -0.0064,
                oklabMidLift: -0.0141,
                oklabSkyShiftA: 0.0061,
                oklabSkyShiftB: 0.0086,
                oklabSkyLift: -0.0066,
                skinProtection: 0.65,
                padPalette: [
                    .init(red: 0.36, green: 0.46, blue: 0.40),
                    .init(red: 0.76, green: 0.74, blue: 0.58),
                    .init(red: 0.12, green: 0.18, blue: 0.15),
                    .init(red: 0.36, green: 0.34, blue: 0.27)
                ]
            )

        case .vibrant:
            return PhotographicStyleProfile(
                id: .vibrant,
                displayName: "Vibrante",
                shortName: "Vibrante",
                uppercaseLabel: "VIBRANTE",
                subtitle: "Cores vivas com separação limpa e pele protegida",
                category: .mood,
                castName: "Colorful",
                makerAppleID: 8,
                isMonochrome: false,
                defaultNormalizedTone: -0.30,
                defaultNormalizedColor: 0.33,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .glow,
                defaultTextureIntensity: 30,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0094,
                oklabSkinShiftB: 0.0079,
                oklabSkinLumaBias: 0.0212,
                oklabEnvShiftA: 0.0218,
                oklabEnvShiftB: -0.0211,
                oklabChromaScale: 0.9243,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.1115,
                oklabHighlightRoll: -0.0673,
                oklabShadowTintA: -0.005,
                oklabShadowTintB: 0.0084,
                oklabHighlightTintA: -0.0183,
                oklabHighlightTintB: -0.0104,
                oklabMidLift: -0.0101,
                oklabSkyShiftA: -0.0142,
                oklabSkyShiftB: -0.0015,
                oklabSkyLift: -0.0208,
                skinProtection: 0.78,
                padPalette: [
                    .init(red: 0.20, green: 0.52, blue: 0.68),
                    .init(red: 0.90, green: 0.58, blue: 0.20),
                    .init(red: 0.08, green: 0.20, blue: 0.30),
                    .init(red: 0.46, green: 0.26, blue: 0.12)
                ]
            )

        case .luminous:
            return PhotographicStyleProfile(
                id: .luminous,
                displayName: "Luminoso",
                shortName: "Luminoso",
                uppercaseLabel: "LUMINOSO",
                subtitle: "Atmosfera radiante com matizes sonhadores",
                category: .mood,
                castName: "DreamyHues",
                makerAppleID: 12,
                isMonochrome: false,
                defaultNormalizedTone: 0.35,
                defaultNormalizedColor: 0.30,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .glow,
                defaultTextureIntensity: 40,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0096,
                oklabSkinShiftB: -0.0021,
                oklabSkinLumaBias: -0.0641,
                oklabEnvShiftA: 0.0323,
                oklabEnvShiftB: -0.0418,
                oklabChromaScale: 0.7166,
                oklabMidtoneContrast: -0.2086,
                oklabBlackLift: -0.076,
                oklabHighlightRoll: -0.0221,
                oklabShadowTintA: -0.0201,
                oklabShadowTintB: -0.0186,
                oklabHighlightTintA: -0.008,
                oklabHighlightTintB: -0.0363,
                oklabMidLift: 0.11,
                oklabSkyShiftA: -0.0173,
                oklabSkyShiftB: 0.0569,
                oklabSkyLift: 0.0595,
                skinProtection: 0.62,
                padPalette: [
                    .init(red: 0.54, green: 0.70, blue: 0.78),
                    .init(red: 0.96, green: 0.88, blue: 0.66),
                    .init(red: 0.22, green: 0.32, blue: 0.39),
                    .init(red: 0.56, green: 0.48, blue: 0.34)
                ]
            )

        case .dramatic:
            return PhotographicStyleProfile(
                id: .dramatic,
                displayName: "Dramático",
                shortName: "Dramático",
                uppercaseLabel: "DRAMÁTICO",
                subtitle: "Sombras profundas azul-aço e microcontraste denso",
                category: .mood,
                castName: "UrbanCool",
                makerAppleID: 11,
                isMonochrome: false,
                defaultNormalizedTone: -0.76,
                defaultNormalizedColor: 0.19,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .film,
                defaultTextureIntensity: 50,
                defaultGrainEnabled: true,
                oklabSkinShiftA: 0.0043,
                oklabSkinShiftB: -0.0145,
                oklabSkinLumaBias: 0.0197,
                oklabEnvShiftA: -0.0014,
                oklabEnvShiftB: 0.0082,
                oklabChromaScale: 0.8085,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.0343,
                oklabHighlightRoll: 0.0697,
                oklabShadowTintA: -0.053,
                oklabShadowTintB: -0.0373,
                oklabHighlightTintA: -0.0014,
                oklabHighlightTintB: -0.0404,
                oklabMidLift: -0.0044,
                oklabSkyShiftA: -0.0448,
                oklabSkyShiftB: 0.0306,
                oklabSkyLift: 0.0068,
                skinProtection: 0.82,
                padPalette: [
                    .init(red: 0.18, green: 0.29, blue: 0.38),
                    .init(red: 0.70, green: 0.50, blue: 0.30),
                    .init(red: 0.05, green: 0.08, blue: 0.12),
                    .init(red: 0.25, green: 0.17, blue: 0.11)
                ]
            )

        case .quiet:
            return PhotographicStyleProfile(
                id: .quiet,
                displayName: "Discreto",
                shortName: "Discreto",
                uppercaseLabel: "DISCRETO",
                subtitle: "Pretos suavemente levantados e atmosfera quente contida",
                category: .mood,
                castName: "WarmAuthentic",
                makerAppleID: 7,
                isMonochrome: false,
                defaultNormalizedTone: 0.50,
                defaultNormalizedColor: 0.45,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .film,
                defaultTextureIntensity: 45,
                defaultGrainEnabled: true,
                oklabSkinShiftA: 0.0022,
                oklabSkinShiftB: -0.0018,
                oklabSkinLumaBias: -0.1332,
                oklabEnvShiftA: 0.0138,
                oklabEnvShiftB: 0.0336,
                oklabChromaScale: 0.6775,
                oklabMidtoneContrast: -0.1882,
                oklabBlackLift: 0.2235,
                oklabHighlightRoll: 0.0302,
                oklabShadowTintA: 0.0292,
                oklabShadowTintB: 0.0322,
                oklabHighlightTintA: -0.0063,
                oklabHighlightTintB: 0.0213,
                oklabMidLift: 0.0965,
                oklabSkyShiftA: 0.0128,
                oklabSkyShiftB: 0.0047,
                oklabSkyLift: 0.0582,
                skinProtection: 0.65,
                padPalette: [
                    .init(red: 0.42, green: 0.44, blue: 0.46),
                    .init(red: 0.76, green: 0.71, blue: 0.62),
                    .init(red: 0.15, green: 0.17, blue: 0.19),
                    .init(red: 0.36, green: 0.33, blue: 0.28)
                ]
            )

        case .cozy:
            return PhotographicStyleProfile(
                id: .cozy,
                displayName: "Aconchegante",
                shortName: "Aconchegante",
                uppercaseLabel: "ACONCHEGANTE",
                subtitle: "Tons terrosos analógicos com sombras envolventes",
                category: .mood,
                castName: "Earthy",
                makerAppleID: 9,
                isMonochrome: false,
                defaultNormalizedTone: -0.75,
                defaultNormalizedColor: -0.20,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .film,
                defaultTextureIntensity: 40,
                defaultGrainEnabled: true,
                oklabSkinShiftA: 0.0115,
                oklabSkinShiftB: -0.0055,
                oklabSkinLumaBias: 0.0152,
                oklabEnvShiftA: 0.0664,
                oklabEnvShiftB: 0.0299,
                oklabChromaScale: 1.0197,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: 0.084,
                oklabHighlightRoll: 0.0338,
                oklabShadowTintA: -0.1187,
                oklabShadowTintB: -0.0053,
                oklabHighlightTintA: -0.0225,
                oklabHighlightTintB: -0.0514,
                oklabMidLift: -0.0074,
                oklabSkyShiftA: -0.0135,
                oklabSkyShiftB: 0.0279,
                oklabSkyLift: 0.0022,
                skinProtection: 0.68,
                padPalette: [
                    .init(red: 0.54, green: 0.37, blue: 0.28),
                    .init(red: 0.86, green: 0.66, blue: 0.48),
                    .init(red: 0.19, green: 0.13, blue: 0.10),
                    .init(red: 0.44, green: 0.31, blue: 0.22)
                ]
            )

        case .ethereal:
            return PhotographicStyleProfile(
                id: .ethereal,
                displayName: "Etéreo",
                shortName: "Etéreo",
                uppercaseLabel: "ETÉREO",
                subtitle: "Luz diáfana nublada com pretos aéreos e suavidade",
                category: .mood,
                castName: "CloudCover",
                makerAppleID: 10,
                isMonochrome: false,
                defaultNormalizedTone: 0.68,
                defaultNormalizedColor: -0.15,
                defaultNormalizedPalette: 1.00,
                defaultTextureMode: .film,
                defaultTextureIntensity: 35,
                defaultGrainEnabled: true,
                oklabSkinShiftA: 0.0023,
                oklabSkinShiftB: -0.0061,
                oklabSkinLumaBias: -0.094,
                oklabEnvShiftA: 0.0062,
                oklabEnvShiftB: 0.0051,
                oklabChromaScale: 1.0817,
                oklabMidtoneContrast: -0.25,
                oklabBlackLift: -0.0465,
                oklabHighlightRoll: 0.0093,
                oklabShadowTintA: -0.0052,
                oklabShadowTintB: -0.0298,
                oklabHighlightTintA: -0.0224,
                oklabHighlightTintB: -0.0491,
                oklabMidLift: 0.0957,
                oklabSkyShiftA: 0.0221,
                oklabSkyShiftB: 0.0282,
                oklabSkyLift: 0.0126,
                skinProtection: 0.60,
                padPalette: [
                    .init(red: 0.62, green: 0.67, blue: 0.77),
                    .init(red: 0.91, green: 0.85, blue: 0.83),
                    .init(red: 0.28, green: 0.32, blue: 0.40),
                    .init(red: 0.56, green: 0.50, blue: 0.50)
                ]
            )

        case .mutedBW:
            return PhotographicStyleProfile(
                id: .mutedBW,
                displayName: "P&B Suave",
                shortName: "P&B Suave",
                uppercaseLabel: "P&B SUAVE",
                subtitle: "Monocromático perceptivo de gradação suave",
                category: .mood,
                castName: "Long Gray",
                makerAppleID: 15,
                isMonochrome: true,
                defaultNormalizedTone: 0.40,
                defaultNormalizedColor: 0.00,
                defaultNormalizedPalette: 0.50,
                defaultTextureMode: .glow,
                defaultTextureIntensity: 35,
                defaultGrainEnabled: false,
                oklabSkinShiftA: 0.0,
                oklabSkinShiftB: 0.0,
                oklabSkinLumaBias: -0.0198,
                oklabEnvShiftA: 0.0,
                oklabEnvShiftB: 0.0,
                oklabChromaScale: 0.0,
                oklabMidtoneContrast: 0.0614,
                oklabBlackLift: 0.1975,
                oklabHighlightRoll: 0.0619,
                oklabShadowTintA: 0.0,
                oklabShadowTintB: 0.0,
                oklabHighlightTintA: 0.0,
                oklabHighlightTintB: 0.0,
                oklabMidLift: 0.051,
                skinProtection: 0.70,
                padPalette: [
                    .init(red: 0.66, green: 0.66, blue: 0.65),
                    .init(red: 0.86, green: 0.86, blue: 0.84),
                    .init(red: 0.24, green: 0.24, blue: 0.24),
                    .init(red: 0.42, green: 0.42, blue: 0.41)
                ]
            )

        case .starkBW:
            return PhotographicStyleProfile(
                id: .starkBW,
                displayName: "P&B Intenso",
                shortName: "P&B Intenso",
                uppercaseLabel: "P&B INTENSO",
                subtitle: "Alto contraste de câmara escura preservando legibilidade facial",
                category: .mood,
                castName: "StarkBW",
                makerAppleID: 13,
                isMonochrome: true,
                defaultNormalizedTone: -1.00,
                defaultNormalizedColor: 0.00,
                defaultNormalizedPalette: 0.50,
                defaultTextureMode: .film,
                defaultTextureIntensity: 50,
                defaultGrainEnabled: true,
                oklabSkinShiftA: 0.0,
                oklabSkinShiftB: 0.0,
                oklabSkinLumaBias: 0.1216,
                oklabEnvShiftA: 0.0,
                oklabEnvShiftB: 0.0,
                oklabChromaScale: 0.0,
                oklabMidtoneContrast: 0.25,
                oklabBlackLift: -0.25,
                oklabHighlightRoll: 0.1691,
                oklabShadowTintA: 0.0,
                oklabShadowTintB: 0.0,
                oklabHighlightTintA: 0.0,
                oklabHighlightTintB: 0.0,
                oklabMidLift: 0.1088,
                skinProtection: 0.78,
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

/// Pure Foundation geometry & Gaussian lens math for the 2D Dot Matrix Pad (`-50...+50` UI scale).
public struct StylePad2DCoordinates: Equatable, Sendable {
    public let color: Double       // -50.0 ... +50.0 (X axis; locked to 0 for monochrome)
    public let tone: Double        // -50.0 ... +50.0 (Y axis)
    public let snappedToCenter: Bool

    public init(color: Double, tone: Double, snappedToCenter: Bool) {
        self.color = color
        self.tone = tone
        self.snappedToCenter = snappedToCenter
    }
}

public enum StylePad2DMath {
    public static let maxAxisValue: Double = 50.0

    /// Converts a drag position inside a pad of `(width, height)` into clamped `(color, tone)` in `-50...50`
    /// with optional X-axis locking for monochrome styles and a magnetic center detent around `(0, 0)`.
    public static func coordinates(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        isMonochrome: Bool = false,
        detentRadius: Double = 3.5
    ) -> StylePad2DCoordinates {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        let safeX = x.isFinite ? x : width * 0.5
        let safeY = y.isFinite ? y : height * 0.5
        let rawColor = isMonochrome ? 0.0 : min(max(((safeX / width) * 2.0 - 1.0) * maxAxisValue, -maxAxisValue), maxAxisValue)
        let rawTone = min(max((1.0 - (safeY / height) * 2.0) * maxAxisValue, -maxAxisValue), maxAxisValue)

        let dist = isMonochrome ? abs(rawTone) : hypot(rawColor, rawTone)
        if dist < detentRadius {
            return StylePad2DCoordinates(color: 0.0, tone: 0.0, snappedToCenter: true)
        }
        return StylePad2DCoordinates(color: rawColor, tone: rawTone, snappedToCenter: false)
    }

    /// Maps `(color, tone)` in `-50...50` to normalized `(nx, ny)` in `0...1` (UI top-left origin).
    public static func normalizedPoint(color: Double, tone: Double, isMonochrome: Bool = false) -> (nx: Double, ny: Double) {
        let clampedColor = isMonochrome ? 0.0 : min(max(color.isFinite ? color : 0.0, -maxAxisValue), maxAxisValue)
        let clampedTone = min(max(tone.isFinite ? tone : 0.0, -maxAxisValue), maxAxisValue)
        return ((clampedColor / maxAxisValue + 1.0) * 0.5, (1.0 - clampedTone / maxAxisValue) * 0.5)
    }

    /// Smooth Gaussian proximity falloff in `0...1` driving the 11×11 Dot Matrix liquid lens wave.
    public static func lensInfluence(distance: Double, radius: Double) -> Double {
        guard distance.isFinite, radius.isFinite, radius > 0 else { return 0.0 }
        let d = max(distance, 0.0)
        guard d < radius else { return 0.0 }
        let t = d / radius
        let gaussian = exp(-3.2 * t * t)
        let cosine = 0.5 * (1.0 + cos(.pi * t))
        return min(max(gaussian * 0.65 + cosine * 0.35, 0.0), 1.0)
    }
}
