import AVKit
import SwiftUI

extension NSScreen {
  fileprivate var displayID: UInt32 {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}

@MainActor
final class FloatingPlayer: NSPanel {
  let automatic: Bool
  private let defaults: UserDefaults
  private struct Drag {
    let start: CGPoint
    let frame: CGRect
    let edge: FloatingLayout.Edge?
  }
  private var drag: Drag?

  init(player: Playback, screen: NSScreen, automatic: Bool, defaults: UserDefaults = .standard) {
    self.automatic = automatic
    self.defaults = defaults
    let saved = FloatingPlacement.load(from: defaults)
    let display = NSScreen.screens.first { $0.displayID == saved?.displayID } ?? screen
    let frame = FloatingLayout.frame(
      video: player.av.currentItem?.presentationSize ?? .zero, screen: display.visibleFrame,
      saved: saved)
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    title = "Rill — Picture in Picture"
    isFloatingPanel = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    isMovableByWindowBackground = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    acceptsMouseMovedEvents = true
    let host = NSHostingView(rootView: FloatingControls(p: player))
    host.sizingOptions = []
    contentView = host
    setFrame(frame, display: true)
  }

  fileprivate func beginDrag(_ event: NSEvent, edge: FloatingLayout.Edge? = nil) {
    drag = Drag(start: convertPoint(toScreen: event.locationInWindow), frame: frame, edge: edge)
    if let edge { cursor(edge).set() } else { NSCursor.closedHand.set() }
  }

  private func cursor(_ edge: FloatingLayout.Edge) -> NSCursor {
    .frameResize(position: edge, directions: .all)
  }

  private func edge(at event: NSEvent) -> FloatingLayout.Edge? {
    let bounds = CGRect(origin: .zero, size: frame.size)
    guard bounds.contains(event.locationInWindow) else { return nil }
    return FloatingLayout.edge(at: event.locationInWindow, in: bounds)
  }

  private func updateDrag(_ pointer: CGPoint, _ drag: Drag) {
    let delta = CGSize(width: pointer.x - drag.start.x, height: pointer.y - drag.start.y)
    let proposed: CGRect
    if let edge = drag.edge {
      guard let screen else { return }
      proposed = FloatingLayout.resized(
        drag.frame, by: delta, edge: edge, screen: screen.visibleFrame)
    } else {
      guard let display = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? screen
      else { return }
      proposed = FloatingLayout.moved(
        drag.frame.offsetBy(dx: delta.width, dy: delta.height), screen: display.visibleFrame,
        previous: frame)
    }
    if proposed != frame { setFrame(proposed, display: true) }
  }

  // Capture the perimeter before the hosting view. Only unhandled video clicks
  // start a move so the overlay buttons retain their normal click behavior.
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      if let edge = edge(at: event) {
        beginDrag(event, edge: edge)
        return
      }
    case .leftMouseDragged:
      if let drag {
        updateDrag(convertPoint(toScreen: event.locationInWindow), drag)
        return
      }
    case .leftMouseUp:
      if let drag {
        self.drag = nil
        (edge(at: event).map(cursor) ?? .arrow).set()
        if let screen, frame != drag.frame {
          FloatingPlacement(frame: frame, screen: screen.visibleFrame, displayID: screen.displayID)
            .save(in: defaults)
        }
        return
      }
    default: break
    }
    super.sendEvent(event)
    if drag == nil,
      event.type == .mouseMoved || event.type == .cursorUpdate || event.type == .mouseEntered
    {
      (edge(at: event).map(cursor) ?? .arrow).set()
    }
  }

  func present() {
    let motion = OverlayMotion(reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    alphaValue = 0
    orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = motion.reveal
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      animator().alphaValue = 1
    }
  }
}

private struct FloatingVideo: NSViewRepresentable {
  let av: AVPlayer
  func makeNSView(context: Context) -> NSView {
    let view = DragSurface()
    view.addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [
          .activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved, .mouseEnteredAndExited,
        ], owner: view, userInfo: nil))
    view.layer = AVPlayerLayer(player: av)
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
  final class DragSurface: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { (window as? FloatingPlayer)?.beginDrag(event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
  }
}

private struct FloatingControls: View {
  @ObservedObject var p: Playback
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var motion: OverlayMotion { OverlayMotion(reduced: reduceMotion) }
  @LocalState var hovered = false
  private var controlsVisible: Bool { hovered || !p.playing }
  var body: some View {
    ZStack {
      Color.black
      FloatingVideo(av: p.av)
      if controlsVisible {
        LinearGradient(
          colors: [.black.opacity(0.55), .clear, .black.opacity(0.55)], startPoint: .top,
          endPoint: .bottom
        ).allowsHitTesting(false)
        VStack {
          HStack {
            Tool("xmark", "Close") {
              p.pause()
              p.closePiP()
            }
            Spacer()
            Tool("pip.exit", "Return") { p.restoreWindow() }
          }
          Spacer()
          HStack(spacing: 14) {
            Tool("gobackward.5", "Back") { p.jump(-5) }
            Tool(p.playing ? "pause.fill" : "play.fill", p.playing ? "Pause" : "Play") {
              p.toggle()
            }
            Tool("goforward.5", "Forward") { p.jump(5) }
          }
        }.padding(12)
      }
    }.clipShape(RoundedRectangle(cornerRadius: 14)).overlay(
      RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.18), lineWidth: 1)
        .allowsHitTesting(false)
    )
    .onHover { hovered = $0 }.animation(
      motion.fade(visible: controlsVisible), value: controlsVisible)
  }
}
