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
        let clampedW = min(max(width, minSize), 1.0)
        let clampedH = min(max(height, minSize), 1.0)
        let clampedX = min(max(x, 0.0), 1.0 - clampedW)
        let clampedY = min(max(y, 0.0), 1.0 - clampedH)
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

    // MARK: - Photographic Styles 3
    public var styleID: PhotographicStyleID
    public var styleTone: Double       // -1.0 ... +1.0 (Pad Y)
    public var styleColor: Double      // -1.0 ... +1.0 (Pad X)
    public var stylePalette: Double    // 0.0 ... +1.0 (Intensity)

    // MARK: - Preset / LUT Reference
    public var appliedPresetID: UUID?
    public var presetIntensity: Double // 0.0 ... +1.0
    public var lutTitle: String?
    public var lutFileName: String?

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
        appliedPresetID: UUID? = nil,
        presetIntensity: Double = 1.0,
        lutTitle: String? = nil,
        lutFileName: String? = nil,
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
        self.appliedPresetID = appliedPresetID
        self.presetIntensity = presetIntensity
        self.lutTitle = lutTitle
        self.lutFileName = lutFileName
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
        case appliedPresetID, presetIntensity, lutTitle, lutFileName
        case straightenAngle, quarterTurns, flipHorizontal, flipVertical, aspectRatio, cropRect
    }

    /// Backward-compatible decoder: missing keys from older versions gracefully fall back to defaults.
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

        self.appliedPresetID = try c.decodeIfPresent(UUID.self, forKey: .appliedPresetID)
        self.presetIntensity = try c.decodeIfPresent(Double.self, forKey: .presetIntensity) ?? 1.0
        self.lutTitle = try c.decodeIfPresent(String.self, forKey: .lutTitle)
        self.lutFileName = try c.decodeIfPresent(String.self, forKey: .lutFileName)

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
            || lutFileName != nil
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

    /// Compact studio telemetry badges for cards and headers.
    public var summaryTags: [String] {
        var tags: [String] = []
        if styleID != .standard {
            tags.append(styleID.profile.shortName)
        }
        if let lutTitle, !lutTitle.isEmpty {
            tags.append("LUT")
        }
        if abs(exposure) >= 0.05 {
            let sign = exposure >= 0 ? "+" : ""
            tags.append(String(format: "%@%.1f EV", sign, exposure))
        }
        if grainAmount >= 0.05 || textureMode != .none {
            tags.append("Grain")
        }
        if hasGeometryEdits {
            tags.append(aspectRatio == .original ? "Crop" : aspectRatio.displayName)
        }
        return tags
    }

    /// Blends current recipe toward a target recipe by `intensity` (0...1), preserving geometry.
    public func blended(with target: EditRecipe, intensity: Double) -> EditRecipe {
        let t = min(max(intensity, 0.0), 1.0)
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }

        var result = self
        result.exposure = lerp(exposure, target.exposure)
        result.contrast = lerp(contrast, target.contrast)
        result.highlights = lerp(highlights, target.highlights)
        result.shadows = lerp(shadows, target.shadows)
        result.whites = lerp(whites, target.whites)
        result.blacks = lerp(blacks, target.blacks)
        result.temperature = lerp(temperature, target.temperature)
        result.tint = lerp(tint, target.tint)
        result.vibrance = lerp(vibrance, target.vibrance)
        result.saturation = lerp(saturation, target.saturation)
        result.sharpness = lerp(sharpness, target.sharpness)
        result.vignette = lerp(vignette, target.vignette)
        result.grainAmount = lerp(grainAmount, target.grainAmount)
        result.grainSize = t > 0.01 ? target.grainSize : grainSize
        result.textureMode = t > 0.01 ? target.textureMode : textureMode
        result.styleID = t > 0.01 ? target.styleID : styleID
        result.styleTone = lerp(styleTone, target.styleTone)
        result.styleColor = lerp(styleColor, target.styleColor)
        result.stylePalette = lerp(stylePalette, target.stylePalette)
        result.appliedPresetID = target.appliedPresetID
        result.presetIntensity = t
        result.lutTitle = target.lutTitle
        result.lutFileName = target.lutFileName
        return result.clamped()
    }

    public func clamped() -> EditRecipe {
        var r = self
        r.exposure = min(max(r.exposure, -3.0), 3.0)
        r.contrast = min(max(r.contrast, -1.0), 1.0)
        r.highlights = min(max(r.highlights, -1.0), 1.0)
        r.shadows = min(max(r.shadows, -1.0), 1.0)
        r.whites = min(max(r.whites, -1.0), 1.0)
        r.blacks = min(max(r.blacks, -1.0), 1.0)
        r.temperature = min(max(r.temperature, -1.0), 1.0)
        r.tint = min(max(r.tint, -1.0), 1.0)
        r.vibrance = min(max(r.vibrance, -1.0), 1.0)
        r.saturation = min(max(r.saturation, -1.0), 1.0)
        r.sharpness = min(max(r.sharpness, 0.0), 1.0)
        r.vignette = min(max(r.vignette, -1.0), 1.0)
        r.grainAmount = min(max(r.grainAmount, 0.0), 1.0)
        r.grainSize = min(max(r.grainSize, 0.0), 1.0)
        r.styleTone = min(max(r.styleTone, -1.0), 1.0)
        r.styleColor = min(max(r.styleColor, -1.0), 1.0)
        r.stylePalette = min(max(r.stylePalette, 0.0), 1.0)
        r.presetIntensity = min(max(r.presetIntensity, 0.0), 1.0)
        r.straightenAngle = min(max(r.straightenAngle, -45.0), 45.0)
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
