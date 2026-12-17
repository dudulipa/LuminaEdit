import Foundation

public enum ProjectSource: Codable, Equatable, Hashable, Sendable {
    case photoLibrary(localIdentifier: String)
    case importedFile(fileName: String)
    case mockAsset(id: String)

    private enum CodingKeys: String, CodingKey {
        case kind, value
    }

    private enum Kind: String, Codable {
        case photoLibrary, importedFile, mockAsset
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .photoLibrary(let id):
            try c.encode(Kind.photoLibrary, forKey: .kind)
            try c.encode(id, forKey: .value)
        case .importedFile(let name):
            try c.encode(Kind.importedFile, forKey: .kind)
            try c.encode(name, forKey: .value)
        case .mockAsset(let id):
            try c.encode(Kind.mockAsset, forKey: .kind)
            try c.encode(id, forKey: .value)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .mockAsset
        let value = try c.decodeIfPresent(String.self, forKey: .value) ?? "alpine_dusk"
        switch kind {
        case .photoLibrary: self = .photoLibrary(localIdentifier: value)
        case .importedFile: self = .importedFile(fileName: value)
        case .mockAsset: self = .mockAsset(id: value)
        }
    }
}

/// Non-destructive project document pairing an image source with its versioned `EditRecipe`.
public struct ProjectDocument: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    public var source: ProjectSource
    public var recipe: EditRecipe
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var isFavorite: Bool

    public init(
        schemaVersion: Int = ProjectDocument.currentSchemaVersion,
        id: UUID = UUID(),
        title: String,
        source: ProjectSource,
        recipe: EditRecipe = .neutral,
        pixelWidth: Int = 4032,
        pixelHeight: Int = 3024,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.source = source
        self.recipe = recipe
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isFavorite = isFavorite
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, title, source, recipe, pixelWidth, pixelHeight, createdAt, updatedAt, isFavorite
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Sem título"
        self.source = try c.decodeIfPresent(ProjectSource.self, forKey: .source) ?? .mockAsset(id: "alpine_dusk")
        self.recipe = try c.decodeIfPresent(EditRecipe.self, forKey: .recipe) ?? .neutral
        self.pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 4032
        self.pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 3024
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? self.createdAt
        self.isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }

    public var resolutionLabel: String {
        let swapped = recipe.quarterTurns % 2 == 1
        let baseW = Double(swapped ? pixelHeight : pixelWidth)
        let baseH = Double(swapped ? pixelWidth : pixelHeight)
        let outW = max(1, Int((baseW * recipe.cropRect.width).rounded()))
        let outH = max(1, Int((baseH * recipe.cropRect.height).rounded()))
        return "\(outW) × \(outH)"
    }
}

public enum ExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case heic
    case jpeg
    case png

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .heic: return "HEIC"
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        }
    }

    public var fileExtension: String {
        rawValue
    }

    public var supportsQualitySlider: Bool {
        self != .png
    }

    public var subtitle: String {
        switch self {
        case .heic: return "10-bit Display P3 · Compacto"
        case .jpeg: return "Máxima compatibilidade"
        case .png: return "Sem perdas · Máxima fidelidade"
        }
    }
}

public struct ExportConfiguration: Equatable, Sendable {
    public var format: ExportFormat
    public var quality: Double // 0.5 ... 1.0
    public var includeMetadata: Bool

    public init(format: ExportFormat = .heic, quality: Double = 0.92, includeMetadata: Bool = true) {
        self.format = format
        self.quality = quality
        self.includeMetadata = includeMetadata
    }
}
