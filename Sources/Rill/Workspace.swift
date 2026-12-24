import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Workspace: ObservableObject {
  let player = Playback()
  weak var window: NSWindow?
  @Published var files: [URL] = []
  @Published var current: URL?
  @Published var sidebar = false
  @Published var editing = false
  @Published var shortcuts = false
  @Published var query = ""
  @Published var row = 0
  @Published var palette = false {
    didSet {
      query = ""
      row = 0
      wake()
    }
  }
  @Published var autoPip = !UserDefaults.standard.bool(forKey: "disableAutoPip") {
    didSet { UserDefaults.standard.set(!autoPip, forKey: "disableAutoPip") }
  }
  var handoff = SpaceHandoff()
  func spaceChanged() {
    let away = full && autoPip && kind == .video && !editing && window?.isOnActiveSpace == false
    switch handoff.update(away: away, playing: player.playing, floating: player.floating) {
    case .start: player.automaticPiP(true)
    case .stop: player.automaticPiP(false)
    case .none: break
    }
  }
  @Published var issue: String?
  @Published var photo: CIImage?
  @Published var preview: CGImage?
  @Published var adjustments = Adjustments() { didSet { refresh() } }
  @Published var zoom = 1.0
  @Published var silent = false
  @Published var gain = 0.0
  @Published var format = ""
  @Published var job: Conversion?
  @Published var saved: URL?
  @Published var hud = ""
  @Published var recent: [URL] = []
  @Published var full = false
  @Published var idle = false
  var menuTracking = false { didSet { wake() } }
  private var hideHUD: Task<Void, Never>?
  private var hideChrome: Task<Void, Never>?
  private var drawing: Task<Void, Never>?
  private var scan: Task<Void, Never>?
  private var loading: Task<Void, Never>?
  var kind: Kind? { current.flatMap(Kind.init) }
  var index: Int { current.flatMap { files.firstIndex(of: $0) } ?? 0 }
  var canEdit: Bool { kind == .image ? preview != nil : player.ready }
  var formats: [String] {
    kind == .image ? ["png", "jpg"] : kind == .audio ? ["m4a", "wav"] : ["mp4", "m4a"]
  }
  var immersive: Bool {
    !editing && !sidebar && kind == .video && !player.floating && player.ready
  }

  init() {
    player.resumed = { [weak self] time in self?.show("Resumed at " + stamp(time)) }
    player.advance = { [weak self] in self?.move(1) }
    player.report = { [weak self] error in self?.issue = error }
  }
  static func interval(shift: Bool, option: Bool) -> Double { option ? 1 : shift ? 30 : 5 }
  func show(_ message: String) {
    hud = message
    hideHUD?.cancel()
    hideHUD = Task {
      try? await Task.sleep(for: .milliseconds(850))
      if !Task.isCancelled { hud = "" }
    }
  }
  func wake() {
    if idle { idle = false }
    hideChrome?.cancel()
    guard immersive && !menuTracking else { return }
    hideChrome = Task {
      try? await Task.sleep(for: .seconds(2.4))
      if !Task.isCancelled && player.playing { idle = true }
    }
  }
  func openPanel(folder: Bool = false, add: Bool = false) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = folder
    panel.canChooseFiles = !folder
    panel.allowsMultipleSelection = true
    panel.prompt = add ? "Add" : "Open"
    if !folder {
      panel.allowedContentTypes = Kind.groups.values.flatMap { $0 }.compactMap {
        UTType(filenameExtension: $0)
      }
    }
    if panel.runModal() == .OK { open(panel.urls, add: add) }
  }
  func open(_ urls: [URL], add: Bool = false) {
    scan?.cancel()
    scan = Task {
      do {
        let picked = try await Task.detached { try Queue.files(urls) }.value
        if !Task.isCancelled { accept(picked, add: add) }
      } catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }
  }
  func accept(_ incoming: [URL], add: Bool) {
    var seen = Set<URL>()
    let urls = incoming.filter { seen.insert($0).inserted }
    guard let first = urls.first else { return }
    if add && current != nil {
      let known = Set(files)
      files += urls.filter { !known.contains($0) }
      sidebar = true
    } else {
      files = urls
      sidebar =
        urls.count > 1 && !full
        && !first.path.hasPrefix(Bundle.main.bundlePath + "/Contents/Resources/")
      select(first)
    }
  }
  func sample() {
    guard let url = Bundle.main.url(forResource: "Daybreak", withExtension: "mp4"),
      let image = Bundle.main.url(forResource: "Blue Hour", withExtension: "jpg")
    else {
      issue = "The sample files are missing."
      return
    }
    accept([url, image], add: false)
  }
  func home() {
    palette = false
    saved = nil
    scan?.cancel()
    loading?.cancel()
    drawing?.cancel()
    player.stop()
    current = nil
    sidebar = false
    files = []
    editing = false
    photo = nil
    preview = nil
    hud = ""
    idle = false
    window?.title = "Rill"
  }
  func select(_ url: URL) {
    loading?.cancel()
    drawing?.cancel()
    palette = false
    handoff = SpaceHandoff()
    current = url
    editing = false
    idle = false
    hud = ""
    saved = nil
    window?.title = url.lastPathComponent + " — Rill"
    photo = nil
    preview = nil
    adjustments = Adjustments()
    zoom = 1
    silent = false
    gain = 0
    format = formats[0]
    if window != nil && url.deletingLastPathComponent() != Bundle.main.resourceURL {
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
      recent = NSDocumentController.shared.recentDocumentURLs
    }
    if kind == .image {
      player.stop()
      player.busy = "Opening…"
      loading = Task {
        let image = await Task.detached {
          CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
        }.value
        guard !Task.isCancelled else { return }
        if let image {
          photo = image
          refresh()
        } else {
          player.failure = "Unable to decode this image."
          player.busy = ""
        }
      }
    } else {
      player.open(url)
    }
  }
  func refresh() {
    drawing?.cancel()
    guard let photo else { return }
    let settings = adjustments
    drawing = Task {
      try? await Task.sleep(for: .milliseconds(18))
      if Task.isCancelled { return }
      let bitmap = await Task.detached { settings.preview(photo) }.value
      if Task.isCancelled { return }
      preview = bitmap
      player.busy = ""
      if bitmap == nil { player.failure = "The image couldn’t be rendered." }
    }
  }
  func move(_ count: Int) {
    let i = index + count
    if files.indices.contains(i) { select(files[i]) }
  }
  func remove(_ url: URL) {
    let old = index
    files.removeAll { $0 == url }
    if files.isEmpty { home() } else if current == url { select(files[min(old, files.count - 1)]) }
  }
  func reset() {
    adjustments = Adjustments()
    silent = false
    gain = 0
    player.cut = Cut(duration: player.cut.duration)
  }
  func edit(_ value: Bool) {
    guard canEdit else { return }
    editing = value
    zoom = 1
    player.pause()
    player.trimming = editing && kind != .image
    if editing { sidebar = false } else { reset() }
    wake()
  }
  func mark(start: Bool, at time: Double? = nil) {
    let t = time ?? player.position
    player.pause()
    if start {
      player.cut.moveStart(to: t)
      player.seek(player.cut.start)
    } else {
      player.cut.moveEnd(to: t)
      player.seek(player.cut.end)
    }
  }
  func jump(_ delta: Double) {
    if kind == .image {
      move(delta > 0 ? 1 : -1)
      return
    }
    guard player.ready else { return }
    player.jump(delta)
    show((delta > 0 ? "+" : "−") + "\(Int(abs(delta)))s    " + stamp(player.position))
  }
  func export() {
    guard let current, job == nil, canEdit else { return }
    player.pause()
    let panel = NSSavePanel()
    panel.title = "Export a Copy"
    panel.allowedContentTypes = [UTType(filenameExtension: format) ?? .data]
    panel.nameFieldStringValue =
      current.deletingPathExtension().lastPathComponent + " – Edited." + format
    panel.directoryURL =
      FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    panel.prompt = "Export"
    guard panel.runModal() == .OK, let dest = panel.url else { return }
    write(to: dest)
  }
  func write(to dest: URL) {
    guard let current else { return }
    let conversion = Conversion()
    let settings = adjustments
    let original = photo
    let cut = player.cut
    let mute = silent && format == "mp4"
    let adjustment = gain
    job = conversion
    Task {
      defer { job = nil }
      do {
        try await Task.detached {
          if let original {
            try settings.save(original, to: dest)
          } else {
            try conversion.run(current, to: dest, cut: cut, silent: mute, gain: adjustment)
          }
        }.value
        saved = dest
      } catch is CancellationError { show("Export canceled") } catch {
        issue = error.localizedDescription
      }
    }
  }
}
