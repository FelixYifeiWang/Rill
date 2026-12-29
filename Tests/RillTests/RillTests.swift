import Foundation
import Testing

@testable import Rill

@Test func formatsIgnoreCase() {
  #expect(
    ["a.MkV", "b.FLAC", "c.heic", "d.txt"].map { Kind(URL(fileURLWithPath: $0)) } == [
      .video, .audio, .image, nil,
    ])
}
@Test func folderIsNaturallySortedAndDeduplicated() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  for file in ["x10.mp4", "x2.mov", "x.txt", ".hidden.jpg"] {
    try Data().write(to: root.appendingPathComponent(file))
  }
  #expect(
    try Queue.files([root, root.appendingPathComponent("x2.mov")]).map(\.lastPathComponent) == [
      "x2.mov", "x10.mp4",
    ])
}
@Test func shortClipDoesNotInvert() {
  var cut = Cut(duration: 0.05)
  cut.moveStart(to: 4)
  cut.moveEnd(to: -10)
  #expect(cut.start == 0 && cut.end == 0.05)
}
@Test func clampHandles() {
  var cut = Cut(duration: 5)
  cut.moveStart(to: 2)
  cut.moveEnd(to: 1)
  #expect(cut.end == 2.1)
}
@Test func cropStaysInside() {
  let crop = Crop(ratio: 1, scale: 0.5, x: 1, y: 0)
  #expect(
    crop.rect(in: CGSize(width: 400, height: 200)) == CGRect(x: 300, y: 0, width: 100, height: 100))
}
@Test func timeIncludesHours() { #expect(stamp(3661.2) == "1:01:01") }
@Test func neverReplace() throws {
  #expect(throws: (any Error).self) { try Output.check(URL(fileURLWithPath: #filePath)) }
}
@Test func rapidKeysAccumulateEvenBeforeFirstSeekCompletes() {
  var seeker = Seeker()
  for _ in 0..<4 { seeker.jump(5, from: 2, within: 0...60) }
  #expect(seeker.pending == 22)
}
@Test func seekClampsAndReverses() {
  var seeker = Seeker()
  seeker.jump(30, from: 9, within: 3...15)
  seeker.jump(-5, from: 9, within: 3...15)
  #expect(seeker.pending == 10)
}
@Test @MainActor func shortcutStepsRespectModifiers() {
  #expect(Workspace.interval(shift: false, option: false) == 5)
  #expect(Workspace.interval(shift: true, option: false) == 30)
  #expect(Workspace.interval(shift: false, option: true) == 1)
}
@Test @MainActor func queueCanReturnHomeWithoutDeletingFiles() throws {
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let space = Workspace()
  space.accept([movie, movie], add: false)
  #expect(space.files == [movie.standardizedFileURL])
  space.home()
  #expect(space.current == nil && FileManager.default.fileExists(atPath: movie.path))
}

@Test func commandTimeUnderstandsHoursAndFractions() {
  #expect(Directive("1:03:10.5") == .go(3790.5))
}
@Test func commandAcceptsTrimRange() {
  #expect(Directive("trim 0:08 - 0:12") == .trim(8, 12))
}
@Test func commandRejectsBadRangesAndRate() {
  #expect(["9:73", "trim 2-1", "0x", "inf", "100x"].allSatisfy { Directive($0) == nil })
}
@Test func commandSpeedAndRelativeJump() {
  #expect(Directive("1.25x") == .rate(1.25) && Directive("-15") == .jump(-15))
}
@Test func awayPipIsReversibleButManualPipPersists() {
  var state = SpaceHandoff()
  #expect(state.update(away: true, playing: true, floating: false) == .start)
  #expect(state.update(away: false, playing: true, floating: true) == .stop)
  #expect(state.update(away: true, playing: true, floating: true) == .none)
  #expect(state.update(away: false, playing: true, floating: true) == .none)
}
@Test func switchingDesktopsWhilePausedDoesNotStartPip() {
  var state = SpaceHandoff()
  #expect(state.update(away: true, playing: false, floating: false) == .none)
}

@Test @MainActor func menuTrackingKeepsVideoControlsVisible() {
  let s = Workspace()
  s.idle = true
  s.menuTracking = true
  #expect(!s.idle)
}

@Test func automaticWindowIsLargerAndInsetOnLaptop() {
  let screen = CGRect(x: 0, y: 50, width: 1470, height: 840)
  let rect = FloatingLayout.frame(video: CGSize(width: 1920, height: 1080), screen: screen)
  #expect(rect.width == 735 && rect.maxX == 1450 && rect.minY == 70)
  #expect(abs(rect.width / rect.height - CGFloat(16.0 / 9)) < 0.01)
}
@Test func portraitPanelFitsOnSecondaryDisplay() {
  let screen = CGRect(x: -1024, y: 25, width: 1024, height: 690)
  let rect = FloatingLayout.frame(video: CGSize(width: 720, height: 1280), screen: screen)
  #expect(screen.contains(rect) && abs(rect.height - 483) < 0.01)
  #expect(abs(rect.width / rect.height - CGFloat(9.0 / 16)) < 0.01)
}

@Test @MainActor func commandPaletteHasNoDemoActions() {
  #expect(Workspace().commands("sample").isEmpty)
}
