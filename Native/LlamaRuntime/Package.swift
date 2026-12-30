// swift-tools-version: 5.9
import PackageDescription


let package = Package(
  name: "LlamaRuntime",
  platforms: [.macOS(.v14)],
  products: [.library(name: "LlamaRuntime", targets: ["llama"])],
  targets: [
    .binaryTarget(
      name: "llama",
      url: "https://github.com/ggml-org/llama.cpp/releases/download/b13801/llama-b13801-xcframework.zip",
      checksum: "c023de1dfca02734f8ffdd6d3232d84a6caa543487eb7079de3bd4f6f456db29")
  ])
