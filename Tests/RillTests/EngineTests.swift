import AVFoundation
import CoreImage
import ImageIO
import Testing

@testable import Rill

private func scratch(_ ext: String) -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    .appendingPathExtension(ext)
}
@Test func editingMakesNewPixels() throws {
  let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 60))
  var settings = Adjustments()
  settings.turns = 1
  settings.crop.ratio = 1
  let url = scratch("png")
  defer { try? FileManager.default.removeItem(at: url) }
  try settings.save(image, to: url)
  #expect(CIImage(contentsOf: url)?.extent.size == CGSize(width: 60, height: 60))
}
@Test func trimExistingSound() async throws {
  let source = URL(fileURLWithPath: "/System/Library/Sounds/Glass.aiff")
  let before = try Data(contentsOf: source)
  let out = scratch("m4a")
  defer { try? FileManager.default.removeItem(at: out) }
  var cut = Cut(duration: 0.5)
  cut.moveStart(to: 0.1)
  try Conversion().run(source, to: out, cut: cut)
  let duration = try await AVURLAsset(url: out).load(.duration).seconds
  #expect(abs(duration - 0.4) < 0.06)
  #expect(try Data(contentsOf: source) == before)
}
@Test func cancellationLeavesNoOutput() {
  let conversion = Conversion()
  conversion.cancel()
  let destination = scratch("mp4")
  #expect(throws: CancellationError.self) { try conversion.run(scratch("mp4"), to: destination) }
  #expect(!FileManager.default.fileExists(atPath: destination.path))
}
@Test func failedEncodeLeavesNoOutput() {
  let destination = scratch("mp4")
  #expect(throws: (any Error).self) { try Conversion().run(scratch("mov"), to: destination) }
  #expect(!FileManager.default.fileExists(atPath: destination.path))
}

// Small silent input in a per-test temporary file, never shipped with the app.
func testMovie(container: String = "mp4", codec: String = "libx264") throws -> URL {
  let url = scratch(container)
  let generator = Process()
  generator.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
  generator.arguments = [
    "-v", "error", "-nostdin", "-f", "lavfi", "-i", "color=c=navy:s=160x90:r=24", "-t", "36",
    "-c:v", codec, "-g", "24", url.path,
  ]
  try generator.run()
  generator.waitUntilExit()
  guard generator.terminationStatus == 0 else {
    if FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
    throw Problem("Cannot generate test video")
  }
  return url
}

@Test func exportSelectedVideo() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  var cut = Cut(duration: 36)
  cut.moveStart(to: 8)
  cut.moveEnd(to: 9.25)
  let output = scratch("mp4")
  defer { try? FileManager.default.removeItem(at: output) }
  try Conversion().run(movie, to: output, cut: cut)
  let asset = AVURLAsset(url: output)
  #expect(try await asset.load(.isPlayable))
  #expect(abs(try await asset.load(.duration).seconds - 1.25) < 0.06)
}

@Test @MainActor func actualPlayerSeeksFromPausedAndPlaying() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let player = Playback()
  player.open(movie, autoplay: false)
  defer { player.stop() }
  for _ in 0..<100 where !player.ready && player.failure == nil {
    try await Task.sleep(for: .milliseconds(50))
  }
  try #require(player.ready)
  for _ in 0..<4 { player.jump(5) }
  try await Task.sleep(for: .milliseconds(400))
  #expect(abs(player.av.currentTime().seconds - 20) < 0.05)
  #expect(!player.playing)
  player.toggle()
  player.jump(-5)
  try await Task.sleep(for: .milliseconds(550))
  #expect(player.av.currentTime().seconds > 15 && player.av.currentTime().seconds < 16.5)
  #expect(player.playing)
}

@Test @MainActor func playbackSupportsBothEndsOfSpeedRange() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  #expect(Directive("0.1x") == .rate(0.1))
  #expect(Directive("20×") == .rate(20))
  #expect(Directive("20.1x") == nil && Directive("0.09x") == nil)
  let p = Playback()
  p.open(movie, autoplay: false)
  defer { p.stop() }
  for _ in 0..<100 where !p.ready { try await Task.sleep(for: .milliseconds(50)) }
  try #require(p.ready)
  p.speed = 0.1
  p.play()
  try await Task.sleep(for: .milliseconds(800))
  let slow = p.av.currentTime().seconds
  #expect(slow > 0.02 && slow < 0.23)
  p.speed = 20
  try await Task.sleep(for: .milliseconds(450))
  let fast = p.av.currentTime().seconds - slow
  #expect(fast > 6 && fast < 15)
}

@Test @MainActor func interruptedClipResumesInAnotherPlayer() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let suite = "rill-test-" + UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let first = Playback()
  first.history = ResumeHistory(defaults: defaults)
  first.open(movie, autoplay: false)
  for _ in 0..<100 where !first.ready { try await Task.sleep(for: .milliseconds(50)) }
  try #require(first.ready)
  first.seek(13.25)
  first.stop()
  let next = Playback()
  next.history = ResumeHistory(defaults: defaults)
  next.open(movie, autoplay: false)
  defer { next.stop() }
  for _ in 0..<100 where !next.ready { try await Task.sleep(for: .milliseconds(50)) }
  try #require(next.ready)
  #expect(abs(next.av.currentTime().seconds - 13.25) < 0.05)
  next.trimming = true
  next.seek(21)
  next.stop()
  let key = try #require(ResumeHistory.key(for: movie))
  #expect(next.history?.position(for: key, duration: 36) == 13.25)
}
@Test func clearingHistoryAndFinishingBothResetProgress() throws {
  let suite = "rill-test-" + UUID().uuidString
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let history = ResumeHistory(defaults: defaults)
  history.save(14, for: "A", duration: 30)
  history.save(9, for: "B", duration: 30)
  history.save(30, for: "A", duration: 30)
  #expect(history.position(for: "A", duration: 30) == nil)
  #expect(history.position(for: "B", duration: 30) == 9)
  history.clear()
  #expect(history.position(for: "B", duration: 30) == nil)
}

@Test @MainActor func scrubbingOnlyUpdatesTimelineAndLandsPrecisely() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let player = Playback()
  player.open(movie, autoplay: false)
  defer { player.stop() }
  for _ in 0..<100 where !player.ready { try await Task.sleep(for: .milliseconds(50)) }
  try #require(player.ready)
  var redraws = 0
  let watch = player.objectWillChange.sink { redraws += 1 }
  for index in 1...200 { player.seek(Double(index) / 10, interactive: true) }
  player.seek(20)
  #expect(player.position == 20)
  #expect(redraws == 0)
  withExtendedLifetime(watch) {}
  try await Task.sleep(for: .milliseconds(500))
  #expect(abs(player.av.currentTime().seconds - 20) < 0.01)
  #expect(!player.playing)
}

@Test @MainActor func previewFollowsLatestRequestAndReusesRecentFrames() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let frames = FramePreview(asset: AVURLAsset(url: movie))
  for index in 1...48 { frames.request(index) }
  for _ in 0..<100 where frames.displayed != 48 { try await Task.sleep(for: .milliseconds(20)) }
  let last = try #require(frames.image)
  #expect(frames.displayed == 48)
  frames.request(3)
  frames.request(48)
  #expect(frames.image === last)
  frames.cancel()
  #expect(frames.image == nil)
}

@Test(arguments: ["libx264", "ffv1"])
func preparingMovieCopiesCompatibleVideoAndConvertsOtherCodecs(codec: String) async throws {
  let movie = try testMovie(container: "mkv", codec: codec)
  let output = scratch("mp4")
  defer {
    try? FileManager.default.removeItem(at: movie)
    try? FileManager.default.removeItem(at: output)
  }
  let copied = try Conversion().prepareVideo(movie, to: output)
  #expect(copied == (codec == "libx264"))
  let asset = AVURLAsset(url: output)
  #expect(try await asset.load(.isPlayable))
  #expect(abs(try await asset.load(.duration).seconds - 36) < 0.1)
}

@Test @MainActor func largePhotoEditsUseLatestSettingsAndExportOriginalPixels() async throws {
  let file = scratch("jpg")
  let output = scratch("png")
  defer {
    try? FileManager.default.removeItem(at: file)
    try? FileManager.default.removeItem(at: output)
  }
  let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 4800, height: 1200))
  try Adjustments().save(image, to: file)
  let s = Workspace()
  s.select(file)
  defer { s.home() }
  for _ in 0..<150 where s.preview == nil { try await Task.sleep(for: .milliseconds(20)) }
  let initial = try #require(s.preview)
  #expect(initial.width == 2048)
  for i in 0...100 { s.adjustments.brightness = Double(i) / 200 }
  s.adjustments.turns = 1
  for _ in 0..<150 where s.preview?.height != 2048 { try await Task.sleep(for: .milliseconds(20)) }
  #expect(s.preview?.width == 512)
  s.write(to: output)
  for _ in 0..<200 where s.job != nil { try await Task.sleep(for: .milliseconds(20)) }
  #expect(CIImage(contentsOf: output)?.extent.size == CGSize(width: 1200, height: 4800))
  s.zoom = 3
  for _ in 0..<200 where s.preview?.height != 4096 { try await Task.sleep(for: .milliseconds(20)) }
  #expect(s.preview?.height == 4096)
}

@Test @MainActor func interruptedScrubCannotFreezeClockWhenPlaybackRestarts() async throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let p = Playback()
  p.open(movie, autoplay: false)
  defer { p.stop() }
  for _ in 0..<100 where !p.ready { try await Task.sleep(for: .milliseconds(50)) }
  try #require(p.ready)
  p.seek(12, interactive: true)
  try await Task.sleep(for: .milliseconds(200))
  p.play()
  try await Task.sleep(for: .milliseconds(550))
  #expect(p.position > 12.15)
}

@Test func rotatedImageMetadataMatchesPreviewAndExport() throws {
  let file = scratch("jpg")
  defer { try? FileManager.default.removeItem(at: file) }
  let target = try #require(
    CGImageDestinationCreateWithURL(file as CFURL, "public.jpeg" as CFString, 1, nil))
  let source = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 60))
  let bitmap = try #require(Adjustments().preview(source))
  CGImageDestinationAddImage(target, bitmap, [kCGImagePropertyOrientation: 6] as CFDictionary)
  try #require(CGImageDestinationFinalize(target))
  let photo = try #require(Photo(file, limit: 2048))
  #expect(photo.size == CGSize(width: 60, height: 100))
  #expect(photo.raster.width == 60)
  #expect(photo.original.extent.size == photo.size)
}
