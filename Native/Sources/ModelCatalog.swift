import Foundation

struct GGUFModel: Identifiable, Hashable {
  let id: String
  let name: String
  let sizeMB: Int
  let url: URL
  let projector: URL?
  let context: Int
  static let catalog: [GGUFModel] = [
    .init(
      id: "gemma-4-e2b", name: "Gemma 4 E2B Instruct (Thinking & Vision)", sizeMB: 3195,
      url: URL(
        string:
          "https://huggingface.co/google/gemma-4-E2B-it-qat-q4_0-gguf/resolve/main/gemma-4-E2B_q4_0-it.gguf"
      )!, projector: nil, context: 32768),
    .init(
      id: "gemma-4-e4b", name: "Gemma 4 E4B Instruct (Thinking & Vision)", sizeMB: 4917,
      url: URL(
        string:
          "https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf/resolve/main/gemma-4-E4B_q4_0-it.gguf"
      )!, projector: nil, context: 32768),
    .init(
      id: "qwen3-0.6b", name: "Qwen3 0.6B (Thinking)", sizeMB: 610,
      url: URL(
        string: "https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q8_0.gguf")!,
      projector: nil, context: 32768),
    .init(
      id: "deepseek-r1-1.5b", name: "DeepSeek-R1-Distill-Qwen-1.5B (Thinking)", sizeMB: 1120,
      url: URL(
        string:
          "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf"
      )!, projector: nil, context: 8192),
    .init(
      id: "deepseek-r1-7b", name: "DeepSeek-R1-Distill-Qwen-7B (Thinking)", sizeMB: 4480,
      url: URL(
        string:
          "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Qwen-7B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf"
      )!, projector: nil, context: 8192),
    .init(
      id: "deepseek-r1-8b", name: "DeepSeek-R1-Distill-Llama-8B (Thinking)", sizeMB: 4920,
      url: URL(
        string:
          "https://huggingface.co/unsloth/DeepSeek-R1-Distill-Llama-8B-GGUF/resolve/main/DeepSeek-R1-Distill-Llama-8B-Q4_K_M.gguf"
      )!, projector: nil, context: 8192),
    .init(
      id: "qwen2.5-coder-7b", name: "Qwen2.5-Coder-7B-Instruct (Thinking / Code)", sizeMB: 4680,
      url: URL(
        string:
          "https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF/resolve/main/qwen2.5-coder-7b-instruct-q4_k_m.gguf"
      )!, projector: nil, context: 8192),
    .init(
      id: "gemma-4-12b-vision", name: "Gemma 4 12B Multimodal (Vision & Thinking)", sizeMB: 7500,
      url: URL(
        string:
          "https://huggingface.co/google/gemma-4-12B-it-qat-q4_0-gguf/resolve/main/gemma-4-12b-it-qat-q4_0.gguf"
      )!,
      projector: URL(
        string:
          "https://huggingface.co/google/gemma-4-12B-it-qat-q4_0-gguf/resolve/main/mmproj-gemma-4-12b-f16.gguf"
      ), context: 8192),
    .init(
      id: "qwen2.5-vl-7b", name: "Qwen2.5-VL-7B Instruct (Vision)", sizeMB: 4460,
      url: URL(
        string:
          "https://huggingface.co/ggml-org/Qwen2.5-VL-7B-Instruct-GGUF/resolve/main/Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf"
      )!,
      projector: URL(
        string:
          "https://huggingface.co/ggml-org/Qwen2.5-VL-7B-Instruct-GGUF/resolve/main/mmproj-Qwen2.5-VL-7B-Instruct-f16.gguf"
      ), context: 8192),
  ]
}
