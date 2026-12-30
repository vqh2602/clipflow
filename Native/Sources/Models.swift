import SwiftUI
import UniformTypeIdentifiers

extension GGUFModel {
  static let directory = URL.applicationSupportDirectory.appending(
    path: "com.clipflow.native/ai_models")
  func file(_ vision: Bool = false) -> URL {
    Self.directory.appendingPathComponent(id + (vision ? "_mmproj" : "") + ".gguf")
  }
  static func valid(_ url: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    guard let header = try? handle.read(upToCount: 8), header.count == 8,
      header.prefix(4) == Data("GGUF".utf8), [2, 3].contains(header[4]),
      header.suffix(3) == Data([0, 0, 0]), let size = try? handle.seekToEnd()
    else { return false }
    return size > 5 * 1024 * 1024
  }
  func installed(_ vision: Bool = false) -> URL? {
    let url = file(vision)
    return Self.valid(url) ? url : nil
  }
  var ready: Bool { installed() != nil && (projector == nil || installed(true) != nil) }
  var resume: URL { file().appendingPathExtension("resume") }
}
@MainActor final class ModelManager: ObservableObject {
  static let shared = ModelManager()
  @Published var selected =
    UserDefaults.standard.string(forKey: "selectedAiModel") ?? GGUFModel.catalog.first(where: {
      $0.ready
    })?.id ?? "apple"
  {
    didSet { UserDefaults.standard.set(selected, forKey: "selectedAiModel") }
  }
  @Published var custom = UserDefaults.standard.string(forKey: "customGGUF") ?? "" {
    didSet { UserDefaults.standard.set(custom, forKey: "customGGUF") }
  }
  @Published var customProjector = UserDefaults.standard.string(forKey: "customProjector") ?? "" {
    didSet { UserDefaults.standard.set(customProjector, forKey: "customProjector") }
  }
  @Published var active: String?
  @Published var progress: Progress?
  @Published var error = ""
  @Published var pausing = false
  private var job: URLSessionDownloadTask?
  private var generation = UUID()
  var model: GGUFModel? { GGUFModel.catalog.first { $0.id == selected } }
  var file: URL? {
    if selected == "custom" && !custom.isEmpty { return URL(fileURLWithPath: custom) }
    return model?.installed()
  }
  var projector: URL? {
    if selected == "custom" && !customProjector.isEmpty {
      return URL(fileURLWithPath: customProjector)
    }
    return model?.projector == nil ? nil : model?.installed(true)
  }
  func choose(vision: Bool) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
    panel.message = vision ? "Select the matching mmproj GGUF" : "Select a local GGUF model"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    guard GGUFModel.valid(url) else {
      error = "Not a valid GGUF file."
      return
    }
    if vision {
      customProjector = url.path
    } else {
      custom = url.path
      customProjector = ""
    }
    selected = "custom"
    error = ""
  }
  func download(_ model: GGUFModel) {
    guard active == nil else { return }
    error = ""
    let vision = model.installed() != nil
    guard let url = vision ? model.projector : model.url else { return }
    let destination = model.file(vision)
    let token = UUID()
    generation = token
    do {
      try FileManager.default.createDirectory(
        at: GGUFModel.directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      let complete: @Sendable (URL?, URLResponse?, Error?) -> Void = {
        [weak self] temp, response, error in
        if (error as? URLError)?.code == .cancelled { return }
        let result = Result<Void, Error> {
          guard let temp, let response = response as? HTTPURLResponse,
            [200, 206].contains(response.statusCode)
          else { throw error ?? URLError(.badServerResponse) }
          guard GGUFModel.valid(temp) else { throw InferenceError.load }
          let fm = FileManager.default
          if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: temp)
          } else {
            try fm.moveItem(at: temp, to: destination)
          }
        }
        DispatchQueue.main.async {
          guard let self, self.generation == token else { return }
          self.clear()
          try? FileManager.default.removeItem(at: model.resume)
          switch result {
          case .success:
            if model.ready { self.selected = model.id } else { self.download(model) }
          case .failure(let failure):
            if let data = (failure as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            {
              try? data.write(to: model.resume, options: .atomic)
            }
            self.error = failure.localizedDescription
          }
        }
      }
      let task: URLSessionDownloadTask
      if let resume = try? Data(contentsOf: model.resume) {
        task = URLSession.shared.downloadTask(withResumeData: resume, completionHandler: complete)
      } else {
        task = URLSession.shared.downloadTask(with: url, completionHandler: complete)
      }
      job = task
      active = model.id
      progress = task.progress
      task.resume()
    } catch { self.error = error.localizedDescription }
  }
  func clear() {
    active = nil
    progress = nil
    job = nil
    pausing = false
  }
  func pause(_ model: GGUFModel) {
    guard let job, active == model.id, !pausing else { return }
    pausing = true
    let token = generation
    job.cancel { [weak self] data in
      DispatchQueue.main.async {
        guard let self, self.generation == token else { return }
        if let data {
          try? data.write(to: model.resume, options: .atomic)
        } else {
          self.error = "The host did not provide resume data. Restart the download."
        }
        self.clear()
      }
    }
  }
  func remove(_ model: GGUFModel) {
    guard active != model.id else { return }
    Task {
      await GGUFEngine.shared.unload()
      do {
        let fm = FileManager.default
        for url in [model.file(), model.file(true), model.resume]
        where fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        if selected == model.id && !model.ready { selected = "apple" }
        objectWillChange.send()
      } catch { self.error = error.localizedDescription }
    }
  }
}
struct ModelPicker: View {
  @ObservedObject var models: ModelManager
  var body: some View {
    Picker("Model", selection: $models.selected) {
      Text("Apple Intelligence").tag("apple")
      ForEach(GGUFModel.catalog.filter { $0.ready || $0.id == models.selected }) { model in
        Text(model.name).tag(model.id)
      }
      if !models.custom.isEmpty {
        Text(URL(fileURLWithPath: models.custom).lastPathComponent).tag("custom")
      }
    }
  }
}
struct AISettings: View {
  @ObservedObject var models = ModelManager.shared
  @AppStorage("aiEnabled") var enabled = true
  @AppStorage("aiMode") var mode = "balanced"
  @AppStorage("aiContext") var context = 4096
  @State var removing: GGUFModel?
  var body: some View {
    Form {
      Section("On-device AI") {
        Toggle("Enable AI", isOn: $enabled)
        ModelPicker(models: models)
        Picker("Performance", selection: $mode) {
          Text("Fast").tag("fast")
          Text("Balanced").tag("balanced")
          Text("Smart").tag("smart")
        }
        Picker("Context size", selection: $context) {
          ForEach([2048, 4096, 8192, 16384, 32768], id: \.self) { Text(String($0)).tag($0) }
        }
        HStack {
          Button("Open GGUF…") { models.choose(vision: false) }
          if models.selected == "custom" { Button("Add mmproj…") { models.choose(vision: true) } }
          Button("Unload") { Task { await GGUFEngine.shared.unload() } }
        }
        if !models.error.isEmpty { Text(models.error).foregroundStyle(.red) }
      }
      Section("GGUF models") {
        ForEach(GGUFModel.catalog) { model in
          HStack {
            VStack(alignment: .leading) {
              Text(model.name).bold()
              Text("\(model.sizeMB) MB · " + (model.projector == nil ? "Text" : "Text + image"))
                .foregroundStyle(.secondary)
            }
            Spacer()
            if models.active == model.id {
              if let progress = models.progress { ProgressView(progress).frame(width: 100) }
              Button("Pause") { models.pause(model) }.disabled(models.pausing)
            } else {
              if model.ready {
                Button(models.selected == model.id ? "Selected" : "Use") {
                  models.selected = model.id
                }.disabled(models.selected == model.id)
              } else {
                Button(
                  FileManager.default.fileExists(atPath: model.resume.path) ? "Resume" : "Download"
                ) { models.download(model) }.disabled(models.active != nil)
              }
              if [model.file(), model.file(true), model.resume].contains(where: {
                FileManager.default.fileExists(atPath: $0.path)
              }) {
                Button("Remove", systemImage: "trash") { removing = model }
                  .labelStyle(.iconOnly).help("ai_delete_model")
              }
            }
          }
        }
      }
    }.formStyle(.grouped).confirmationDialog(
      "Delete the native model files?",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      titleVisibility: .visible, presenting: removing
    ) { model in Button("Remove", role: .destructive) { models.remove(model) } }
  }
}
