import Foundation

/// Photographic Styles 3 (iPhone 18 Pro) optical texture modes.
public enum PhotoTextureMode: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case standard
    case softSkin
    case glow
    case film

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard: return "Padrão"
        case .softSkin: return "Pele Suave"
        case .glow: return "Brilho"
        case .film: return "Filme"
        }
    }

    public var uppercaseLabel: String {
        switch self {
        case .standard: return "PADRÃO"
        case .softSkin: return "PELE SUAVE"
        case .glow: return "BRILHO"
        case .film: return "FILME"
        }
    }

    /// Two-line compact uppercase label used below the circular texture buttons (matches iOS 27).
    public var buttonLabel: String {
        switch self {
        case .standard: return "PADRÃO"
        case .softSkin: return "PELE\nSUAVE"
        case .glow: return "BRILHO"
        case .film: return "FILME"
        }
    }

    public var iconName: String {
        switch self {
        case .standard: return "circle.slash"
        case .softSkin: return "person.fill"
        case .glow: return "sun.max"
        case .film: return "film"
        }
    }

    public var defaultIntensity: Double {
        switch self {
        case .standard: return 0.0
        case .softSkin: return 30.0
        case .glow: return 35.0
        case .film: return 50.0
        }
    }

    /// Backward-compatible decoder mapping legacy v1/v2 texture identifiers cleanly.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "standard"
        switch raw {
        case "standard", "none":
            self = .standard
        case "softSkin", "organicPaper":
            self = .softSkin
        case "glow", "softGlow":
            self = .glow
        case "film", "fineFilm", "silverHalide":
            self = .film
        default:
            self = .standard
        }
    }
}

/// Pure Foundation formatter for the official Photographic Styles 3 combined title.
public enum PhotoStyleBadgeFormatter {
    /// Rules (matching iPhone 18 Pro / iOS 27):
    /// - `textureMode == .standard && !isGrainEnabled`: `"PADRÃO"`, `"NEUTRO"`, `"NATURAL"`
    /// - `textureMode != .standard`: `"DOURADO + PELE SUAVE"`, `"OURO ROSA + BRILHO"`, `"DRAMÁTICO + FILME"`, `"P&B SUAVE + BRILHO"`
    /// - `textureMode == .standard && isGrainEnabled`: `"DOURADO + GRANULAR"`
    public static func combinedDisplayTitle(
        styleID: PhotographicStyleID,
        textureMode: PhotoTextureMode,
        isGrainEnabled: Bool
    ) -> String {
        let base = styleID.profile.uppercaseLabel
        if textureMode != .standard {
            return "\(base) + \(textureMode.uppercaseLabel)"
        }
        if isGrainEnabled {
            return "\(base) + GRANULAR"
        }
        return base
    }

    /// Alias preserved for source compatibility.
    public static func combinedUppercaseLabel(
        styleID: PhotographicStyleID,
        textureMode: PhotoTextureMode,
        isGrainEnabled: Bool
    ) -> String {
        combinedDisplayTitle(styleID: styleID, textureMode: textureMode, isGrainEnabled: isGrainEnabled)
    }
}
