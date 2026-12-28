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
  @Published var enteringLink = false
  @Published var query = ""
  @Published var row = 0
  @Published var palette = false {
    didSet {
      enteringLink = false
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
  @Published var photo: Photo?
  @Published var preview: CGImage?
  @Published var adjustments = Adjustments() { didSet { if adjustments != oldValue { refresh() } } }
  @Published var zoom = 1.0 {
    didSet { if zoom > 1 && oldValue == 1 { requestDetail() } }
  }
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
  var hoveringTransport = false { didSet { if oldValue != hoveringTransport { wake() } } }
  var hoveringHeader = false { didSet { if oldValue != hoveringHeader { wake() } } }
  var pointerDown = false { didSet { if oldValue != pointerDown { wake() } } }
  private var cursorSuppressed = false
  private var hideHUD: Task<Void, Never>?
  private var hideChrome: Task<Void, Never>?
  private var drawing: Task<Void, Never>?
  private var scan: Task<Void, Never>?
  private var loading: Task<Void, Never>?
  var kind: Kind? {
    online ? (current.flatMap(Kind.init) == .audio ? .audio : .video) : current.flatMap(Kind.init)
  }
  var index: Int { current.flatMap { files.firstIndex(of: $0) } ?? 0 }
  var canEdit: Bool { !online && (kind == .image ? preview != nil : player.ready) }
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
  private var canHideControls: Bool {
    immersive && player.playing && !menuTracking && !palette && !shortcuts && issue == nil
      && !hoveringHeader && !hoveringTransport && !pointerDown
  }
  var controlsHidden: Bool { idle && canHideControls }
  var wantsHiddenCursor: Bool { full && controlsHidden }

  // NSCursor is app-wide. Only the active video window may suppress it.
  func updateCursor() {
    guard wantsHiddenCursor, let window, window.isKeyWindow, window.isOnActiveSpace,
      NSApp.isActive, window.attachedSheet == nil, NSApp.modalWindow == nil,
      window.frame.contains(NSEvent.mouseLocation)
    else {
      restoreCursor()
      return
    }
    if !cursorSuppressed {
      NSCursor.setHiddenUntilMouseMoves(true)
      cursorSuppressed = true
    }
  }

  func restoreCursor() {
    guard cursorSuppressed else { return }
    NSCursor.setHiddenUntilMouseMoves(false)
    cursorSuppressed = false
  }

  private func cancelHide() {
    hideChrome?.cancel()
    hideChrome = nil
  }

  func playbackChanged() {
    cancelHide()
    if full && canHideControls {
      if !idle { idle = true }
      updateCursor()
    } else {
      wake()
    }
  }

  private var hideAt = ContinuousClock.now
  func wake() {
    restoreCursor()
    if idle { idle = false }
    guard canHideControls else {
      cancelHide()
      return
    }
    hideAt = .now + (full ? .milliseconds(250) : .milliseconds(2400))
    guard hideChrome == nil else { return }
    hideChrome = Task {
      while hideAt > .now {
        do { try await Task.sleep(until: hideAt, clock: .continuous) } catch { return }
      }
      guard !Task.isCancelled else { return }
      hideChrome = nil
      if canHideControls {
        idle = true
        updateCursor()
      }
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
    if add && current != nil && !online {
      let known = Set(files)
      files += urls.filter { !known.contains($0) }
      sidebar = true
    } else {
      files = urls
      sidebar = urls.count > 1 && !full
      select(first)
    }
  }
  func home() {
    restoreCursor()
    palette = false
    saved = nil
    scan?.cancel()
    loading?.cancel()
    upgrading = false
    drawing?.cancel()
    drawing = nil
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
    restoreCursor()
    loading?.cancel()
    upgrading = false
    drawing?.cancel()
    drawing = nil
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
    if window != nil {
      NSDocumentController.shared.noteNewRecentDocumentURL(url)
      recent = NSDocumentController.shared.recentDocumentURLs
    }
    if kind == .image {
      player.stop()
      player.busy = "Opening…"
      let limit = displayLimit
      loading = Task {
        let image = await Task.detached {
          Photo(url, limit: limit)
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
  private var displayLimit: Int {
    guard let window else { return 2048 }
    let frame = window.contentLayoutRect
    return max(frame.width, frame.height) * window.backingScaleFactor > 2048 ? 4096 : 2048
  }

  private var upgrading = false
  func requestDetail() {
    guard let current, let photo, photo.limit < 4096, !upgrading,
      max(photo.size.width, photo.size.height) > 2048
    else { return }
    upgrading = true
    loading = Task {
      let detailed = await Task.detached { Photo(current, limit: 4096) }.value
      guard !Task.isCancelled else { return }
      upgrading = false
      if let detailed {
        self.photo = detailed
        refresh()
      }
    }
  }

  private func refresh() {
    guard photo != nil, drawing == nil else { return }
    // Render the newest slider state at each opportunity. Never queue a backlog
    // of intermediate frames, or wait for the user to stop moving the slider.
    drawing = Task {
      defer { if !Task.isCancelled { drawing = nil } }
      while !Task.isCancelled, let input = photo {
        let settings = adjustments
        let bitmap = await Task.detached { input.preview(settings) }.value
        guard !Task.isCancelled else { return }
        guard input.raster === photo?.raster else { continue }
        if let bitmap { preview = bitmap }
        player.busy = ""
        if settings == adjustments {
          if bitmap == nil { player.failure = "The image couldn’t be rendered." }
          return
        }
      }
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
  func mark(start: Bool, at time: Double? = nil, interactive: Bool = false) {
    if player.playing { player.pause() }
    let t = time ?? player.position
    if start {
      player.cut.moveStart(to: t)
      player.seek(player.cut.start, interactive: interactive)
    } else {
      player.cut.moveEnd(to: t)
      player.seek(player.cut.end, interactive: interactive)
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
    guard let current, current.isFileURL else { return }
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
            try settings.save(original.original, to: dest)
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
