import Foundation

/// Photographic Styles 3 optical texture overlays (Padrão, Pele Suave, Brilho, Filme).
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
        displayName.uppercased()
    }

    public var iconName: String {
        switch self {
        case .standard: return "circle.dashed"
        case .softSkin: return "face.smiling"
        case .glow: return "sun.max"
        case .film: return "film"
        }
    }

    public var defaultIntensity: Double {
        switch self {
        case .standard: return 0.0
        case .softSkin: return 55.0
        case .glow: return 50.0
        case .film: return 65.0
        }
    }

    /// Backward-compatible decoder mapping legacy v1 `TextureMode` strings cleanly.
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

/// Pure Foundation formatter for the official Photographic Styles 3 combined badge label.
public enum PhotoStyleBadgeFormatter {
    /// Rules:
    /// - No texture and no grain: `"OURO"`
    /// - With texture: `"DRAMÁTICO + FILME"`, `"OURO + PELE SUAVE"`, `"SILENCIOSO + BRILHO"`
    /// - Grain only (standard texture + grain enabled): `"OURO + GRANULAÇÃO"`
    public static func combinedUppercaseLabel(
        styleID: PhotographicStyleID,
        textureMode: PhotoTextureMode,
        isGrainEnabled: Bool
    ) -> String {
        let base = styleID.profile.uppercaseLabel
        if textureMode != .standard {
            return "\(base) + \(textureMode.uppercaseLabel)"
        }
        if isGrainEnabled {
            return "\(base) + GRANULAÇÃO"
        }
        return base
    }
}
