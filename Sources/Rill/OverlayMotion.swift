import SwiftUI

struct OverlayMotion {
  let reduced: Bool
  var reveal: Double { reduced ? 0.07 : 0.11 }
  var dismiss: Double { reduced ? 0.08 : 0.15 }
  var paletteScale: CGFloat { reduced ? 1 : 0.985 }

  func fade(visible: Bool) -> Animation {
    visible ? .easeOut(duration: reveal) : .easeInOut(duration: dismiss)
  }
}

extension View {
  // Animate just the overlay's opacity. The video and playhead must not inherit
  // a position animation when the controls appear during a seek.
  func playbackOverlay(hidden: Bool, motion: OverlayMotion) -> some View {
    self.animation(motion.fade(visible: !hidden)) { view in
      view.opacity(hidden ? 0 : 1)
    }
    .allowsHitTesting(!hidden)
    .accessibilityHidden(hidden)
  }
}
