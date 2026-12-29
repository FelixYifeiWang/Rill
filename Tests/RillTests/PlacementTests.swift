import AppKit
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
