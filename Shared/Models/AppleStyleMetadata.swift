import Foundation

/// Diagnostic Apple Photographic Style metadata detected from `{MakerApple}` (`"64"` / `"84"`)
/// or `PHAsset` `adjustmentData` (`SemanticStyle`), without attempting to overwrite Apple's private `styledeltamap`.
public struct AppleCapturedStyleInfo: Codable, Equatable, Hashable, Sendable {
    public enum MetadataSource: String, Codable, Equatable, Hashable, Sendable {
        case adjustmentData
        case makerApple84
        case makerApple64
    }

    public let source: MetadataSource
    public let generation: Int
    public let styleID: PhotographicStyleID?
    public let castName: String
    public let displayName: String
    public let rawMakerAppleID: Int?
    public let signedToneRaw: Int64?
    public let tone: Double?
    public let color: Double?
    public let intensity: Double?

    public init(
        source: MetadataSource,
        generation: Int,
        styleID: PhotographicStyleID?,
        castName: String,
        displayName: String,
        rawMakerAppleID: Int? = nil,
        signedToneRaw: Int64? = nil,
        tone: Double? = nil,
        color: Double? = nil,
        intensity: Double? = nil
    ) {
        self.source = source
        self.generation = generation
        self.styleID = styleID
        self.castName = castName
        self.displayName = displayName
        self.rawMakerAppleID = rawMakerAppleID
        self.signedToneRaw = signedToneRaw
        self.tone = tone
        self.color = color
        self.intensity = intensity
    }

    /// Discreet PT-BR diagnostic badge shown in Editor info when the source photo was captured with an Apple style.
    public var diagnosticBadgeText: String {
        "Capturada com \(displayName)"
    }
}

/// Pure Foundation parser for Apple `{MakerApple}` decimal string keys (`"64"` / `"84"`) and `SemanticStyle` adjustment payloads.
/// Properly converts unsigned 64-bit two's-complement bit patterns (such as Stark B&W `_1 = 18446744073709551615`) to signed `Int64` (`-1`).
public enum AppleStyleMetadataParser {
    /// Parses a `{MakerApple}` dictionary using Apple's decimal string keys `"84"` (`0x0054`, Gen 2–3) and `"64"` (`0x0040`, Gen 1).
    public static func parseMakerAppleDictionary(_ makerApple: [String: Any]) -> AppleCapturedStyleInfo? {
        if let tag84 = makerApple["84"] as? [String: Any],
           let parsed = parseMakerAppleTag84(tag84) {
            return parsed
        }
        if let tag64 = makerApple["64"] as? [String: Any],
           let parsed = parseMakerAppleTag64(tag64) {
            return parsed
        }
        return nil
    }

    /// Parses `{MakerApple}["84"]` (Gen 2–3 Photographic Styles):
    /// - `_4`: style cast ID (`1...16`)
    /// - `_1`: tone (must be decoded as signed `Int64` to safely handle Stark B&W `-1` vs `UInt64.max`)
    /// - `_2`: color (signed `Int64` / `Double`)
    /// - `_3`: palette intensity (`Double`)
    public static func parseMakerAppleTag84(_ dict: [String: Any]) -> AppleCapturedStyleInfo? {
        guard let rawID = parseSignedInt64(dict["_4"]).map(Int.init) else {
            return nil
        }
        let matchedStyle = PhotographicStyleID.from(makerAppleID: rawID)
        let castName = matchedStyle?.profile.castName ?? "Cast_\(rawID)"
        let displayName = matchedStyle?.profile.displayName ?? "Estilo \(rawID)"

        let signedTone = parseSignedInt64(dict["_1"])
        let toneDouble = parseSignedNormalizedDouble(dict["_1"])
        let colorDouble = parseSignedNormalizedDouble(dict["_2"])
        let intensityDouble = parseNormalizedIntensity(dict["_3"])

        return AppleCapturedStyleInfo(
            source: .makerApple84,
            generation: 3,
            styleID: matchedStyle,
            castName: castName,
            displayName: displayName,
            rawMakerAppleID: rawID,
            signedToneRaw: signedTone,
            tone: toneDouble,
            color: colorDouble,
            intensity: intensityDouble
        )
    }

    /// Parses `{MakerApple}["64"]` (Gen 1 Photographic Styles: Standard, Rich Contrast, Vibrant, Warm, Cool).
    public static func parseMakerAppleTag64(_ dict: [String: Any]) -> AppleCapturedStyleInfo? {
        guard let rawType = parseSignedInt64(dict["_1"]).map(Int.init) ?? parseSignedInt64(dict["1"]).map(Int.init) else {
            return nil
        }

        let (styleID, castName, displayName): (PhotographicStyleID?, String, String)
        switch rawType {
        case 1:
            (styleID, castName, displayName) = (.standard, "Standard", "Padrão")
        case 2:
            (styleID, castName, displayName) = (.dramatic, "RichContrast", "Contraste Rico")
        case 3:
            (styleID, castName, displayName) = (.vibrant, "Vibrant", "Vibrante")
        case 4:
            (styleID, castName, displayName) = (.amber, "Warm", "Quente")
        case 5:
            (styleID, castName, displayName) = (.coolRose, "Cool", "Frio")
        default:
            return nil
        }

        let toneDouble = parseSignedNormalizedDouble(dict["_2"] ?? dict["2"])
        let warmthDouble = parseSignedNormalizedDouble(dict["_3"] ?? dict["3"])

        return AppleCapturedStyleInfo(
            source: .makerApple64,
            generation: 1,
            styleID: styleID,
            castName: castName,
            displayName: displayName,
            rawMakerAppleID: rawType,
            signedToneRaw: parseSignedInt64(dict["_2"] ?? dict["2"]),
            tone: toneDouble,
            color: warmthDouble,
            intensity: 1.0
        )
    }

    /// Parses a decoded PropertyList / JSON object from `PHAsset` `adjustmentData` looking for `"identifier": "SemanticStyle"`.
    public static func parseAdjustmentPayload(_ root: Any) -> AppleCapturedStyleInfo? {
        guard let entry = findSemanticStyleEntry(in: root) else { return nil }
        let payload = (entry["data"] as? [String: Any]) ?? entry

        let castRaw = (payload["cast"] as? String)
            ?? (payload["styleCast"] as? String)
            ?? (entry["cast"] as? String)
            ?? "Standard"

        let matchedStyle = PhotographicStyleID.from(castName: castRaw)
        let displayName = matchedStyle?.profile.displayName ?? castRaw

        let toneVal = parseSignedNormalizedDouble(payload["tone"])
        let colorVal = parseSignedNormalizedDouble(payload["color"])
        let intensityVal = parseNormalizedIntensity(payload["intensity"])

        return AppleCapturedStyleInfo(
            source: .adjustmentData,
            generation: 3,
            styleID: matchedStyle,
            castName: matchedStyle?.profile.castName ?? castRaw,
            displayName: displayName,
            rawMakerAppleID: matchedStyle?.profile.makerAppleID,
            signedToneRaw: parseSignedInt64(payload["tone"]),
            tone: toneVal,
            color: colorVal,
            intensity: intensityVal
        )
    }

    /// Safely converts any integer/unsigned-bit-pattern/numeric representation to signed `Int64`.
    /// Prevents `UInt64.max` (`18446744073709551615`) from overflowing instead of decoding as `-1`.
    public static func parseSignedInt64(_ raw: Any?) -> Int64? {
        guard let raw else { return nil }
        if let v = raw as? Int64 {
            return v
        }
        if let v = raw as? Int {
            return Int64(v)
        }
        if let v = raw as? Int32 {
            return Int64(v)
        }
        if let v = raw as? UInt64 {
            return Int64(bitPattern: v)
        }
        if let v = raw as? UInt {
            return Int64(bitPattern: UInt64(v))
        }
        if raw is Bool {
            return nil
        }
        if let number = raw as? NSNumber {
            if String(cString: number.objCType) == "c" || type(of: number) == type(of: NSNumber(value: true)) {
                return nil
            }
            let objCType = String(cString: number.objCType)
            if objCType == "Q" || objCType == "L" {
                return Int64(bitPattern: number.uint64Value)
            }
            if objCType == "d" || objCType == "f" {
                return signedInt64(from: number.doubleValue)
            }
            return number.int64Value
        }
        if let str = raw as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if let signed = Int64(trimmed) {
                return signed
            }
            if let unsigned = UInt64(trimmed) {
                return Int64(bitPattern: unsigned)
            }
            if let d = Double(trimmed) {
                return signedInt64(from: d)
            }
        }
        return nil
    }

    /// `Int64(_: Double)` traps outside its range; a damaged file must not crash the import.
    private static func signedInt64(from d: Double) -> Int64? {
        guard d.isFinite else { return nil }
        if let exact = Int64(exactly: d.rounded()) { return exact }
        if let unsigned = UInt64(exactly: d.rounded()) { return Int64(bitPattern: unsigned) }
        // UInt64.max (-1 in P&B INTENSO) has no exact Double: it is stored as 2^64
        return d == 18_446_744_073_709_551_616 ? -1 : nil
    }

    private static func parseSignedNormalizedDouble(_ raw: Any?) -> Double? {
        guard let raw else { return nil }
        if let d = raw as? Double, d.isFinite {
            if abs(d) > 1.0 && abs(d) <= 100.0 {
                return max(-1.0, min(1.0, d / 100.0))
            }
            return max(-1.0, min(1.0, d))
        }
        if let f = raw as? Float, f.isFinite {
            let d = Double(f)
            if abs(d) > 1.0 && abs(d) <= 100.0 {
                return max(-1.0, min(1.0, d / 100.0))
            }
            return max(-1.0, min(1.0, d))
        }
        if let signed = parseSignedInt64(raw) {
            let d = Double(signed)
            if abs(d) <= 1.0 {
                return d
            }
            if abs(d) <= 100.0 {
                return max(-1.0, min(1.0, d / 100.0))
            }
            return max(-1.0, min(1.0, d / 1000.0))
        }
        return nil
    }

    private static func parseNormalizedIntensity(_ raw: Any?) -> Double? {
        guard let raw else { return nil }
        if let d = raw as? Double, d.isFinite {
            return d > 1.0 ? min(max(d / 100.0, 0.0), 1.0) : min(max(d, 0.0), 1.0)
        }
        if let f = raw as? Float, f.isFinite {
            let d = Double(f)
            return d > 1.0 ? min(max(d / 100.0, 0.0), 1.0) : min(max(d, 0.0), 1.0)
        }
        if let signed = parseSignedInt64(raw) {
            let d = Double(signed)
            if d <= 1.0 { return max(0.0, d) }
            if d <= 100.0 { return min(max(d / 100.0, 0.0), 1.0) }
            return min(max(d / 1000.0, 0.0), 1.0)
        }
        return nil
    }

    private static func findSemanticStyleEntry(in node: Any) -> [String: Any]? {
        if let dict = node as? [String: Any] {
            if let identifier = dict["identifier"] as? String,
               identifier.caseInsensitiveCompare("SemanticStyle") == .orderedSame {
                return dict
            }
            for value in dict.values {
                if let match = findSemanticStyleEntry(in: value) {
                    return match
                }
            }
        } else if let array = node as? [Any] {
            for item in array {
                if let match = findSemanticStyleEntry(in: item) {
                    return match
                }
            }
        }
        return nil
    }
}
