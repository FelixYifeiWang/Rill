import Foundation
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
