import NaturalLanguage
import XCTest

@testable import ClipFlow

final class GGUFTests: XCTestCase {
  func testLocalQwen() async throws {
    let file = URL.applicationSupportDirectory.appending(
      path: "com.clipflow.clipflow/ai_models/qwen3-0.6b.gguf")
    guard FileManager.default.fileExists(atPath: file.path) else {
      throw XCTSkip("Optional Qwen3 0.6B fixture not installed")
    }
    var request = InferenceRequest(
      file: file, turns: [ModelTurn(role: "user", text: "Return the number 42 only. /no_think")],
      context: 1024, limit: 40, temperature: 0)
    let result = try await GGUFEngine.shared.generate(request) { _ in }
    print("Qwen fixture result:", result)
    XCTAssertTrue(result.contains("42"))
    request.grammar = "root ::= \"yes\""
    let constrained = try await GGUFEngine.shared.generate(request) { _ in }
    XCTAssertEqual(constrained, "yes")
    request.turns = [ModelTurn(role: "user", text: String(repeating: "word ", count: 3000))]
    do {
      _ = try await GGUFEngine.shared.generate(request) { _ in }
      XCTFail("Expected overflow")
    } catch InferenceError.overflow {}
    await GGUFEngine.shared.unload()
  }
}
extension GGUFTests {
  func testModelCatalog() throws {
    XCTAssertEqual(GGUFModel.catalog.count, 9)
    XCTAssertEqual(GGUFModel.catalog.filter { $0.projector != nil }.count, 2)
    XCTAssertEqual(AssistantAction.all.count, 12)
    XCTAssertTrue(AssistantAction.all.allSatisfy { !$0.choices.isEmpty })
    XCTAssertEqual(ChatText.visible("<think>partial"), "")
    XCTAssertEqual(ChatText.visible("<think>hidden</think>\nanswer"), "answer")
    let source = ChatText.context(
      query: "work",
      clips: [Clip(content: "other", kind: "text"), Clip(content: "work document", kind: "text")],
      limit: 300)
    XCTAssertTrue(source.contains("work document"))
    XCTAssertFalse(source.contains("other"))
  }
}
final class RetrievalTests: XCTestCase {
  func testFusionAndDistance() {
    XCTAssertEqual(Retrieval.fuse([0, 1], [2, 1]), [1, 0, 2])
    XCTAssertEqual(Retrieval.similarity([0, 1], [0, 3]), 1, accuracy: 0.00001)
    XCTAssertEqual(Retrieval.similarity([0, 1], [1, 0]), 0)
    XCTAssertEqual(Retrieval.similarity([0, 0], [1, 0]), 0)
  }
  func testPrivateAndFilteredContext() async throws {
    let items = [
      Clip(content: "123456", kind: "text", pinned: true),
      Clip(content: "Hóa đơn", kind: "text", pinned: true),
      Clip(content: "Hóa đơn khác", kind: "text"),
    ]
    let value = try await Retrieval.shared.search("is:pinned", clips: items, limit: 500)
    XCTAssertTrue(value.contains("Hóa đơn"))
    XCTAssertFalse(value.contains("khác"))
    XCTAssertFalse(value.contains("123456"))
    XCTAssertTrue(ChatText.context(query: "hoa", clips: items, limit: 500).contains("Hóa"))
    XCTAssertTrue(ChatText.context(query: "missing", clips: items, limit: 500).isEmpty)
  }
}

extension RetrievalTests {
  func testLocalSentenceRetrieval() async throws {
    let samples = [
      Clip(content: "Book a flight to Berlin", kind: "text"),
      Clip(content: "Replace the kitchen tiles", kind: "text"),
    ]
    let result = try await Retrieval.shared.search(
      "Book a flight to Berlin", clips: samples, limit: 500)
    XCTAssertTrue(result.contains("[1] "))
    XCTAssertTrue(result.components(separatedBy: "[2]").first?.contains("Book a flight") == true)
    let vietnamese = try await Retrieval.shared.search(
      "hóa đơn", clips: [Clip(content: "Hoa don dien", kind: "text")], limit: 500)
    XCTAssertTrue(vietnamese.contains("Hoa don dien"))
  }
}
extension RetrievalTests {
  func testSemanticMatchWithoutSharedWords() async throws {
    let question = "A dog is running."
    let clips = [Clip(content: "The puppy runs.", kind: "text")]
    XCTAssertTrue(ChatText.context(query: question, clips: clips, limit: 500).isEmpty)
    guard let model = NLEmbedding.sentenceEmbedding(for: .english),
      let first = model.vector(for: question),
      let second = model.vector(for: clips[0].content + "   "),
      Retrieval.similarity(first, second) > 0.4
    else {
      throw XCTSkip("English sentence model unavailable or below threshold on this system")
    }
    let value = try await Retrieval.shared.search(question, clips: clips, limit: 500)
    XCTAssertTrue(value.contains("The puppy runs."))
  }
}
