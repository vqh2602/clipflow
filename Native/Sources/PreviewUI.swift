import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct FileCard: View {
  let item: Clip
  var compact = false
  var expanded = false
  var searchTerms: [String] = []
  @Environment(\.colorScheme) private var colorScheme
  @State private var quickLook: URL?
  @State private var summary: FileSummary?
  @State private var image: CGImage?
  var body: some View {
    let files = item.fileURLs
    let file = summary?.first ?? files.first
    HStack(spacing: compact ? 5 : 12) {
      Group {
        if let image {
          Image(decorative: image, scale: 2).resizable().scaledToFit()
        } else if let file {
          Image(
            nsImage: NSWorkspace.shared.icon(
              for: UTType(filenameExtension: file.pathExtension) ?? .data)
          ).resizable().scaledToFit()
        }
      }.frame(width: compact ? 38 : expanded ? 180 : 88, height: compact ? 42 : expanded ? 155 : 84)
      VStack(alignment: .leading, spacing: 4) {
        Text(ClipboardSearchHighlight.text(
          file?.lastPathComponent ?? item.content, terms: searchTerms, scheme: colorScheme
        )).font(
          .system(size: compact ? 11 : 13, weight: .medium)
        ).lineLimit(2).truncationMode(.middle)
        HStack {
          if files.count > 1 { Text(String(files.count) + " " + AppLanguage.text("files")) }
          Text(summary?.bytes.map(FileSummary.size) ?? "—")
          if summary != nil && summary?.first == nil { Text("preview_file_missing") }
        }.font(.caption2).foregroundStyle(.secondary)
        if !compact {
          HStack {
            Button("preview", systemImage: "magnifyingglass") { quickLook = summary?.first }
              .labelStyle(.iconOnly).disabled(summary?.first == nil).help("preview")
              .quickLookPreview($quickLook, in: summary?.available ?? [])
            Button("show_in_folder", systemImage: "folder") {
              NSWorkspace.shared.activateFileViewerSelecting(
                files.filter { FileManager.default.fileExists(atPath: $0.path) })
            }.disabled(summary?.first == nil).help("show_in_folder")
          }.controlSize(.small)
        }
      }
      Spacer(minLength: 0)
    }.task(id: item.content) {
      summary = nil
      image = nil
      let info = await Task.detached(priority: .utility) { FileSummary(files) }.value
      guard !Task.isCancelled else { return }
      summary = info
      let rendered = await info.thumbnail()
      if !Task.isCancelled { image = rendered }
    }
  }
}

actor CoverCache {
  private final class Box {
    let value: NetworkPicture
    let expires = Date().addingTimeInterval(7 * 86400)
    init(_ value: NetworkPicture) { self.value = value }
  }
  static let shared = CoverCache()
  private let images = NSCache<NSURL, Box>()
  private init() { images.totalCostLimit = 24 * 1024 * 1024 }
  func load(_ url: URL, refresh: Bool) async -> NetworkPicture? {
    if !refresh, let cached = images.object(forKey: url as NSURL), cached.expires > Date() {
      return cached.value
    }
    guard let picture = await PreviewHTTP.picture(url) else { return nil }
    images.setObject(
      Box(picture), forKey: url as NSURL,
      cost: picture.size + picture.thumbnail.height * picture.thumbnail.bytesPerRow)
    return picture
  }
}
struct LinkArtwork {
  let metadata: LinkMetadata?
  let picture: NetworkPicture?
  var directImage: Bool { metadata?.directImage == true }
}

actor LinkArtworkCache {
  private final class Entry {
    let artwork: LinkArtwork
    let expires = Date().addingTimeInterval(3600)
    init(_ artwork: LinkArtwork) { self.artwork = artwork }
  }
  static let shared = LinkArtworkCache()
  private let cache = NSCache<NSURL, Entry>()
  private var pending: [URL: Task<LinkArtwork, Error>] = [:]

  private init() {
    cache.countLimit = 96
    cache.totalCostLimit = 24 * 1024 * 1024
  }

  func load(_ url: URL, metadata: LinkMetadata?, refresh: Bool = false) async throws -> LinkArtwork {
    if !refresh, let entry = cache.object(forKey: url as NSURL), entry.expires > Date() {
      return entry.artwork
    }
    if let operation = pending[url] { return try await operation.value }
    let operation = Task {
      if !refresh, let metadata, metadata.fresh(), metadata.directImage != true {
        return await Self.loadCover(metadata, refresh: false)
      }
      let (data, resolved) = try await PreviewHTTP.fetch(url, allowEither: true)
      if let picture = NetworkPicture(data) {
        return LinkArtwork(
          metadata: LinkMetadata(resolvedUrl: resolved.absoluteString, directImage: true),
          picture: picture)
      }
      return await Self.loadCover(PreviewHTTP.metadata(data, page: resolved), refresh: refresh)
    }
    pending[url] = operation
    defer { pending[url] = nil }
    let result = try await operation.value
    let cost = result.picture.map { $0.size + $0.thumbnail.height * $0.thumbnail.bytesPerRow } ?? 0
    cache.setObject(Entry(result), forKey: url as NSURL, cost: cost)
    return result
  }

  private static func loadCover(_ metadata: LinkMetadata, refresh: Bool) async -> LinkArtwork {
    guard let image = metadata.imageUrl.flatMap({ URL(string: $0) }) else {
      return LinkArtwork(metadata: metadata, picture: nil)
    }
    let cover = await CoverCache.shared.load(image, refresh: refresh)
    return LinkArtwork(metadata: metadata, picture: cover)
  }
}

struct PreviewAddress: View {
  @Environment(\.clipboardGlass) private var glass
  let item: Clip
  var terms: [String] = []
  var compact = false
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    if item.previewAddress != nil {
      let address = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
      Text(ClipboardSearchHighlight.text(address, terms: terms, scheme: scheme))
        .font(.system(size: compact ? 11 : 13))
        .foregroundStyle(ClipboardColors(scheme: scheme, onGlass: glass.liquid).link)
        .lineLimit(1).truncationMode(.middle)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(Text(verbatim: address))
    }
  }
}

struct LinkThumbnail: View {
  @Environment(\.clipboardGlass) private var glass
  let item: Clip
  let terms: [String]
  var compact = false
  @Environment(\.colorScheme) private var scheme
  @AppStorage("autoPreviews") private var automatic = false
  @State private var picture: NetworkPicture?

  var body: some View {
    content(picture: picture)
    .task(id: "\(automatic)-\(item.content)") {
      picture = nil
      guard automatic, let url = item.linkURL else { return }
      let result = try? await LinkArtworkCache.shared.load(url, metadata: item.preview)
      if !Task.isCancelled { picture = result?.picture }
    }
  }

  func content(picture: NetworkPicture?) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      if let picture {
        Image(decorative: picture.thumbnail, scale: 2)
          .resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        PreviewAddress(item: item, terms: terms, compact: compact).layoutPriority(1)
      } else {
        if let url = item.linkURL, let info = item.preview {
          Text(ClipboardSearchHighlight.text(info.display(url), terms: terms, scheme: scheme))
            .lineLimit(compact ? 1 : 2).multilineTextAlignment(.leading)
        }
        Text(ClipboardSearchHighlight.text(item.content, terms: terms, scheme: scheme))
          .font(.system(size: compact ? 12 : 13))
          .foregroundStyle(ClipboardColors(scheme: scheme, onGlass: glass.liquid).link)
          .lineLimit(compact ? 3 : 6).multilineTextAlignment(.leading).layoutPriority(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

struct WebCard: View {
  @Environment(\.clipboardGlass) private var glass
  @ObservedObject var store: Store
  let item: Clip
  let url: URL
  var expanded = false
  var requested = false
  @AppStorage("autoPreviews") private var automatic = false
  @State private var reload = 0
  @State private var loading = false
  @State private var failed = false
  @State private var cover: NetworkPicture?
  @State private var viewingImage = false
  @State private var directImage = false
  var body: some View {
    let preview = item.preview
    VStack(alignment: .leading, spacing: 8) {
      if expanded, let cover {
        if directImage {
          Button {
            viewingImage = true
          } label: {
            coverImage(cover).overlay(alignment: .bottomTrailing) {
              Image(systemName: "arrow.up.left.and.arrow.down.right").padding(8)
                .background(.regularMaterial, in: Circle()).padding(4)
            }
          }.buttonStyle(.plain).help("image_zoom")
        } else {
          coverImage(cover)
        }
        Text("\(cover.width) × \(cover.height) px · " + FileSummary.size(Int64(cover.size)))
          .font(.caption).foregroundStyle(.secondary)
      }
      HStack(spacing: 12) {
        Link(destination: url) {
          HStack(spacing: 10) {
            if !expanded || cover == nil {
              Group {
                if let cover {
                  Image(decorative: cover.thumbnail, scale: 2).resizable().scaledToFill()
                } else {
                  Image(systemName: "globe").font(.title)
                }
              }.frame(width: 76, height: 76).background(.quaternary).clipShape(
                RoundedRectangle(cornerRadius: 9))
            }
            VStack(alignment: .leading, spacing: 4) {
              Text(preview?.display(url) ?? url.host ?? item.content).font(.headline).lineLimit(2)
              if let description = preview?.description {
                Text(description).lineLimit(2).font(.caption)
              }
              Label(url.host ?? item.content, systemImage: "arrow.up.right.square").font(.caption2)
                .lineLimit(1).foregroundStyle(.secondary)
            }
          }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help("open_in_browser")
        Spacer(minLength: 0)
        if loading {
          ProgressView().controlSize(.small)
        } else {
          Button {
            reload += 1
          } label: {
            Image(
              systemName: failed
                ? "exclamationmark.arrow.triangle.2.circlepath"
                : preview == nil && cover == nil ? "eye" : "arrow.clockwise")
          }.iconHint(
            LocalizedStringKey(failed ? "retry_preview" : preview == nil && cover == nil
              ? "preview_online" : "reload_preview"))
        }
      }
    }.padding(9).background(.background.opacity(glass.insetOpacity), in: RoundedRectangle(cornerRadius: 12))
      .sheet(isPresented: $viewingImage) {
        if let cover { RemoteImagePreview(picture: cover) { store.copy(item) } }
      }
      .task(id: "\(reload)-\(automatic)-\(item.content)") {
        guard automatic || requested || reload > 0 else { return }
        loading = true
        failed = false
        defer { if !Task.isCancelled { loading = false } }
        do {
          let result = try await LinkArtworkCache.shared.load(url, metadata: preview, refresh: reload > 0)
          try Task.checkCancellation()
          cover = result.picture
          directImage = result.directImage
          if let value = result.metadata, value != preview,
            store.library.clips.contains(where: { $0.id == item.id && $0.content == item.content })
          {
            store.modify(item) { $0.preview = value }
          }
        } catch { if !Task.isCancelled { failed = true } }
      }
  }

  private func coverImage(_ cover: NetworkPicture) -> some View {
    Image(decorative: cover.thumbnail, scale: 2).resizable().scaledToFit()
      .frame(maxWidth: .infinity).frame(height: 200)
  }

}
