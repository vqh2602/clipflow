import Foundation
import ImageIO
import Vision

enum TextRecognition {
  private static func read(_ data: Data, fast: Bool) async throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = fast ? .fast : .accurate
    request.usesLanguageCorrection = !fast
    request.automaticallyDetectsLanguage = !fast
    return try await withTaskCancellationHandler {
      let handler: VNImageRequestHandler
      // Keep the accurate pass at source resolution for very small print.
      if fast, let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 2560,
        ] as CFDictionary) {
        handler = VNImageRequestHandler(cgImage: image)
      } else {
        handler = VNImageRequestHandler(data: data)
      }
      try Task.checkCancellation()
      try handler.perform([request])
      return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    } onCancel: { request.cancel() }
  }

  static func extract(_ data: Data) async throws -> String {
    try await firstResult { fast in try await read(data, fast: fast) }
  }

  static func firstResult(
    delay: Duration = .milliseconds(900), read: @escaping @Sendable (Bool) async throws -> String
  ) async throws -> String {
    let (stream, events) = AsyncStream<Result<String, Error>?>.makeStream()
    func start(_ fast: Bool) -> Task<Void, Never> {
      Task.detached(priority: .userInitiated) {
        do { events.yield(.success(try await read(fast))) }
        catch { events.yield(.failure(error)) }
      }
    }
    let primary = start(false)
    let timeout = Task {
      do { try await Task.sleep(for: delay) } catch { return }
      events.yield(nil)
    }
    var fallback: Task<Void, Never>?
    defer {
      events.finish()
      timeout.cancel()
      primary.cancel()
      fallback?.cancel()
    }
    var lastError: Error?
    var received = 0
    for await event in stream {
      try Task.checkCancellation()
      if let result = event {
        switch result {
        case .success(let value): if !value.isEmpty { return value }
        case .failure(let error): lastError = error
        }
        received += 1
        if received == 2 { break }
      }
      if fallback == nil { fallback = start(true) }
    }
    try Task.checkCancellation()
    if let lastError { throw lastError }
    return ""
  }
}
