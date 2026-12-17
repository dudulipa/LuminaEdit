import Foundation

public struct XMPParsedPreset: Equatable, Sendable {
    public let name: String
    public let recipe: EditRecipe
    public let matchedKeys: [String]

    public init(name: String, recipe: EditRecipe, matchedKeys: [String]) {
        self.name = name
        self.recipe = recipe
        self.matchedKeys = matchedKeys
    }
}

public enum XMPPresetParserError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case invalidXML(String)
    case noSupportedAdjustmentsFound

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "O arquivo .xmp está vazio."
        case .invalidXML(let detail):
            return "Arquivo .xmp inválido: \(detail)"
        case .noSupportedAdjustmentsFound:
            return "Nenhum ajuste compatível (crs:*) foi encontrado neste arquivo .xmp."
        }
    }
}

/// Pure Foundation XMLParser-based parser for Adobe Lightroom / Camera Raw `.xmp` presets.
public struct XMPPresetParser: Sendable {
    public init() {}

    public func parse(string: String, fallbackName: String = "Preset XMP") throws -> XMPParsedPreset {
        guard let data = string.data(using: .utf8), !data.isEmpty else {
            throw XMPPresetParserError.emptyInput
        }
        return try parse(data: data, fallbackName: fallbackName)
    }

    public func parse(data: Data, fallbackName: String = "Preset XMP") throws -> XMPParsedPreset {
        guard !data.isEmpty else {
            throw XMPPresetParserError.emptyInput
        }

        let collector = XMPXMLCollector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.shouldProcessNamespaces = false

        let succeeded = parser.parse()
        if !succeeded {
            let reason = parser.parserError?.localizedDescription ?? "Erro de sintaxe XML"
            throw XMPPresetParserError.invalidXML(reason)
        }

        let values = collector.crsValues
        guard !values.isEmpty else {
            throw XMPPresetParserError.noSupportedAdjustmentsFound
        }

        var recipe = EditRecipe.neutral
        var matchedKeys: [String] = []

        func readDouble(_ key: String) -> Double? {
            guard let raw = values[key] else { return nil }
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = Double(cleaned), parsed.isFinite else { return nil }
            matchedKeys.append(key)
            return parsed
        }

        if let v = readDouble("Exposure2012") {
            recipe.exposure = min(max(v, -3.0), 3.0)
        }
        if let v = readDouble("Contrast2012") {
            recipe.contrast = normalize(v, range: 100.0)
        }
        if let v = readDouble("Highlights2012") {
            recipe.highlights = normalize(v, range: 100.0)
        }
        if let v = readDouble("Shadows2012") {
            recipe.shadows = normalize(v, range: 100.0)
        }
        if let v = readDouble("Whites2012") {
            recipe.whites = normalize(v, range: 100.0)
        }
        if let v = readDouble("Blacks2012") {
            recipe.blacks = normalize(v, range: 100.0)
        }
        if let v = readDouble("Temperature") {
            // Lightroom uses either relative (-100...+100) or absolute Kelvin (2000...12000)
            if abs(v) <= 150.0 {
                recipe.temperature = normalize(v, range: 100.0)
            } else {
                // Map 5500K neutral, +/- 3500K to -1...+1
                recipe.temperature = normalize(v - 5500.0, range: 3500.0)
            }
        }
        if let v = readDouble("Tint") {
            recipe.tint = normalize(v, range: 150.0)
        }
        if let v = readDouble("Vibrance") {
            recipe.vibrance = normalize(v, range: 100.0)
        }
        if let v = readDouble("Saturation") {
            recipe.saturation = normalize(v, range: 100.0)
        }
        if let v = readDouble("Sharpness") {
            recipe.sharpness = min(max(v / 150.0, 0.0), 1.0)
        }
        if let v = readDouble("PostCropVignetteAmount") {
            recipe.vignette = normalize(v, range: 100.0)
        }
        if let v = readDouble("GrainAmount") {
            recipe.grainAmount = min(max(v / 100.0, 0.0), 1.0)
            if recipe.grainAmount > 0.01 && recipe.textureMode == .none {
                recipe.textureMode = .fineFilm
            }
        }
        if let v = readDouble("GrainSize") {
            recipe.grainSize = min(max(v / 100.0, 0.0), 1.0)
        }

        if let convertGray = values["ConvertToGrayscale"]?.lowercased(), convertGray == "true" {
            recipe.styleID = .starkBW
            recipe.saturation = -1.0
            matchedKeys.append("ConvertToGrayscale")
        }

        guard !matchedKeys.isEmpty else {
            throw XMPPresetParserError.noSupportedAdjustmentsFound
        }

        let resolvedName = collector.detectedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (resolvedName?.isEmpty == false) ? resolvedName! : fallbackName

        return XMPParsedPreset(
            name: finalName,
            recipe: recipe.clamped(),
            matchedKeys: matchedKeys.sorted()
        )
    }

    private func normalize(_ value: Double, range: Double) -> Double {
        min(max(value / range, -1.0), 1.0)
    }
}

private final class XMPXMLCollector: NSObject, XMLParserDelegate {
    var crsValues: [String: String] = [:]
    var detectedName: String?

    private var currentElementName: String?
    private var currentBuffer: String = ""
    private var insideNameContainer = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElementName = elementName
        currentBuffer = ""

        if elementName == "crs:Name" || elementName == "dc:title" {
            insideNameContainer = true
        }

        for (attrKey, attrValue) in attributeDict {
            if attrKey.hasPrefix("crs:") {
                let localKey = String(attrKey.dropFirst(4))
                if localKey == "Name", !attrValue.isEmpty {
                    detectedName = attrValue
                } else {
                    crsValues[localKey] = attrValue
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentBuffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if insideNameContainer && elementName == "rdf:li" && !trimmed.isEmpty {
            detectedName = trimmed
        } else if elementName == "crs:Name" || elementName == "dc:title" {
            if !trimmed.isEmpty && detectedName == nil {
                detectedName = trimmed
            }
            insideNameContainer = false
        } else if elementName.hasPrefix("crs:") && !trimmed.isEmpty {
            let localKey = String(elementName.dropFirst(4))
            crsValues[localKey] = trimmed
        }

        currentElementName = nil
        currentBuffer = ""
    }
}
