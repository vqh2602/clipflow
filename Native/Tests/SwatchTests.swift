import XCTest

@testable import ClipFlow

final class SwatchTests: XCTestCase {
  func testColorFormats() throws {
    let swatch = try XCTUnwrap(Swatch.parse("#ea3380"))
    XCTAssertEqual(swatch.name, "Violet Red")
    XCTAssertEqual(
      swatch.formats,
      [
        "#EA3380", "rgb(234, 51, 128)", "hsl(335°, 81%, 56%)", "hsv(335°, 78%, 92%)",
        "cmyk(0%, 78%, 45%, 8%)",
      ])
    for format in swatch.formats { XCTAssertNotNil(Swatch.parse(format)) }
    XCTAssertEqual(Swatch.parse("#f008")?.formats.first, "#FF000088")
  }
}
