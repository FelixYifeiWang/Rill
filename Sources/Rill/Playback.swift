import AVKit
import SwiftUI

// Only the timeline needs to redraw as media time advances.
@MainActor
final class Playhead: ObservableObject {
  @Published var seconds = 0.0
}

@MainActor
final class Playback: NSObject, ObservableObject,
  @preconcurrency AVPictureInPictureControllerDelegate
{
  private var engine: AVPlayer?
  var av: AVPlayer {
    if let engine { return engine }
    let player = AVPlayer()
    player.volume = volume
    player.isMuted = muted
    player.defaultRate = speed
    player.actionAtItemEnd = .pause
    rate = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        guard let self else { return }
        let active = self.av.timeControlStatus != .paused
        if active != self.playing { self.playing = active }
      }
    }
    engine = player
    return player
  }
  private(set) lazy var layer: AVPlayerLayer = {
    let layer = AVPlayerLayer(player: av)
    if AVPictureInPictureController.isPictureInPictureSupported() {
      pip = AVPictureInPictureController(playerLayer: layer)
      pip?.delegate = self
    }
    return layer
  }()
  private var pip: AVPictureInPictureController?
  private var status: NSKeyValueObservation?
  private var rate: NSKeyValueObservation?
  private var ticker: Any?
  private var didFinish: NSObjectProtocol?
  private var converting: Conversion?
  private var temporary: URL?
  private var generation = UUID()
  private var seeker = Seeker()
  private var seeking = false
  var history: ResumeHistory?
  var resumed: ((Double) -> Void)?
  private var fileID: String?
  private var checkpointTime = 0.0
  private func remember() {
    guard ready, !trimming, let fileID, let history else { return }
    history.save(position, for: fileID, duration: cut.duration)
    checkpointTime = ProcessInfo.processInfo.systemUptime
  }
  var advance: (() -> Void)?
  var report: ((String) -> Void)?
  @Published var ready = false
  @Published var failure: String?
  @Published var busy = ""
  @Published var playing = false
  let playhead = Playhead()
  var position: Double {
    get { playhead.seconds }
    set { if newValue != playhead.seconds { playhead.seconds = newValue } }
  }
  var controlsHidden = false {
    didSet { if oldValue != controlsHidden { updateTicker() } }
  }
  private var interactiveSeek = false
  @Published var cut = Cut(duration: 0)
  @Published var trimming = false
  @Published var looping = false
  @Published var speed: Float = 1 {
    didSet {
      engine?.defaultRate = speed
      updateTicker()
      if playing { av.rate = speed }
    }
  }
  @Published var volume: Float = 0.8 {
    didSet {
      engine?.volume = volume
      if muted { muted = false }
    }
  }
  @Published var muted = false { didSet { engine?.isMuted = muted } }
  @Published var floating = false
  @Published var subtitles: AVMediaSelectionGroup?
  @Published var languages: AVMediaSelectionGroup?
  @Published var cover: NSImage?
  var range: ClosedRange<Double> { trimming ? cut.start...cut.end : 0...cut.duration }

  weak var mainWindow: NSWindow?
  private var automaticPanel: FloatingPlayer?
  func automaticPiP(_ start: Bool) {
    if start {
      guard ready, playing, !floating, let screen = mainWindow?.screen ?? NSScreen.main else {
        return
      }
      let panel = FloatingPlayer(player: self, screen: screen)
      automaticPanel = panel
      floating = true
      panel.orderFrontRegardless()
    } else if let panel = automaticPanel {
      automaticPanel = nil
      panel.orderOut(nil)
      panel.contentView = nil
      panel.close()
      floating = false
    }
  }
  func restoreWindow() {
    automaticPiP(false)
    NSApp.activate(ignoringOtherApps: true)
    mainWindow?.makeKeyAndOrderFront(nil)
  }
  func togglePiP() {
    if automaticPanel != nil {
      restoreWindow()
      return
    }
    if floating {
      pip?.stopPictureInPicture()
      return
    }
    guard let pip, pip.isPictureInPicturePossible else {
      report?(
        "Picture in Picture isn’t available for this video yet. Start playback and try again.")
      return
    }
    pip.startPictureInPicture()
  }
  func pictureInPictureControllerDidStartPictureInPicture(
    _ controller: AVPictureInPictureController
  ) { floating = true }
  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController)
  { floating = false }
  func pictureInPictureController(
    _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
  ) { report?(error.localizedDescription) }
  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.mainWindow?.makeKeyAndOrderFront(nil)
    completionHandler(true)
  }
  func stop() {
    syncClock()
    remember()
    fileID = nil
    generation = UUID()
    automaticPiP(false)
    if floating { pip?.stopPictureInPicture() }
    converting?.cancel()
    converting = nil
    status = nil
    if let ticker {
      av.removeTimeObserver(ticker)
      self.ticker = nil
    }
    if let didFinish {
      NotificationCenter.default.removeObserver(didFinish)
      self.didFinish = nil
    }
    engine?.pause()
    engine?.replaceCurrentItem(with: nil)
    if let temporary {
      Self.clean(temporary)
      self.temporary = nil
    }
    ready = false
    failure = nil
    busy = ""
    playing = false
    position = 0
    cover = nil
    subtitles = nil
    languages = nil
    cut = Cut(duration: 0)
    trimming = false
    seeking = false
    seeker = Seeker()
    interactiveSeek = false
  }
  static func clean(_ url: URL) {
    do { try FileManager.default.removeItem(at: url) } catch {
      NSLog("Rill: %@", error.localizedDescription)
    }
  }
  func open(_ url: URL, autoplay: Bool = true) {
    stop()
    if !url.isFileURL {
      guard url.scheme?.lowercased() == "https" else {
        failure = "Use an HTTPS media link."
        return
      }
      busy = "Connecting…"
      load(url, autoplay: autoplay)
      return
    }
    if history != nil { fileID = ResumeHistory.key(for: url) }
    busy = "Opening…"
    if [
      "mkv", "webm", "avi", "wmv", "flv", "opus", "ogg", "ogv", "wma", "mts", "ts", "m2ts", "mpg",
      "mpeg",
    ].contains(url.pathExtension.lowercased()) {
      convert(url, autoplay: autoplay)
    } else {
      load(url, autoplay: autoplay)
    }
  }
  private func convert(_ url: URL, autoplay: Bool, allowCopy: Bool = true) {
    status = nil
    av.replaceCurrentItem(with: nil)
    if let temporary {
      Self.clean(temporary)
      self.temporary = nil
    }
    busy = "Preparing a compatible copy…"
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(Kind(url) == .audio ? "m4a" : "mp4")
    let job = Conversion()
    converting = job
    Task {
      do {
        let copied = try await Task.detached {
          if allowCopy && Kind(url) == .video { return try job.prepareVideo(url, to: temp) }
          try job.run(url, to: temp)
          return false
        }.value
        guard converting === job else {
          Self.clean(temp)
          return
        }
        converting = nil
        temporary = temp
        load(temp, autoplay: autoplay, retry: copied ? url : nil)
      } catch {
        if converting === job {
          failure = error.localizedDescription
          busy = ""
          converting = nil
        }
      }
    }
  }
  private func load(_ url: URL, autoplay: Bool, retry: URL? = nil) {
    let item = AVPlayerItem(url: url)
    status = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
      Task { @MainActor in
        guard let self, self.av.currentItem === item, !self.ready else { return }
        if item.status == .failed {
          if !url.isFileURL {
            self.failure =
              "Unable to play this stream. Try a direct media link or open it in your browser."
            self.busy = ""
          } else if let retry {
            self.convert(retry, autoplay: autoplay, allowCopy: false)
          } else if self.temporary == nil {
            self.convert(url, autoplay: autoplay)
          } else {
            self.failure = item.error?.localizedDescription ?? "Unable to play this file."
            self.busy = ""
          }
        } else if item.status == .readyToPlay {
          self.prepare(item, autoplay: autoplay)
        }
      }
    }
    av.replaceCurrentItem(with: item)
  }
  private func prepare(_ item: AVPlayerItem, autoplay: Bool) {
    status = nil
    Task { [self] in
      let duration = try? await item.asset.load(.duration).seconds
      guard av.currentItem === item else { return }
      guard let duration, duration.isFinite, duration > 0 else {
        failure =
          (item.asset as? AVURLAsset)?.url.isFileURL == false
          ? "This stream has no fixed duration. Try a video on demand."
          : "The file has no playable duration."
        busy = ""
        return
      }
      if let fileID, let point = history?.position(for: fileID, duration: duration) {
        let success = await av.seek(
          to: CMTime(seconds: point, preferredTimescale: 60000), toleranceBefore: .zero,
          toleranceAfter: .zero)
        guard av.currentItem === item else { return }
        if success {
          position = point
          resumed?(point)
        }
      }
      checkpointTime = ProcessInfo.processInfo.systemUptime
      cut = Cut(duration: duration)
      ready = true
      busy = ""
      updateTicker()
      didFinish = NotificationCenter.default.addObserver(
        forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.finish() }
      }
      if autoplay { play() }
      let subs = try? await item.asset.loadMediaSelectionGroup(for: .legible)
      let audio = try? await item.asset.loadMediaSelectionGroup(for: .audible)
      guard av.currentItem === item else { return }
      subtitles = subs
      languages = audio
      if let metadata = try? await item.asset.load(.commonMetadata),
        let art = AVMetadataItem.metadataItems(
          from: metadata, filteredByIdentifier: .commonIdentifierArtwork
        ).first, let data = try? await art.load(.dataValue), av.currentItem === item
      {
        cover = NSImage(data: data)
      }
    }
  }
  private func updateTicker() {
    guard ready else { return }
    if let ticker { av.removeTimeObserver(ticker) }
    // AVPlayer intervals are in media time. Keep the UI cadence independent of speed.
    let interval = Double(speed) / (controlsHidden ? 2 : 30)
    ticker = av.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: interval, preferredTimescale: 60000), queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    syncClock()
  }
  private func syncClock() {
    guard ready, !seeking, playing else { return }
    let time = av.currentTime().seconds
    if time.isFinite { position = time }
  }
  private func tick() {
    guard ready, !seeking, !interactiveSeek else { return }
    let t = av.currentTime().seconds
    guard t.isFinite else { return }
    position = t
    if playing && !trimming && history != nil
      && ProcessInfo.processInfo.systemUptime - checkpointTime >= 5
    {
      remember()
    }
    if trimming && playing && t >= cut.end && cut.end < cut.duration { finish() }
  }
  private func finish() {
    if seeking { return }
    if looping {
      seek(range.lowerBound)
      play()
    } else {
      av.pause()
      playing = false
      position = range.upperBound
      if !trimming {
        remember()
        advance?()
      }
    }
  }
  func play() {
    guard ready else { return }
    if position >= range.upperBound - 0.001 || position < range.lowerBound {
      seek(range.lowerBound)
    } else if interactiveSeek {
      seek(position)
    }
    if (av.currentItem?.asset as? AVURLAsset)?.url.isFileURL == false {
      av.play()
    } else {
      av.playImmediately(atRate: speed)
    }
    playing = true
  }
  func pause() {
    engine?.pause()
    syncClock()
    remember()
    if playing { playing = false }
  }
  func toggle() { if playing { pause() } else { play() } }
  func jump(_ delta: Double) {
    guard ready else { return }
    syncClock()
    seeker.jump(delta, from: position, within: range)
    seek(seeker.pending ?? position)
  }
  func seek(_ target: Double, interactive: Bool = false) {
    guard ready else { return }
    position = max(range.lowerBound, min(range.upperBound, target))
    interactiveSeek = interactive
    seeker.pending = position
    if !seeking { chase() }
  }
  private func chase() {
    guard let target = seeker.pending else { return }
    seeking = true
    let token = generation
    let relaxed = interactiveSeek
    let slack = relaxed ? CMTime(value: 1, timescale: 10) : .zero
    av.seek(
      to: CMTime(seconds: target, preferredTimescale: 60000), toleranceBefore: slack,
      toleranceAfter: slack
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.generation == token else { return }
        if self.seeker.pending != target || self.interactiveSeek != relaxed {
          self.chase()
          return
        }
        self.seeking = false
        self.seeker.pending = nil
        if !relaxed && target == self.range.upperBound { self.pause() }
        self.position = target
      }
    }
  }
  func step(_ count: Int) {
    pause()
    av.currentItem?.step(byCount: count)
  }
  func select(_ option: AVMediaSelectionOption?, in group: AVMediaSelectionGroup) {
    av.currentItem?.select(option, in: group)
    objectWillChange.send()
  }
}

struct MovieLayer: NSViewRepresentable {
  let player: Playback
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    view.layer = player.layer
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}
