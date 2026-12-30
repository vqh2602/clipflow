import XCTest

@testable import ClipFlow

final class CloudTests: XCTestCase {
  func testForm() throws {
    let gif = try XCTUnwrap(
      Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"))
    for host in ImageHost.allCases {
      let request = try host.request(bytes: gif, key: "sample+key")
      let bytes = try XCTUnwrap(request.httpBody)
      let body = String(decoding: bytes, as: UTF8.self)
      XCTAssertTrue(body.contains("filename=\"clip.gif\""))
      XCTAssertTrue(body.contains("Content-Type: image/gif"))
      XCTAssertNotNil(bytes.range(of: gif))
      XCTAssertTrue(body.contains(host == .imgbb ? "name=\"image\"" : "name=\"source\""))
      XCTAssertEqual(request.url?.query, host == .imgbb ? "key=sample%2Bkey" : nil)
      XCTAssertEqual(body.contains("name=\"key\""), host == .freeimage)
      XCTAssertThrowsError(try host.request(bytes: Data(), key: " "))
    }
  }
  func testProviderResponses() throws {
    XCTAssertEqual(
      try ImageHost.imgbb.link(
        Data(
          #"{"success":true,"status":200,"data":{"image":{"url":"https://example.com/a"}}}"#.utf8)),
      "https://example.com/a")
    XCTAssertEqual(
      try ImageHost.freeimage.link(
        Data(#"{"status_code":200,"image":{"display_url":"https://example.com/b"}}"#.utf8)),
      "https://example.com/b")
    XCTAssertEqual(
      try ImageHost.freeimage.link(
        Data(
          #"{"status_code":200,"image":{"url":null,"display_url":"https://example.com/b"}}"#.utf8)),
      "https://example.com/b")
    XCTAssertThrowsError(
      try ImageHost.freeimage.link(Data(#"{"status_code":200,"image":{"url":"file:///etc"}}"#.utf8))
    )
    XCTAssertThrowsError(try ImageHost.imgbb.link(Data(#"{"success":false,"status":400}"#.utf8)))
  }
}
