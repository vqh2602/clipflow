import Foundation
import Vision

enum TextRecognition {
  private static func read(_ data: Data, fast: Bool) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = fast ? .fast : .accurate
    request.usesLanguageCorrection = true
    request.automaticallyDetectsLanguage = !fast
    try VNImageRequestHandler(data: data).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // A cold Vision model can take a long time to compile. Let a fast pass
  // finish first when it has usable text. Only the caller updates history.
  static func extract(_ data: Data) async throws -> String {
    try await firstResult { fast in try read(data, fast: fast) }
  }
  static func firstResult(
    delay: Duration = .seconds(6), read: @escaping @Sendable (Bool) throws -> String
  ) async throws -> String {
    let stream = AsyncStream<Result<String, Error>> { continuation in
      let primary = Task.detached(priority: .userInitiated) {
        continuation.yield(Result { try read(false) })
      }
      let fallback = Task.detached(priority: .userInitiated) {
        do { try await Task.sleep(for: delay) } catch { return }
        guard !Task.isCancelled else { return }
        continuation.yield(Result { try read(true) })
      }
      continuation.onTermination = { _ in
        primary.cancel()
        fallback.cancel()
      }
    }
    var lastError: Error?
    var received = 0
    for await result in stream {
      try Task.checkCancellation()
      switch result {
      case .success(let value): if !value.isEmpty { return value }
      case .failure(let error): lastError = error
      }
      received += 1
      if received == 2 { break }
    }
    try Task.checkCancellation()
    if let lastError { throw lastError }
    return ""
  }
}
