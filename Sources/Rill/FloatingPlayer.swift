import AVKit
import SwiftUI

enum FloatingLayout {
  static func frame(video: CGSize, screen: CGRect) -> CGRect {
    let ratio: CGFloat = video.width > 0 && video.height > 0 ? video.width / video.height : 16.0 / 9
    let target = min(560, max(400, (screen.width / 3).rounded()))
    let width = min(target, screen.width - 40, screen.height * 0.5 * ratio)
    let height = width / ratio
    return CGRect(x: screen.maxX - width - 20, y: screen.minY + 20, width: width, height: height)
  }
}

@MainActor
final class FloatingPlayer: NSPanel {
  init(player: Playback, screen: NSScreen) {
    let frame = FloatingLayout.frame(
      video: player.av.currentItem?.presentationSize ?? .zero, screen: screen.visibleFrame)
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable],
      backing: .buffered, defer: false)
    title = "Rill — Picture in Picture"
    isFloatingPanel = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    isMovableByWindowBackground = true
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    acceptsMouseMovedEvents = true
    contentAspectRatio = frame.size
    contentMinSize = CGSize(width: frame.width * 0.5, height: frame.height * 0.5)
    let host = NSHostingView(rootView: FloatingControls(p: player))
    host.sizingOptions = []
    contentView = host
    setFrame(frame, display: true)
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
    view.layer = AVPlayerLayer(player: av)
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
  final class DragSurface: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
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
              p.automaticPiP(false)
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
        }.padding(8)
      }
    }.clipShape(RoundedRectangle(cornerRadius: 14)).overlay(
      RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.18), lineWidth: 1)
        .allowsHitTesting(false)
    )
    .onHover { hovered = $0 }.animation(
      motion.fade(visible: controlsVisible), value: controlsVisible)
  }
}
