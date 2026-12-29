import AppKit
import SwiftUI
import Testing

@testable import Rill

@Test func playBarStartsCenteredAtTheBottomAndResets() {
  let layout = BarLayout(
    area: CGSize(width: 1080, height: 640),
    bar: CGSize(width: 660, height: 80), top: 60)
  #expect(layout.origin(.init(x: 0.5, y: 1)) == CGPoint(x: 210, y: 539))
  #expect(layout.origin(layout.placement(CGPoint(x: 33, y: 155))) == CGPoint(x: 33, y: 155))
}

@Test func playBarStaysInReachAfterResizing() {
  let big = BarLayout(
    area: CGSize(width: 1450, height: 900),
    bar: CGSize(width: 660, height: 80), top: 90)
  let pinned = big.placement(CGPoint(x: 1600, y: -100))
  #expect(big.origin(pinned) == CGPoint(x: 772, y: 90))
  let small = BarLayout(
    area: CGSize(width: 600, height: 420),
    bar: CGSize(width: 564, height: 80), top: 12)
  #expect(small.origin(pinned) == CGPoint(x: 18, y: 12))
  #expect(small.placement(.zero).x == 0.5)
}

private let display = CGRect(x: -1400, y: 30, width: 1400, height: 900)
private let panel = CGRect(x: -1000, y: 200, width: 480, height: 270)

@Test func floatingPlacementSurvivesReopeningAndChangingScreens() throws {
  let key = "test.rill.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: key))
  defer { defaults.removePersistentDomain(forName: key) }
  let saved = FloatingPlacement(frame: panel, screen: display, displayID: 7)
  saved.save(in: defaults)
  let loaded = try #require(FloatingPlacement.load(from: defaults))
  #expect(loaded.displayID == 7)
  let restored = FloatingLayout.frame(video: panel.size, screen: display, saved: loaded)
  #expect(restored == panel)
  let small = CGRect(x: 0, y: -100, width: 420, height: 320)
  let portrait = FloatingLayout.frame(
    video: CGSize(width: 9, height: 16), screen: small, saved: loaded)
  #expect(small.insetBy(dx: 20, dy: 20).contains(portrait))
  #expect(abs(portrait.width / portrait.height - 9.0 / 16) < 0.001)
}

@Test func magnetsAttractAllFourEdgesAndReleaseDeliberately() {
  let corner = FloatingLayout.moved(
    panel.offsetBy(dx: -355, dy: -125), screen: display, previous: panel)
  #expect(corner.origin == CGPoint(x: -1380, y: 50))
  let held = FloatingLayout.moved(
    corner.offsetBy(dx: 40, dy: 55), screen: display, previous: corner)
  #expect(held.origin == CGPoint(x: -1380, y: 105))
  let opposite = FloatingLayout.moved(
    panel.offsetBy(dx: 475, dy: 415), screen: display, previous: held)
  #expect(opposite.maxX == -20 && opposite.maxY == 910)
  #expect(FloatingLayout.moved(panel, screen: display, previous: opposite) == panel)
}

@Test func resizeTargetsIncludeAllCornersAndEdges() {
  let bounds = CGRect(origin: .zero, size: panel.size)
  #expect(FloatingLayout.edge(at: CGPoint(x: 13, y: 260), in: bounds) == .topLeft)
  #expect(FloatingLayout.edge(at: CGPoint(x: 472, y: 5), in: bounds) == .bottomRight)
  #expect(FloatingLayout.edge(at: CGPoint(x: 240, y: 140), in: bounds) == nil)
  for edge in [
    NSCursor.FrameResizePosition.left, .right, .bottom, .top, .topLeft, .topRight, .bottomLeft,
    .bottomRight,
  ] {
    let rect = FloatingLayout.resized(
      panel, by: CGSize(width: 120, height: -60), edge: edge, screen: display)
    #expect(display.contains(rect))
    #expect(abs(rect.width / rect.height - 16.0 / 9) < 0.001)
    #expect(rect != panel)
  }
}

@Test func oppositeCornerStaysFixedEvenAtResizeLimit() {
  let grown = FloatingLayout.resized(
    panel, by: CGSize(width: -3000, height: 4000), edge: .topLeft, screen: display)
  #expect(grown.maxX == panel.maxX && grown.minY == panel.minY)
  #expect(grown.minX == display.minX + 20)
  let shrunk = FloatingLayout.resized(
    panel, by: CGSize(width: 5000, height: 0), edge: .left, screen: display)
  #expect(shrunk.width >= 220 && shrunk.maxX == panel.maxX)
}

@Test @MainActor func floatingPanelRestoresARealResizeAfterReopening() throws {
  _ = NSApplication.shared
  let screen = try #require(NSScreen.main)
  let key = "test.rill.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: key))
  defer { defaults.removePersistentDomain(forName: key) }
  let player = Playback()
  let panel = FloatingPlayer(player: player, screen: screen, automatic: false, defaults: defaults)
  defer { panel.close() }
  let initial = panel.frame
  func send(_ type: NSEvent.EventType, _ point: CGPoint) throws {
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    panel.sendEvent(event)
  }
  try send(.mouseMoved, CGPoint(x: 3, y: initial.height / 2))
  #expect(NSCursor.current == NSCursor.frameResize(position: .left, directions: .all))
  try send(.mouseMoved, CGPoint(x: initial.width - 5, y: 5))
  #expect(NSCursor.current == NSCursor.frameResize(position: .bottomRight, directions: .all))
  try send(.mouseMoved, CGPoint(x: initial.width / 2, y: initial.height / 2))
  #expect(NSCursor.current == NSCursor.arrow)
  try send(.leftMouseDown, CGPoint(x: 3, y: initial.height / 2))
  try send(.leftMouseDragged, CGPoint(x: 93, y: initial.height / 2))
  try send(.leftMouseUp, CGPoint(x: 3, y: panel.frame.height / 2))
  #expect(abs(panel.frame.width - initial.width + 90) <= 1)
  #expect(abs(panel.frame.maxX - initial.maxX) <= 1)
  #expect(FloatingPlacement.load(from: defaults) != nil)
  let host = try #require(panel.contentView)
  host.layoutSubtreeIfNeeded()
  let center = CGPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)
  let surface = try #require(host.hitTest(host.superview?.convert(center, from: nil) ?? center))
  let down = try #require(
    NSEvent.mouseEvent(
      with: .leftMouseDown, location: center, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  surface.mouseDown(with: down)
  let before = panel.frame
  try send(.leftMouseDragged, CGPoint(x: center.x - 95, y: center.y + 110))
  try send(.leftMouseUp, center)
  #expect(abs(panel.frame.minX - before.minX + 95) <= 1)
  #expect(abs(panel.frame.minY - before.minY - 110) <= 1)
  let next = FloatingPlayer(player: player, screen: screen, automatic: true, defaults: defaults)
  defer { next.close() }
  #expect(abs(next.frame.minX - panel.frame.minX) <= 1)
  #expect(abs(next.frame.height - panel.frame.height) <= 1)
  #expect(abs(next.frame.minY - panel.frame.minY) <= 1)
}

@Test @MainActor func aManualPanelIsNeverClosedByASpaceChange() throws {
  _ = NSApplication.shared
  let player = Playback()
  player.ready = true
  player.automaticPiP(true)
  #expect(!player.floating)
  player.togglePiP()
  defer { player.stop() }
  #expect(player.floating)
  player.automaticPiP(false)
  #expect(player.floating)
  player.stop()
  #expect(!player.floating)
}

@Test @MainActor func barGripDragsAndResetsWithoutCoveringTheControls() async throws {
  _ = NSApplication.shared
  let space = Workspace()
  space.current = URL(fileURLWithPath: "/Clip.mp4")
  space.player.ready = true
  let rect = CGRect(x: 0, y: 0, width: 1100, height: 650)
  let window = NSWindow(
    contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  window.isMovableByWindowBackground = true
  defer { window.close() }
  let host = NSHostingView(
    rootView: MovableTransport(s: space, p: space.player, motion: OverlayMotion(reduced: true)))
  host.sizingOptions = []
  window.contentView = host
  func settle() async throws {
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(60))
    host.layoutSubtreeIfNeeded()
  }
  try await settle()
  func target(_ point: CGPoint) -> NSView? {
    host.hitTest(host.superview?.convert(point, from: nil) ?? point)
  }
  let grip = CGPoint(x: 550, y: 26)
  let handle = try #require(target(grip) as? BarHandle.Handle)
  #expect(!(target(CGPoint(x: 550, y: 49)) is BarHandle.Handle))
  #expect(!(target(CGPoint(x: 550, y: 78)) is BarHandle.Handle))
  #expect(!(target(CGPoint(x: 300, y: 49)) is BarHandle.Handle))
  func send(_ type: NSEvent.EventType, _ point: CGPoint, count: Int = 1) throws {
    let event = try #require(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: count, pressure: 1))
    // Offscreen windows have no WindowServer mouse capture. Deliver the
    // gesture to the same responder chosen by hit testing on mouse down.
    switch type {
    case .leftMouseDown: handle.mouseDown(with: event)
    case .leftMouseDragged: handle.mouseDragged(with: event)
    case .leftMouseUp: handle.mouseUp(with: event)
    default: Issue.record("Unexpected mouse event")
    }
  }
  let end = CGPoint(x: 650, y: 200)
  try send(.leftMouseDown, grip)
  try send(.leftMouseDragged, end)
  try send(.leftMouseUp, end)
  try await settle()
  #expect(target(end) === handle)
  try send(.leftMouseDown, end, count: 2)
  try send(.leftMouseUp, end, count: 2)
  try await settle()
  #expect(target(grip) === handle)
}

@Test @MainActor func automaticPanelReturnsPlayingMovieToOriginalLayer() async throws {
  _ = NSApplication.shared
  let movie = try testMovie()
  defer { try? FileManager.default.removeItem(at: movie) }
  let player = Playback()
  player.muted = true
  player.open(movie, autoplay: true)
  defer { player.stop() }
  for _ in 0..<100 where !player.ready || !player.playing {
    try await Task.sleep(for: .milliseconds(50))
  }
  try #require(player.ready && player.playing)
  let original = player.av.currentItem
  player.automaticPiP(true)
  #expect(player.floating && player.layer.player == nil)
  player.automaticPiP(false)
  #expect(!player.floating && player.layer.player === player.av)
  #expect(player.av.currentItem === original && player.playing)
}
