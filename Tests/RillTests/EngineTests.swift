import AVFoundation
import CoreImage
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

// Swift initializes this once, even when several video tests start in parallel.
let movie: URL = {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let generator = Process()
  generator.executableURL = URL(fileURLWithPath: "/bin/bash")
  generator.arguments = [root.appendingPathComponent("Tools/art.sh").path]
  do { try generator.run() } catch { fatalError("Cannot start sample renderer: \(error)") }
  generator.waitUntilExit()
  precondition(generator.terminationStatus == 0, "Sample renderer failed. Check FFmpeg and clang.")
  return root.appendingPathComponent(".build/Examples/Daybreak.mp4")
}()

@Test func exportSelectedVideo() async throws {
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
