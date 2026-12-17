import Foundation

public enum PresetSourceKind: String, Codable, CaseIterable, Sendable, Hashable {
    case builtIn
    case custom
    case cubeLUT
    case xmp

    public var badgeLabel: String {
        switch self {
        case .builtIn: return "Nativo"
        case .custom: return "Meu"
        case .cubeLUT: return "LUT 3D"
        case .xmp: return "XMP"
        }
    }
}

public struct PresetItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var category: String
    public var sourceKind: PresetSourceKind
    public var recipe: EditRecipe
    public var lutFileName: String?
    public var lutDimension: Int?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        schemaVersion: Int = PresetItem.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        category: String = "Estúdio",
        sourceKind: PresetSourceKind = .custom,
        recipe: EditRecipe,
        lutFileName: String? = nil,
        lutDimension: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.category = category
        self.sourceKind = sourceKind
        self.recipe = recipe
        self.lutFileName = lutFileName
        self.lutDimension = lutDimension
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, name, category, sourceKind, recipe, lutFileName, lutDimension, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Preset sem nome"
        self.category = try c.decodeIfPresent(String.self, forKey: .category) ?? "Estúdio"
        self.sourceKind = try c.decodeIfPresent(PresetSourceKind.self, forKey: .sourceKind) ?? .custom
        self.recipe = try c.decodeIfPresent(EditRecipe.self, forKey: .recipe) ?? .neutral
        self.lutFileName = try c.decodeIfPresent(String.self, forKey: .lutFileName)
        self.lutDimension = try c.decodeIfPresent(Int.self, forKey: .lutDimension)
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? self.createdAt
    }

    /// Curated darkroom film & editorial presets bundled directly in the app.
    public static let builtInPresets: [PresetItem] = {
        let epoch = Date(timeIntervalSince1970: 1_760_000_000)
        return [
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!,
                name: "Portra 400",
                category: "Filme",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: 0.15,
                    contrast: -0.06,
                    highlights: -0.22,
                    shadows: 0.18,
                    whites: 0.06,
                    blacks: 0.08,
                    temperature: 0.16,
                    tint: 0.06,
                    vibrance: 0.12,
                    saturation: -0.05,
                    sharpness: 0.12,
                    vignette: -0.10,
                    textureMode: .fineFilm,
                    grainAmount: 0.24,
                    grainSize: 0.34,
                    styleID: .amber,
                    styleTone: 0.06,
                    styleColor: 0.14,
                    stylePalette: 0.55
                ),
                createdAt: epoch,
                updatedAt: epoch
            ),
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!,
                name: "Classic Chrome",
                category: "Editorial",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: 0.0,
                    contrast: 0.18,
                    highlights: -0.26,
                    shadows: -0.12,
                    whites: -0.05,
                    blacks: -0.10,
                    temperature: -0.04,
                    tint: -0.03,
                    vibrance: -0.14,
                    saturation: -0.16,
                    sharpness: 0.22,
                    vignette: -0.16,
                    textureMode: .fineFilm,
                    grainAmount: 0.18,
                    grainSize: 0.28,
                    styleID: .quiet,
                    styleTone: -0.14,
                    styleColor: -0.12,
                    stylePalette: 0.65
                ),
                createdAt: epoch,
                updatedAt: epoch
            ),
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!,
                name: "Nocturne 800T",
                category: "Cinema",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: -0.10,
                    contrast: 0.22,
                    highlights: -0.32,
                    shadows: 0.10,
                    whites: 0.08,
                    blacks: -0.16,
                    temperature: -0.22,
                    tint: -0.08,
                    vibrance: 0.16,
                    saturation: -0.04,
                    sharpness: 0.18,
                    vignette: -0.28,
                    textureMode: .softGlow,
                    grainAmount: 0.32,
                    grainSize: 0.42,
                    styleID: .cinema,
                    styleTone: -0.24,
                    styleColor: 0.10,
                    stylePalette: 0.78
                ),
                createdAt: epoch,
                updatedAt: epoch
            ),
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000004")!,
                name: "Tri-X Prata",
                category: "Monocromo",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: 0.05,
                    contrast: 0.36,
                    highlights: -0.14,
                    shadows: -0.18,
                    whites: 0.18,
                    blacks: -0.24,
                    temperature: 0.0,
                    tint: 0.0,
                    vibrance: 0.0,
                    saturation: -1.0,
                    sharpness: 0.32,
                    vignette: -0.24,
                    textureMode: .silverHalide,
                    grainAmount: 0.44,
                    grainSize: 0.62,
                    styleID: .starkBW,
                    styleTone: -0.26,
                    styleColor: 0.0,
                    stylePalette: 0.85
                ),
                createdAt: epoch,
                updatedAt: epoch
            ),
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000005")!,
                name: "Golden Solis",
                category: "Retrato",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: 0.18,
                    contrast: 0.08,
                    highlights: -0.28,
                    shadows: 0.22,
                    whites: 0.04,
                    blacks: 0.04,
                    temperature: 0.28,
                    tint: 0.10,
                    vibrance: 0.18,
                    saturation: 0.04,
                    sharpness: 0.14,
                    vignette: -0.12,
                    textureMode: .organicPaper,
                    grainAmount: 0.16,
                    grainSize: 0.36,
                    styleID: .gold,
                    styleTone: 0.12,
                    styleColor: 0.22,
                    stylePalette: 0.72
                ),
                createdAt: epoch,
                updatedAt: epoch
            ),
            PresetItem(
                id: UUID(uuidString: "A1000001-0000-4000-8000-000000000006")!,
                name: "Alabaster Matte",
                category: "Editorial",
                sourceKind: .builtIn,
                recipe: EditRecipe(
                    exposure: 0.22,
                    contrast: -0.14,
                    highlights: -0.18,
                    shadows: 0.26,
                    whites: -0.08,
                    blacks: 0.16,
                    temperature: 0.06,
                    tint: 0.05,
                    vibrance: -0.06,
                    saturation: -0.12,
                    sharpness: 0.10,
                    vignette: -0.06,
                    textureMode: .organicPaper,
                    grainAmount: 0.18,
                    grainSize: 0.44,
                    styleID: .ethereal,
                    styleTone: 0.24,
                    styleColor: -0.08,
                    stylePalette: 0.62
                ),
                createdAt: epoch,
                updatedAt: epoch
            )
        ]
    }()
}
