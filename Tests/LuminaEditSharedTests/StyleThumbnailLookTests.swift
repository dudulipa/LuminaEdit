import XCTest
@testable import LuminaEditShared

final class StyleThumbnailLookTests: XCTestCase {
    private let size = 32

    /// Uniform mid-grey, opaque.
    private var grey: [UInt8] {
        [UInt8](repeating: 0, count: size * size * 4).enumerated().map { $0.offset % 4 == 3 ? 255 : 128 }
    }

    private func pixel(_ px: [UInt8], _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        let i = (y * size + x) * 4
        return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]), Int(px[i + 3]))
    }

    func testThumbnailIsPaleMonochromeDarkerTowardBottomWithCornerTint() {
        for style in PhotographicStyleID.allCases {
            let out = style.thumbnailLook.render(rgba: grey, width: size, height: size)
            XCTAssertEqual(out.count, grey.count)
            let top = pixel(out, 2, 2), bottom = pixel(out, 2, size - 3)
            XCTAssertEqual(top.a, 255, "\(style) alpha")
            XCTAssertGreaterThan(top.g, bottom.g + 20, "\(style) should darken toward the bottom")
        }

        // B&W styles stay neutral; Dourado washes the top-right corner gold; Dramático cyan
        for style in [PhotographicStyleID.mutedBW, .starkBW] {
            let p = pixel(style.thumbnailLook.render(rgba: grey, width: size, height: size), size - 1, 0)
            XCTAssertLessThanOrEqual(abs(p.r - p.b), 1, "\(style) leaks colour")
        }
        let gold = pixel(PhotographicStyleID.gold.thumbnailLook.render(rgba: grey, width: size, height: size), size - 1, 0)
        XCTAssertGreaterThan(gold.r, gold.b + 40)
        let dramatic = pixel(PhotographicStyleID.dramatic.thumbnailLook.render(rgba: grey, width: size, height: size), size - 1, 0)
        XCTAssertGreaterThan(dramatic.b, dramatic.r + 40)
        // The tint fades away from the corner: bottom-left of Dourado is nearly grey
        let goldFar = pixel(PhotographicStyleID.gold.thumbnailLook.render(rgba: grey, width: size, height: size), 0, size - 1)
        XCTAssertLessThan(abs(goldFar.r - goldFar.b), 8)
    }

    func testBadInputIsReturnedUnchanged() {
        let tiny: [UInt8] = [1, 2, 3, 4]
        XCTAssertEqual(PhotographicStyleID.gold.thumbnailLook.render(rgba: tiny, width: 1, height: 1), tiny)
        XCTAssertEqual(PhotographicStyleID.gold.thumbnailLook.render(rgba: tiny, width: 4, height: 4), tiny)
    }
}
