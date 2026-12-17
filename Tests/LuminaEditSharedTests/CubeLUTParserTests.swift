import XCTest
@testable import LuminaEditShared

final class CubeLUTParserTests: XCTestCase {
    private let parser = CubeLUTParser()

    func testParseValidIdentityCube2x2x2WithCommentsAndTitle() throws {
        let cubeText = """
        # Generated test 3D LUT
        TITLE "Kodak Warm Test"
        DOMAIN_MIN 0.0 0.0 0.0
        DOMAIN_MAX 1.0 1.0 1.0
        LUT_3D_SIZE 2

        # Entries (R fastest, then G, then B)
        0.0 0.0 0.0
        1.0 0.0 0.0 # inline comment
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """

        let lut = try parser.parse(string: cubeText)
        XCTAssertEqual(lut.title, "Kodak Warm Test")
        XCTAssertEqual(lut.dimension, 2)
        XCTAssertEqual(lut.expectedEntryCount, 8)
        XCTAssertEqual(lut.rgbaFloat32Data.count, 8 * 4 * MemoryLayout<Float>.size)

        let floats: [Float] = lut.rgbaFloat32Data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self))
        }
        // Entry 1: (1, 0, 0, 1)
        XCTAssertEqual(floats[4], 1.0, accuracy: 0.0001)
        XCTAssertEqual(floats[5], 0.0, accuracy: 0.0001)
        XCTAssertEqual(floats[6], 0.0, accuracy: 0.0001)
        XCTAssertEqual(floats[7], 1.0, accuracy: 0.0001)
    }

    func testParseStandard17CubeAndDomainNormalization() throws {
        let size = 17
        var lines: [String] = [
            "TITLE \"Studio 17\"",
            "DOMAIN_MIN 0.0 0.0 0.0",
            "DOMAIN_MAX 2.0 2.0 2.0",
            "LUT_3D_SIZE \(size)"
        ]
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size {
                    let rf = Float(r) / Float(size - 1) * 2.0
                    let gf = Float(g) / Float(size - 1) * 2.0
                    let bf = Float(b) / Float(size - 1) * 2.0
                    lines.append(String(format: "%.6f %.6f %.6f", rf, gf, bf))
                }
            }
        }

        let lut = try parser.parse(string: lines.joined(separator: "\n"))
        XCTAssertEqual(lut.dimension, 17)
        XCTAssertEqual(lut.rgbaFloat32Data.count, 17 * 17 * 17 * 4 * MemoryLayout<Float>.size)

        // Last entry (2.0, 2.0, 2.0) normalized against DOMAIN_MAX 2.0 must equal 1.0
        let floats: [Float] = lut.rgbaFloat32Data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self))
        }
        let lastStart = (17 * 17 * 17 - 1) * 4
        XCTAssertEqual(floats[lastStart], 1.0, accuracy: 0.001)
        XCTAssertEqual(floats[lastStart + 1], 1.0, accuracy: 0.001)
        XCTAssertEqual(floats[lastStart + 2], 1.0, accuracy: 0.001)
        XCTAssertEqual(floats[lastStart + 3], 1.0, accuracy: 0.001)
    }

    func testRejectsMissingSizeEntryMismatchAnd1DLUT() {
        XCTAssertThrowsError(try parser.parse(string: "")) { error in
            XCTAssertEqual(error as? CubeLUTParserError, .emptyInput)
        }

        let lut1D = """
        LUT_1D_SIZE 4
        0.0 0.0 0.0
        0.33 0.33 0.33
        0.66 0.66 0.66
        1.0 1.0 1.0
        """
        XCTAssertThrowsError(try parser.parse(string: lut1D)) { error in
            XCTAssertEqual(error as? CubeLUTParserError, .unsupported1DLUT)
        }

        let truncated = """
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        """
        XCTAssertThrowsError(try parser.parse(string: truncated)) { error in
            XCTAssertEqual(error as? CubeLUTParserError, .entryCountMismatch(expected: 8, actual: 2))
        }
    }
}
