import Foundation
import llama

struct ModelTurn: Sendable, Identifiable, Equatable, Codable {
  private(set) var id = UUID()
  let role: String
  var text: String
  var timestamp = Date()
}
struct InferenceRequest: Sendable {
  let file: URL
  var projector: URL?
  var image: Data?
  var turns: [ModelTurn]
  var context = 4096
  var limit = 768
  var temperature: Float = 0.55
  var grammar: String?
}
enum InferenceError: LocalizedError {
  case load, context, template, input, overflow, decode, vision
  var errorDescription: String? {
    switch self {
    case .load: return "Cannot load this GGUF model. Check the file and available memory."
    case .context: return "Could not allocate a model context."
    case .template: return "The model has an unsupported chat template."
    case .input: return "Cannot tokenize this input."
    case .overflow:
      return "Input exceeds the context window. Shorten the input or increase the context size."
    case .decode: return "The local model could not generate a response."
    case .vision: return "A compatible vision model and mmproj file are required for image input."
    }
  }
}
actor GGUFEngine {
  static let shared = GGUFEngine()
  private var loaded: OpaquePointer?
  private var current: URL?
  private var backend = false
  func unload() {
    if let loaded { llama_model_free(loaded) }
    loaded = nil
    current = nil
  }
  private func load(_ file: URL) throws -> OpaquePointer {
    if current == file, let loaded { return loaded }
    unload()
    if !backend {
      llama_backend_init()
      backend = true
    }
    var params = llama_model_default_params()
    #if arch(arm64)
      params.n_gpu_layers = 99
    #else
      params.n_gpu_layers = 0
    #endif
    guard let model = llama_model_load_from_file(file.path, params) else {
      throw InferenceError.load
    }
    current = file
    loaded = model
    return model
  }
  private func format(_ model: OpaquePointer, turns: [ModelTurn]) throws -> String {
    var strings = [UnsafeMutablePointer<CChar>]()
    defer { for ptr in strings { free(ptr) } }
    func copy(_ value: String) throws -> UnsafePointer<CChar> {
      guard let ptr = strdup(value.replacingOccurrences(of: "\0", with: "�")) else {
        throw InferenceError.input
      }
      strings.append(ptr)
      return UnsafePointer(ptr)
    }
    let chat = try turns.map { try llama_chat_message(role: copy($0.role), content: copy($0.text)) }
    let template = llama_model_chat_template(model, nil)
    var result = [CChar](repeating: 0, count: 4096)
    var count = llama_chat_apply_template(
      template, chat, chat.count, true, &result, Int32(result.count))
    if count >= result.count {
      result = [CChar](repeating: 0, count: Int(count) + 1)
      count = llama_chat_apply_template(
        template, chat, chat.count, true, &result, Int32(result.count))
    }
    guard count > 0, count < result.count else { throw InferenceError.template }
    return String(decoding: result.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }
  private func tokens(_ text: String, vocab: OpaquePointer) throws -> [llama_token] {
    guard let size = Int32(exactly: text.utf8.count) else { throw InferenceError.input }
    let needed = llama_tokenize(vocab, text, size, nil, 0, true, true)
    guard needed < 0, needed != Int32.min else { throw InferenceError.input }
    var result = [llama_token](repeating: 0, count: Int(-needed))
    guard llama_tokenize(vocab, text, size, &result, -needed, true, true) == -needed else {
      throw InferenceError.input
    }
    return result
  }
  private func imagePrompt(
    _ prompt: String, model: OpaquePointer, ctx: OpaquePointer, projector: URL, data: Data,
    capacity: Int
  ) throws -> Int32 {
    guard let vision = mtmd_init_from_file(projector.path, model, mtmd_context_params_default())
    else { throw InferenceError.vision }
    defer { mtmd_free(vision) }
    let wrapper = data.withUnsafeBytes { bytes in
      mtmd_helper_bitmap_init_from_buf(
        vision, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, false,
        mtmd_helper_init_opt_default())
    }
    guard let bitmap = wrapper.bitmap else { throw InferenceError.vision }
    defer { mtmd_bitmap_free(bitmap) }
    guard let chunks = mtmd_input_chunks_init() else { throw InferenceError.vision }
    defer { mtmd_input_chunks_free(chunks) }
    var pointer: OpaquePointer? = bitmap
    let status = prompt.withCString { str in
      var input = mtmd_input_text(
        text: str, text_len: prompt.utf8.count, add_special: true, parse_special: true)
      return mtmd_tokenize(vision, chunks, &input, &pointer, 1)
    }
    guard status == 0 else { throw InferenceError.vision }
    guard mtmd_helper_get_n_tokens(chunks) < capacity else { throw InferenceError.overflow }
    var past: Int32 = 0
    guard mtmd_helper_eval_chunks(vision, ctx, chunks, 0, 0, 512, true, &past) == 0 else {
      throw InferenceError.decode
    }
    return past
  }
  func generate(_ request: InferenceRequest, emit: @Sendable (String) -> Void) throws -> String {
    try Task.checkCancellation()
    let model = try load(request.file)
    guard let vocab = llama_model_get_vocab(model) else { throw InferenceError.load }
    var turns = request.turns
    if request.image != nil {
      guard request.projector != nil, let marker = mtmd_default_marker(),
        let index = turns.lastIndex(where: { $0.role == "user" })
      else { throw InferenceError.vision }
      turns[index].text = String(cString: marker) + "\n" + turns[index].text
    }
    let prompt = try format(model, turns: turns)
    var config = llama_context_default_params()
    let capacity = min(max(512, request.context), 32768)
    config.n_ctx = UInt32(capacity)
    config.n_batch = 512
    config.n_threads = Int32(max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 1)))
    config.n_threads_batch = config.n_threads
    guard let ctx = llama_init_from_model(model, config) else { throw InferenceError.context }
    defer { llama_free(ctx) }
    guard let batch = llama_batch_ext_init(ctx) else { throw InferenceError.context }
    defer { llama_batch_ext_free(batch) }
    var pos: Int32 = 0
    func evaluate(_ ids: ArraySlice<llama_token>, last: Bool) throws {
      try Task.checkCancellation()
      llama_batch_ext_clear(batch)
      for i in ids.indices {
        let index = llama_batch_ext_add_token(batch, 0, ids[i])
        guard index >= 0, llama_batch_ext_set_pos(batch, index, &pos),
          llama_batch_ext_set_output_logits(batch, index, last && i == ids.endIndex - 1)
        else { throw InferenceError.decode }
        pos += 1
      }
      guard llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else {
        throw InferenceError.decode
      }
    }
    if let image = request.image, let projector = request.projector {
      pos = try imagePrompt(
        prompt, model: model, ctx: ctx, projector: projector, data: image, capacity: capacity)
    } else {
      let ids = try tokens(prompt, vocab: vocab)
      guard ids.count < capacity else { throw InferenceError.overflow }
      for start in stride(from: 0, to: ids.count, by: 512) {
        let end = min(start + 512, ids.count)
        try evaluate(ids[start..<end], last: end == ids.count)
      }
    }
    guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
      throw InferenceError.decode
    }
    defer { llama_sampler_free(sampler) }
    if let grammar = request.grammar {
      guard let constraint = llama_sampler_init_grammar(vocab, grammar, "root") else {
        throw InferenceError.input
      }
      llama_sampler_chain_add(sampler, constraint)
    }
    if request.temperature <= 0 {
      llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
    } else {
      llama_sampler_chain_add(
        sampler, llama_sampler_init_penalties(llama_vocab_n_tokens(vocab), 64, 1.08, 0, 0))
      llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
      llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
      llama_sampler_chain_add(sampler, llama_sampler_init_temp(request.temperature))
      llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))
    }
    var bytes = Data()
    var output = ""
    var piece = [CChar](repeating: 0, count: 256)
    let budget = min(request.limit, capacity - Int(pos))
    guard budget > 0 else { throw InferenceError.overflow }
    for i in 0..<budget {
      try Task.checkCancellation()
      let token = llama_sampler_sample(sampler, ctx, -1)
      if llama_vocab_is_eog(vocab, token) { break }
      var count = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, true)
      if count < 0 {
        piece = [CChar](repeating: 0, count: Int(-count))
        count = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, true)
      }
      guard count >= 0 else { throw InferenceError.decode }
      bytes.append(contentsOf: piece.prefix(Int(count)).map { UInt8(bitPattern: $0) })
      if let text = String(data: bytes, encoding: .utf8) {
        output += text
        emit(text)
        bytes.removeAll(keepingCapacity: true)
      }
      if i + 1 < budget { try evaluate([token], last: true) }
    }
    return output
  }
}
