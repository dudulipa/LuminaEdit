import Foundation

public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let full = NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isFull: Bool {
        abs(x) < 0.0005 && abs(y) < 0.0005 && abs(width - 1.0) < 0.0005 && abs(height - 1.0) < 0.0005
    }

    public func clamped(minSize: Double = 0.08) -> NormalizedRect {
        let safeW = width.isFinite ? width : 1.0
        let safeH = height.isFinite ? height : 1.0
        let safeX = x.isFinite ? x : 0.0
        let safeY = y.isFinite ? y : 0.0
        let clampedW = min(max(safeW, minSize), 1.0)
        let clampedH = min(max(safeH, minSize), 1.0)
        let clampedX = min(max(safeX, 0.0), 1.0 - clampedW)
        let clampedY = min(max(safeY, 0.0), 1.0 - clampedH)
        return NormalizedRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }

    private enum CodingKeys: String, CodingKey {
        case x, y, width, height
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.x = try container.decodeIfPresent(Double.self, forKey: .x) ?? 0.0
        self.y = try container.decodeIfPresent(Double.self, forKey: .y) ?? 0.0
        self.width = try container.decodeIfPresent(Double.self, forKey: .width) ?? 1.0
        self.height = try container.decodeIfPresent(Double.self, forKey: .height) ?? 1.0
    }
}

public enum AspectRatioPreset: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case free
    case original
    case square
    case fourByFive
    case threeByTwo
    case sixteenByNine
    case nineBySixteen

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .free: return "Livre"
        case .original: return "Original"
        case .square: return "1:1"
        case .fourByFive: return "4:5"
        case .threeByTwo: return "3:2"
        case .sixteenByNine: return "16:9"
        case .nineBySixteen: return "9:16"
        }
    }

    /// Width / Height ratio when locked, or nil for free/original.
    public var ratioValue: Double? {
        switch self {
        case .free, .original: return nil
        case .square: return 1.0
        case .fourByFive: return 4.0 / 5.0
        case .threeByTwo: return 3.0 / 2.0
        case .sixteenByNine: return 16.0 / 9.0
        case .nineBySixteen: return 9.0 / 16.0
        }
    }
}

/// Complete non-destructive editing recipe. Versioned and backward-compatible across sideload updates.
/// Unknown legacy keys (such as removed preset/LUT identifiers) are silently ignored during decoding.
public struct EditRecipe: Codable, Equatable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int

    // MARK: - Light
    public var exposure: Double        // -3.0 ... +3.0 EV
    public var contrast: Double        // -1.0 ... +1.0
    public var highlights: Double      // -1.0 ... +1.0
    public var shadows: Double         // -1.0 ... +1.0
    public var whites: Double          // -1.0 ... +1.0
    public var blacks: Double          // -1.0 ... +1.0

    // MARK: - Color
    public var temperature: Double     // -1.0 ... +1.0
    public var tint: Double            // -1.0 ... +1.0
    public var vibrance: Double        // -1.0 ... +1.0
    public var saturation: Double      // -1.0 ... +1.0

    // MARK: - Detail & Texture
    public var sharpness: Double       // 0.0 ... +1.0
    public var vignette: Double        // -1.0 ... +1.0
    public var textureMode: TextureMode
    public var grainAmount: Double     // 0.0 ... +1.0
    public var grainSize: Double       // 0.0 ... +1.0

    // MARK: - Photographic Styles
    public var styleID: PhotographicStyleID
    public var styleTone: Double       // -1.0 ... +1.0 (Pad Y)
    public var styleColor: Double      // -1.0 ... +1.0 (Pad X)
    public var stylePalette: Double    // 0.0 ... +1.0 (Intensity)

    // MARK: - Geometry
    public var straightenAngle: Double // -45.0 ... +45.0 degrees
    public var quarterTurns: Int       // 0 ... 3
    public var flipHorizontal: Bool
    public var flipVertical: Bool
    public var aspectRatio: AspectRatioPreset
    public var cropRect: NormalizedRect

    public init(
        schemaVersion: Int = EditRecipe.currentSchemaVersion,
        exposure: Double = 0.0,
        contrast: Double = 0.0,
        highlights: Double = 0.0,
        shadows: Double = 0.0,
        whites: Double = 0.0,
        blacks: Double = 0.0,
        temperature: Double = 0.0,
        tint: Double = 0.0,
        vibrance: Double = 0.0,
        saturation: Double = 0.0,
        sharpness: Double = 0.0,
        vignette: Double = 0.0,
        textureMode: TextureMode = .none,
        grainAmount: Double = 0.0,
        grainSize: Double = 0.35,
        styleID: PhotographicStyleID = .standard,
        styleTone: Double = 0.0,
        styleColor: Double = 0.0,
        stylePalette: Double = 0.65,
        straightenAngle: Double = 0.0,
        quarterTurns: Int = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false,
        aspectRatio: AspectRatioPreset = .original,
        cropRect: NormalizedRect = .full
    ) {
        self.schemaVersion = schemaVersion
        self.exposure = exposure
        self.contrast = contrast
        self.highlights = highlights
        self.shadows = shadows
        self.whites = whites
        self.blacks = blacks
        self.temperature = temperature
        self.tint = tint
        self.vibrance = vibrance
        self.saturation = saturation
        self.sharpness = sharpness
        self.vignette = vignette
        self.textureMode = textureMode
        self.grainAmount = grainAmount
        self.grainSize = grainSize
        self.styleID = styleID
        self.styleTone = styleTone
        self.styleColor = styleColor
        self.stylePalette = stylePalette
        self.straightenAngle = straightenAngle
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
        self.aspectRatio = aspectRatio
        self.cropRect = cropRect
    }

    public static let neutral = EditRecipe()

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case exposure, contrast, highlights, shadows, whites, blacks
        case temperature, tint, vibrance, saturation
        case sharpness, vignette, textureMode, grainAmount, grainSize
        case styleID, styleTone, styleColor, stylePalette
        case straightenAngle, quarterTurns, flipHorizontal, flipVertical, aspectRatio, cropRect
    }

    /// Backward-compatible decoder: missing keys fall back to neutral defaults and
    /// removed legacy keys (such as `appliedPresetID`, `presetIntensity`, `lutTitle`, `lutFileName`, `lutId`, `presetId`)
    /// are ignored safely without throwing.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1

        self.exposure = try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0.0
        self.contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 0.0
        self.highlights = try c.decodeIfPresent(Double.self, forKey: .highlights) ?? 0.0
        self.shadows = try c.decodeIfPresent(Double.self, forKey: .shadows) ?? 0.0
        self.whites = try c.decodeIfPresent(Double.self, forKey: .whites) ?? 0.0
        self.blacks = try c.decodeIfPresent(Double.self, forKey: .blacks) ?? 0.0

        self.temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.0
        self.tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0.0
        self.vibrance = try c.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0.0
        self.saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 0.0

        self.sharpness = try c.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0.0
        self.vignette = try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0.0
        self.textureMode = try c.decodeIfPresent(TextureMode.self, forKey: .textureMode) ?? .none
        self.grainAmount = try c.decodeIfPresent(Double.self, forKey: .grainAmount) ?? 0.0
        self.grainSize = try c.decodeIfPresent(Double.self, forKey: .grainSize) ?? 0.35

        self.styleID = try c.decodeIfPresent(PhotographicStyleID.self, forKey: .styleID) ?? .standard
        self.styleTone = try c.decodeIfPresent(Double.self, forKey: .styleTone) ?? 0.0
        self.styleColor = try c.decodeIfPresent(Double.self, forKey: .styleColor) ?? 0.0
        self.stylePalette = try c.decodeIfPresent(Double.self, forKey: .stylePalette) ?? 0.65

        self.straightenAngle = try c.decodeIfPresent(Double.self, forKey: .straightenAngle) ?? 0.0
        let rawTurns = try c.decodeIfPresent(Int.self, forKey: .quarterTurns) ?? 0
        self.quarterTurns = ((rawTurns % 4) + 4) % 4
        self.flipHorizontal = try c.decodeIfPresent(Bool.self, forKey: .flipHorizontal) ?? false
        self.flipVertical = try c.decodeIfPresent(Bool.self, forKey: .flipVertical) ?? false
        self.aspectRatio = try c.decodeIfPresent(AspectRatioPreset.self, forKey: .aspectRatio) ?? .original
        self.cropRect = try c.decodeIfPresent(NormalizedRect.self, forKey: .cropRect) ?? .full
    }

    public var hasPhotographicEdits: Bool {
        let eps = 0.001
        return abs(exposure) > eps
            || abs(contrast) > eps
            || abs(highlights) > eps
            || abs(shadows) > eps
            || abs(whites) > eps
            || abs(blacks) > eps
            || abs(temperature) > eps
            || abs(tint) > eps
            || abs(vibrance) > eps
            || abs(saturation) > eps
            || sharpness > eps
            || abs(vignette) > eps
            || grainAmount > eps
            || textureMode != .none
            || styleID != .standard
            || abs(styleTone) > eps
            || abs(styleColor) > eps
    }

    public var hasGeometryEdits: Bool {
        abs(straightenAngle) > 0.05
            || quarterTurns != 0
            || flipHorizontal
            || flipVertical
            || !cropRect.isFull
    }

    public var isIdentity: Bool {
        !hasPhotographicEdits && !hasGeometryEdits
    }

    /// Compact studio telemetry badges for cards and archive subtitles.
    public var summaryTags: [String] {
        var tags: [String] = []
        if styleID != .standard {
            tags.append(styleID.profile.shortName)
        }
        if abs(exposure) >= 0.05 {
            let sign = exposure >= 0 ? "+" : ""
            tags.append(String(format: "%@%.1f EV", sign, exposure))
        }
        if grainAmount >= 0.05 || textureMode != .none {
            tags.append("Grão")
        }
        if hasGeometryEdits {
            tags.append(aspectRatio == .original ? "Corte" : aspectRatio.displayName)
        }
        return tags
    }

    public func clamped() -> EditRecipe {
        func safeClamp(_ v: Double, min lo: Double, max hi: Double, fallback: Double = 0.0) -> Double {
            guard v.isFinite else { return fallback }
            return Swift.min(Swift.max(v, lo), hi)
        }

        var r = self
        r.exposure = safeClamp(r.exposure, min: -3.0, max: 3.0)
        r.contrast = safeClamp(r.contrast, min: -1.0, max: 1.0)
        r.highlights = safeClamp(r.highlights, min: -1.0, max: 1.0)
        r.shadows = safeClamp(r.shadows, min: -1.0, max: 1.0)
        r.whites = safeClamp(r.whites, min: -1.0, max: 1.0)
        r.blacks = safeClamp(r.blacks, min: -1.0, max: 1.0)
        r.temperature = safeClamp(r.temperature, min: -1.0, max: 1.0)
        r.tint = safeClamp(r.tint, min: -1.0, max: 1.0)
        r.vibrance = safeClamp(r.vibrance, min: -1.0, max: 1.0)
        r.saturation = safeClamp(r.saturation, min: -1.0, max: 1.0)
        r.sharpness = safeClamp(r.sharpness, min: 0.0, max: 1.0)
        r.vignette = safeClamp(r.vignette, min: -1.0, max: 1.0)
        r.grainAmount = safeClamp(r.grainAmount, min: 0.0, max: 1.0)
        r.grainSize = safeClamp(r.grainSize, min: 0.0, max: 1.0, fallback: 0.35)
        r.styleTone = safeClamp(r.styleTone, min: -1.0, max: 1.0)
        r.styleColor = safeClamp(r.styleColor, min: -1.0, max: 1.0)
        r.stylePalette = safeClamp(r.stylePalette, min: 0.0, max: 1.0, fallback: 0.65)
        r.straightenAngle = safeClamp(r.straightenAngle, min: -45.0, max: 45.0)
        r.quarterTurns = ((r.quarterTurns % 4) + 4) % 4
        r.cropRect = r.cropRect.clamped()
        return r
    }
}

/// Immutable-snapshot Undo/Redo stack for non-destructive editor history.
public struct RecipeHistory: Equatable, Sendable {
    public private(set) var undoStack: [EditRecipe]
    public private(set) var current: EditRecipe
    public private(set) var redoStack: [EditRecipe]
    public let maxDepth: Int

    public init(initial: EditRecipe = .neutral, maxDepth: Int = 60) {
        self.undoStack = []
        self.current = initial
        self.redoStack = []
        self.maxDepth = max(maxDepth, 1)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func commit(_ next: EditRecipe) {
        let clamped = next.clamped()
        guard clamped != current else { return }
        undoStack.append(current)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        current = clamped
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> EditRecipe {
        guard let previous = undoStack.popLast() else { return current }
        redoStack.append(current)
        current = previous
        return current
    }

    @discardableResult
    public mutating func redo() -> EditRecipe {
        guard let restored = redoStack.popLast() else { return current }
        undoStack.append(current)
        current = restored
        return current
    }
}
