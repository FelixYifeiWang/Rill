import Foundation
import Testing

@testable import Rill

@MainActor private func playingVideo() -> Workspace {
  let space = Workspace()
  space.current = URL(fileURLWithPath: "/Clip.mp4")
  space.player.ready = true
  space.player.playing = true
  return space
}

@Test @MainActor func fullscreenEntryAndResumeHideImmediately() {
  let s = playingVideo()
  s.wake()
  s.full = true
  s.playbackChanged()
  #expect(s.controlsHidden)
  #expect(s.wantsHiddenCursor)
  s.player.playing = false
  s.playbackChanged()
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
  s.player.playing = true
  s.playbackChanged()
  #expect(s.controlsHidden)
  s.full = false
  s.playbackChanged()
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
}

@Test @MainActor func pointerWakesPlaybackAndRespectsInteraction() async throws {
  let s = playingVideo()
  s.full = true
  s.playbackChanged()
  s.wake()
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
  s.hoveringTransport = true
  try await Task.sleep(for: .milliseconds(420))
  #expect(!s.controlsHidden)
  s.hoveringTransport = false
  try await Task.sleep(for: .milliseconds(460))
  #expect(s.controlsHidden && s.wantsHiddenCursor)
  s.menuTracking = true
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
}

@Test @MainActor func controlsStayAvailableDuringInteraction() {
  let s = playingVideo()
  s.full = true
  s.hoveringHeader = true
  s.playbackChanged()
  #expect(!s.controlsHidden)
  s.pointerDown = true
  s.hoveringHeader = false
  s.playbackChanged()
  #expect(!s.controlsHidden)
  s.pointerDown = false
  s.palette = true
  s.playbackChanged()
  #expect(!s.controlsHidden)
  s.palette = false
  s.sidebar = true
  s.playbackChanged()
  #expect(!s.controlsHidden)
  s.sidebar = false
  s.player.floating = true
  s.playbackChanged()
  #expect(!s.wantsHiddenCursor)
}

@Test @MainActor func windowedPlaybackNeverHidesPointer() {
  let s = playingVideo()
  s.playbackChanged()
  #expect(!s.controlsHidden)
  s.idle = true
  #expect(s.controlsHidden && !s.wantsHiddenCursor)
  s.full = true
  s.current = URL(fileURLWithPath: "/Song.mp3")
  s.playbackChanged()
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
}

@Test func overlayMotionRespectsReducedMotionAndFastReveal() {
  let motion = OverlayMotion(reduced: false)
  #expect(motion.reveal < motion.dismiss)
  #expect(motion.dismiss <= 0.16)
  let reduced = OverlayMotion(reduced: true)
  #expect(reduced.reveal <= 0.1)
  #expect(reduced.dismiss <= 0.1)
  #expect(reduced.paletteScale == 1)
}

@Test @MainActor func shortcutsShowFeedbackWithoutRevealingFullscreenControls() {
  let s = playingVideo()
  s.full = true
  s.playbackChanged()
  s.show("+5s")
  #expect(!s.hud.isEmpty && s.controlsHidden && s.wantsHiddenCursor)
  s.shortcuts = true
  #expect(!s.controlsHidden && !s.wantsHiddenCursor)
}
