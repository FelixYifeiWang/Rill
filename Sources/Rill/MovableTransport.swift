import SwiftUI

struct BarLayout {
  let area: CGSize
  let bar: CGSize
  let top: CGFloat

  private var travel: CGSize {
    CGSize(
      width: max(0, area.width - bar.width - 36),
      height: max(0, area.height - bar.height - 21 - top))
  }

  func origin(_ placement: CGPoint) -> CGPoint {
    CGPoint(x: 18 + placement.x * travel.width, y: top + placement.y * travel.height)
  }

  func placement(_ origin: CGPoint) -> CGPoint {
    CGPoint(
      x: travel.width > 0 ? min(1, max(0, (origin.x - 18) / travel.width)) : 0.5,
      y: travel.height > 0 ? min(1, max(0, (origin.y - top) / travel.height)) : 1)
  }
}

struct MovableTransport: View {
  @ObservedObject var s: Workspace
  @ObservedObject var p: Playback
  let motion: OverlayMotion
  @LocalState private var placement = CGPoint(x: 0.5, y: 1)
  @LocalState private var height: CGFloat = 76
  @LocalState private var start = CGPoint.zero

  var body: some View {
    GeometryReader { area in
      let width = p.trimming ? area.size.width : min(660, max(0, area.size.width - 36))
      let layout = BarLayout(
        area: area.size, bar: CGSize(width: width, height: height),
        top: s.immersive ? (s.full ? 88 : 60) : 12)
      let origin =
        p.trimming ? CGPoint(x: 0, y: area.size.height - height) : layout.origin(placement)
      Transport(s: s, p: p, previewBelow: !p.trimming && origin.y < 135) { action in
        switch action {
        case .begin: start = origin
        case .drag(let delta):
          placement = layout.placement(CGPoint(x: start.x + delta.width, y: start.y + delta.height))
        case .reset:
          withAnimation(motion.reduced ? nil : .smooth(duration: 0.2)) {
            placement = CGPoint(x: 0.5, y: 1)
          }
        }
      }
      .frame(width: width)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        height = $0
      }
      .onHover { s.hoveringTransport = $0 }
      .onDisappear { s.hoveringTransport = false }
      .offset(x: origin.x, y: origin.y)
      .playbackOverlay(hidden: s.controlsHidden, motion: motion)
    }
  }
}

// Behind the controls so their buttons, timeline and volume keep their own gestures.
struct BarHandle: NSViewRepresentable {
  enum Action {
    case begin
    case drag(CGSize)
    case reset
  }
  let move: (Action) -> Void
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ view: Handle, context: Context) { view.move = move }

  final class Handle: NSView {
    var move: ((Action) -> Void)?
    private var down: CGPoint?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
      // Don't show a grab cursor over the timeline, volume slider or buttons.
      addCursorRect(CGRect(x: 0, y: 0, width: bounds.width, height: 11), cursor: .openHand)
    }
    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2 {
        move?(.reset)
        return
      }
      down = event.locationInWindow
      NSCursor.closedHand.set()
      move?(.begin)
    }
    override func mouseDragged(with event: NSEvent) {
      guard let down else { return }
      let pt = event.locationInWindow
      move?(.drag(CGSize(width: pt.x - down.x, height: down.y - pt.y)))
    }
    override func mouseUp(with event: NSEvent) {
      down = nil
      NSCursor.arrow.set()
      window?.invalidateCursorRects(for: self)
    }
  }
}
