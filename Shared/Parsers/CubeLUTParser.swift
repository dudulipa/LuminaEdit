import Foundation

public struct LUTColorVector: Equatable, Hashable, Sendable {
    public var r: Float
    public var g: Float
    public var b: Float

    public init(r: Float, g: Float, b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let zero = LUTColorVector(r: 0, g: 0, b: 0)
    public static let one = LUTColorVector(r: 1, g: 1, b: 1)
}

public struct CubeLUTData: Equatable, Sendable {
    public let title: String
    public let dimension: Int
    public let domainMin: LUTColorVector
    public let domainMax: LUTColorVector
    /// Contiguous RGBA Float32 buffer (`dimension^3 * 4 * 4` bytes) ready for `CIColorCubeWithColorSpace`.
    public let rgbaFloat32Data: Data

    public var expectedEntryCount: Int {
        dimension * dimension * dimension
    }

    public init(
        title: String,
        dimension: Int,
        domainMin: LUTColorVector,
        domainMax: LUTColorVector,
        rgbaFloat32Data: Data
    ) {
        self.title = title
        self.dimension = dimension
        self.domainMin = domainMin
        self.domainMax = domainMax
        self.rgbaFloat32Data = rgbaFloat32Data
    }
}

public enum CubeLUTParserError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case missingLUT3DSize
    case unsupported1DLUT
    case invalidLUTSize(Int)
    case invalidDomainHeader(String)
    case malformedDataLine(lineNumber: Int, content: String)
    case entryCountMismatch(expected: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "O arquivo .cube está vazio."
        case .missingLUT3DSize:
            return "Cabeçalho LUT_3D_SIZE ausente no arquivo .cube."
        case .unsupported1DLUT:
            return "Apenas LUTs 3D (.cube com LUT_3D_SIZE) são suportadas."
        case .invalidLUTSize(let size):
            return "Tamanho de LUT 3D inválido: \(size). Suportado entre 2 e 65 (ex.: 17, 32, 33, 64)."
        case .invalidDomainHeader(let line):
            return "Cabeçalho DOMAIN inválido: \(line)"
        case .malformedDataLine(let lineNumber, let content):
            return "Linha de cor inválida (\(lineNumber)): \(content)"
        case .entryCountMismatch(let expected, let actual):
            return "Quantidade de entradas RGB inválida: esperado \(expected), encontrado \(actual)."
        }
    }
}

/// Pure Foundation parser for Adobe/Iridas `.cube` 3D LUT files (17, 32, 33, 64 and general 2...65).
public struct CubeLUTParser: Sendable {
    public static let standardDimensions: Set<Int> = [17, 32, 33, 64]

    public init() {}

    public func parse(data: Data, fallbackTitle: String = "LUT 3D") throws -> CubeLUTData {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw CubeLUTParserError.emptyInput
        }
        return try parse(string: text, fallbackTitle: fallbackTitle)
    }

    public func parse(string: String, fallbackTitle: String = "LUT 3D") throws -> CubeLUTData {
        let trimmedInput = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw CubeLUTParserError.emptyInput
        }

        var title = fallbackTitle
        var dimension: Int?
        var saw1DSize = false
        var domainMin = LUTColorVector.zero
        var domainMax = LUTColorVector.one

        var rgbaValues: [Float] = []

        let lines = string.components(separatedBy: .newlines)
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            // Strip inline comments starting with `#`
            let uncommented: String
            if let hashIndex = rawLine.firstIndex(of: "#") {
                uncommented = String(rawLine[..<hashIndex])
            } else {
                uncommented = rawLine
            }

            let line = uncommented.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let upper = line.uppercased()
            if upper.hasPrefix("TITLE") {
                let remainder = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                let cleaned = remainder.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !cleaned.isEmpty {
                    title = cleaned
                }
                continue
            }

            if upper.hasPrefix("LUT_1D_SIZE") {
                saw1DSize = true
                continue
            }

            if upper.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                guard parts.count >= 2, let parsed = Int(parts[1]) else {
                    throw CubeLUTParserError.invalidLUTSize(0)
                }
                guard (2...65).contains(parsed) else {
                    throw CubeLUTParserError.invalidLUTSize(parsed)
                }
                dimension = parsed
                rgbaValues.reserveCapacity(parsed * parsed * parsed * 4)
                continue
            }

            if upper.hasPrefix("DOMAIN_MIN") {
                domainMin = try parseDomainLine(line)
                continue
            }

            if upper.hasPrefix("DOMAIN_MAX") {
                domainMax = try parseDomainLine(line)
                continue
            }

            // Ignore optional metadata directives such as LUT_3D_INPUT_RANGE
            if upper.hasPrefix("LUT_") || upper.hasPrefix("DOMAIN_") {
                continue
            }

            let tokens = line.split(whereSeparator: { $0.isWhitespace })
            guard tokens.count == 3,
                  let rawR = Float(tokens[0]),
                  let rawG = Float(tokens[1]),
                  let rawB = Float(tokens[2]),
                  rawR.isFinite, rawG.isFinite, rawB.isFinite
            else {
                throw CubeLUTParserError.malformedDataLine(lineNumber: lineNumber, content: line)
            }

            let r = normalize(rawR, minVal: domainMin.r, maxVal: domainMax.r)
            let g = normalize(rawG, minVal: domainMin.g, maxVal: domainMax.g)
            let b = normalize(rawB, minVal: domainMin.b, maxVal: domainMax.b)

            rgbaValues.append(r)
            rgbaValues.append(g)
            rgbaValues.append(b)
            rgbaValues.append(1.0)
        }

        guard let size = dimension else {
            if saw1DSize {
                throw CubeLUTParserError.unsupported1DLUT
            }
            throw CubeLUTParserError.missingLUT3DSize
        }

        let expectedEntries = size * size * size
        let actualEntries = rgbaValues.count / 4
        guard actualEntries == expectedEntries else {
            throw CubeLUTParserError.entryCountMismatch(expected: expectedEntries, actual: actualEntries)
        }

        let byteData = rgbaValues.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }

        return CubeLUTData(
            title: title,
            dimension: size,
            domainMin: domainMin,
            domainMax: domainMax,
            rgbaFloat32Data: byteData
        )
    }

    private func parseDomainLine(_ line: String) throws -> LUTColorVector {
        let parts = line.split(whereSeparator: { $0.isWhitespace })
        guard parts.count >= 4,
              let r = Float(parts[1]),
              let g = Float(parts[2]),
              let b = Float(parts[3]),
              r.isFinite, g.isFinite, b.isFinite
        else {
            throw CubeLUTParserError.invalidDomainHeader(line)
        }
        return LUTColorVector(r: r, g: g, b: b)
    }

    private func normalize(_ value: Float, minVal: Float, maxVal: Float) -> Float {
        let span = maxVal - minVal
        guard abs(span) > 1e-6 else { return min(max(value, 0.0), 1.0) }
        let normalized = (value - minVal) / span
        return min(max(normalized, 0.0), 1.0)
    }
}
