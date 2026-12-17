import XCTest
@testable import LuminaEditShared

final class XMPPresetParserTests: XCTestCase {
    private let parser = XMPPresetParser()

    func testParseLightroomAttributeBasedXMP() throws {
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
            crs:Exposure2012="+0.85"
            crs:Contrast2012="+25"
            crs:Highlights2012="-40"
            crs:Shadows2012="+30"
            crs:Whites2012="+10"
            crs:Blacks2012="-15"
            crs:Temperature="6900"
            crs:Tint="+15"
            crs:Vibrance="+20"
            crs:Saturation="-10"
            crs:Sharpness="45"
            crs:PostCropVignetteAmount="-35"
            crs:GrainAmount="40"
            crs:GrainSize="50">
           <crs:Name>
            <rdf:Alt>
             <rdf:li xml:lang="x-default">Golden Analog 400</rdf:li>
            </rdf:Alt>
           </crs:Name>
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        """

        let parsed = try parser.parse(string: xmp)
        XCTAssertEqual(parsed.name, "Golden Analog 400")
        XCTAssertEqual(parsed.recipe.exposure, 0.85, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.contrast, 0.25, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.highlights, -0.40, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.shadows, 0.30, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.whites, 0.10, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.blacks, -0.15, accuracy: 0.001)
        // 6900K -> (6900 - 5500) / 3500 = +0.40
        XCTAssertEqual(parsed.recipe.temperature, 0.40, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.tint, 0.10, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.vibrance, 0.20, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.saturation, -0.10, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.sharpness, 0.30, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.vignette, -0.35, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.grainAmount, 0.40, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.grainSize, 0.50, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.textureMode, .fineFilm)
    }

    func testParseElementBasedXMPAndGrayscaleConversion() throws {
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/">
           <crs:Exposure2012>-0.40</crs:Exposure2012>
           <crs:Temperature>-20</crs:Temperature>
           <crs:ConvertToGrayscale>True</crs:ConvertToGrayscale>
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        """

        let parsed = try parser.parse(string: xmp, fallbackName: "Silver Noir")
        XCTAssertEqual(parsed.name, "Silver Noir")
        XCTAssertEqual(parsed.recipe.exposure, -0.40, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.temperature, -0.20, accuracy: 0.001)
        XCTAssertEqual(parsed.recipe.styleID, .starkBW)
        XCTAssertEqual(parsed.recipe.saturation, -1.0, accuracy: 0.001)
    }

    func testRejectsInvalidOrEmptyXMP() {
        XCTAssertThrowsError(try parser.parse(string: "")) { error in
            XCTAssertEqual(error as? XMPPresetParserError, .emptyInput)
        }

        let unrelatedXML = "<root><item>Hello</item></root>"
        XCTAssertThrowsError(try parser.parse(string: unrelatedXML)) { error in
            XCTAssertEqual(error as? XMPPresetParserError, .noSupportedAdjustmentsFound)
        }

        let brokenXML = "<x:xmpmeta><unclosed>"
        XCTAssertThrowsError(try parser.parse(string: brokenXML)) { error in
            guard case .invalidXML = error as? XMPPresetParserError else {
                return XCTFail("Expected invalidXML error, got \(error)")
            }
        }
    }
}
