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
        // Unknown kinds (from a newer or older app build) fall back instead of failing the whole projects file
        let kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .mockAsset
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

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .heic: return "HEIC"
        case .jpeg: return "JPEG"
        }
    }

    public var fileExtension: String {
        switch self {
        case .heic: return "heic"
        case .jpeg: return "jpg"
        }
    }
}

public struct ExportConfiguration: Equatable, Sendable {
    public var format: ExportFormat
    public var quality: Double // Fixed high quality 0.94 by default

    public init(format: ExportFormat = .heic, quality: Double = 0.94) {
        self.format = format
        self.quality = min(max(quality, 0.5), 1.0)
    }
}

/// Pure Foundation validator guaranteeing finite, non-empty output extents and safe GPU downscale factors.
public struct FiniteExtentRect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isValidFinite: Bool {
        x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0.5 && height > 0.5
    }
}

public enum ExportExtentValidator {
    /// Resolves a guaranteed finite, non-empty integral extent, falling back when a Core Image filter
    /// returns an infinite or empty rect (e.g. `CIRandomGenerator`, `CIGaussianBlur`, `.clampedToExtent()`).
    public static func resolveFiniteExtent(
        candidate: FiniteExtentRect,
        fallback: FiniteExtentRect
    ) -> FiniteExtentRect? {
        let chosen: FiniteExtentRect
        if candidate.isValidFinite {
            chosen = candidate
        } else if fallback.isValidFinite {
            chosen = fallback
        } else {
            return nil
        }
        return FiniteExtentRect(
            x: chosen.x.rounded(.down),
            y: chosen.y.rounded(.down),
            width: max(1.0, chosen.width.rounded(.up)),
            height: max(1.0, chosen.height.rounded(.up))
        )
    }

    /// Computes a proportional downscale factor in `(0, 1]` when an image exceeds either
    /// the megapixel cap (default 48MP) or the device GPU maximum texture dimension.
    public static func safeScaleFactor(
        width: Double,
        height: Double,
        maxEdge: Double,
        maxPixels: Double = 48_000_000.0
    ) -> Double {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return 1.0 }
        var scale = 1.0
        if maxEdge.isFinite, maxEdge > 0 {
            let edgeScale = min(maxEdge / width, maxEdge / height)
            scale = min(scale, edgeScale)
        }
        if maxPixels.isFinite, maxPixels > 0 {
            let pixels = width * height
            if pixels > maxPixels {
                let areaScale = sqrt(maxPixels / pixels)
                scale = min(scale, areaScale)
            }
        }
        return min(max(scale, 0.01), 1.0)
    }
}
