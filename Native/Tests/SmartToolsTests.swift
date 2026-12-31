import XCTest

@testable import ClipFlow

final class SmartToolsTests: XCTestCase {
  func testMath() {
    for (input, result) in [
      "sqrt(81)+2^3": "17", "-5%2": "1", "2^3^2": "512", "sin(pi/2)": "1", "2*(3-1)": "4",
      "log(100)": "2",
    ] { XCTAssertEqual(Calculator.evaluate(input), result) }
    for invalid in ["1/0", "sqrt(-1)", "1", "sin()", "(2+3", "2+3x"] {
      XCTAssertNil(Calculator.evaluate(invalid))
    }
  }
  func testFlutterCalculatorInputAndOutput() {
    XCTAssertEqual(Calculator.evaluate("(2×3)÷4"), "1.5")
    XCTAssertEqual(Calculator.evaluate("1/3000000"), "3.33333333333e-7")
    XCTAssertEqual(Calculator.evaluate("1/3000000000"), "3.33333333333e-1")
    XCTAssertEqual(Calculator.evaluate("10^20"), "9223372036854775807")
    for input in ["2×3", "1\r\n+2", "(1/0)^0", "sqrt(-1)^0", "log(0)^0"] {
      XCTAssertNil(Calculator.evaluate(input), input)
    }
  }

  func testTransform() {
    XCTAssertEqual(Transform.titleCase.apply("hỒ chí MINH"), "Hồ Chí Minh")
    XCTAssertEqual(Transform.md5Hash.apply("abc"), "900150983cd24fb0d6963f7d28e17f72")
    XCTAssertEqual(
      Transform.cleanLink.apply("https://example.com/?ref=1&spm=2&x=3"), "https://example.com/?x=3")
    XCTAssertEqual(Transform.encodeURL.apply("a.b~c /"), "a.b~c%20%2F")
    XCTAssertTrue(
      Transform.unixTime.apply("1700000000000")?.hasSuffix("2023-11-14T22:13:20.000Z") == true)
    XCTAssertEqual(Clip.classify("eyJhbGciOiJIUzI1NiJ9.e30.x"), "jwt")
    XCTAssertEqual(Clip.classify("eyJabc.a.a"), "text")
  }
}

extension SmartToolsTests {
  func testLinkCleanerPreservesEncodedQueryValues() {
    XCTAssertEqual(
      Transform.cleanLink.apply(
        "https://example.org/p?sig=a%2Bb%2F%3D&%75tm_source=ads&k=X&k=Y#page"),
      "https://example.org/p?sig=a%2Bb%2F%3D&k=X&k=Y#page")
  }

  func testLinkCleanerMatchesFlutterQueryNormalization() {
    XCTAssertEqual(
      Transform.cleanLink.apply(
        "HTTPS://Example.COM:443/a/../b%2fc?flag&z=1&x=2&z=3&=ignored&&q=a%20b%2Bc&%75tm_source=x#%E2%98%83"
      ),
      "https://example.com/b%2Fc?flag&z=1&z=3&x=2&=ignored&q=a+b%2Bc#%E2%98%83")
    XCTAssertEqual(
      Transform.cleanLink.apply("https://example.com/?q=%21%27%28%29%2A%7E&empty="),
      "https://example.com/?q=%21%27%28%29%2A~&empty")
    XCTAssertEqual(
      Transform.cleanLink.apply("https://u:p@example.com:443/%2e/a//b/%3F?x=1"),
      "https://u:p@example.com/a//b/%3F?x=1")
    XCTAssertEqual(
      Transform.cleanLink.apply("https://example.com/../../a/./b/.."),
      "https://example.com/a/")
    XCTAssertNil(Transform.cleanLink.apply("https://example.com?%FF=x"))
    XCTAssertNil(Transform.cleanLink.apply("http:///path"))
  }

  func testFlutterTimestampFormatsAndPrecision() {
    for (input, utc) in [
      ("20260103T131415,1234567-0230", "2026-01-03T15:44:15.123456Z"),
      ("2020-01-42T00:00:00Z", "2020-02-11T00:00:00.000Z"),
      ("-100000000001", "1966-10-31T14:13:19.999Z"),
      ("0x6553F100", "2023-11-14T22:13:20.000Z"),
      ("8640000000000000", "+275760-09-13T00:00:00.000Z"),
      ("2020-01-01T00:00:00.000001+01", "2019-12-31T23:00:00.000001Z"),
      ("1582-10-05T00:00:00Z", "1582-10-05T00:00:00.000Z"),
      ("0000-01-01T00:00:00Z", "0000-01-01T00:00:00.000Z"),
    ] {
      XCTAssertTrue(Transform.unixTime.apply(input)?.hasSuffix("UTC: " + utc) == true, input)
    }
    XCTAssertNil(Transform.unixTime.apply("8640000000000001"))
    XCTAssertNil(Transform.unixTime.apply("2026-01-03 junk"))
  }

  func testTimestampWithLocalTimeAndFractionalUTC() {
    XCTAssertTrue(
      Transform.unixTime.apply("2026-01-03 13:14:15")?.contains("Local: 2026-01-03T13:14:15")
        == true)
    XCTAssertTrue(
      Transform.unixTime.apply("2026-01-03T13:14:15.234Z")?.contains(
        "UTC: 2026-01-03T13:14:15.234Z") == true)
  }
}

extension SmartToolsTests {
  func testSpreadsheetAndListFormatting() {
    let input = "  A \u{00a0} B\t\t C  \r\n\t\t\r\n\"D\nE\"\t F \tG"
    XCTAssertEqual(Transform.cleanSheet.apply(input), "A B\t\tC\nD E\tF\tG")
    XCTAssertEqual(Transform.cellsToList.apply(input), "A B\nC\nD E\nF\nG")
    XCTAssertEqual(Transform.commaList.apply(input), "A B, C, D E, F, G")
    XCTAssertEqual(Transform.cleanSpaces.apply(" a  b\u{200B}  \r\n c "), "a b\nc")
    XCTAssertEqual(Transform.removeBlankLines.apply(" a\n  \n\nb"), " a\nb")
    XCTAssertEqual(Transform.singleLine.apply(" a \t b\n  c"), "a b c")
    XCTAssertEqual(Transform.splitList.apply("A, B; C|D\tE"), "A\nB\nC\nD\nE")
    XCTAssertEqual(Transform.restoreList.apply("1. Một 2. Hai • Ba • Bốn"), "1. Một\n2. Hai\n• Ba\n• Bốn")
    XCTAssertEqual(Transform.stripBullets.apply("1. Một\n• Hai\n- Ba\n-42"), "Một\nHai\nBa\n-42")
    XCTAssertEqual(Set(Transform.menuGroups.flatMap { $0 }), Set(Transform.allCases).subtracting([.calculate, .cleanLink]))
  }
}
