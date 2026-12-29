import AVKit
import SwiftUI

struct Scrubber: View {
  let position: Double
  let previewBelow: Bool
  @LocalState private var handleOrigin: Double?
  @ObservedObject var p: Playback
  @ObservedObject var s: Workspace
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var motion: OverlayMotion { OverlayMotion(reduced: reduceMotion) }
  @LocalState private var hover: CGFloat?
  @LocalState private var resume = false
  @LocalState private var dragging = false
  var body: some View {
    GeometryReader { g in
      let w = max(1, g.size.width)
      let d = max(0.001, p.cut.duration)
      let x = w * position / d
      let a = p.trimming ? w * p.cut.start / d : 0
      let b = p.trimming ? w * p.cut.end / d : w
      let height: CGFloat = p.trimming ? 20 : (hover == nil ? 3 : 5)
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.19)).frame(height: height)
        Rectangle().fill(Color.ember.opacity(p.trimming ? 0.30 : 0)).frame(
          width: max(0, b - a), height: height
        )
        .offset(x: a)
        Capsule().fill(Color.ember).frame(width: max(0, min(x, b) - a), height: height).offset(x: a)
        Capsule().fill(.white).frame(width: p.trimming ? 2 : 9, height: p.trimming ? 25 : 9)
          .offset(x: x - (p.trimming ? 1 : 4.5))
        if let hover {
          let t = max(0, min(hover / w * d, d))
          let thumb = s.kind == .video && !p.trimming
          VStack(spacing: 4) {
            if thumb, let asset = p.av.currentItem?.asset {
              StillFrame(asset: asset, second: Int(t * 4)).id(ObjectIdentifier(asset)).frame(
                width: 134, height: 76
              ).clipped()
            }
            Text(stamp(t, precise: true)).font(.caption.monospacedDigit()).padding(.vertical, 3)
          }.padding(3).frame(width: thumb ? 140 : 70).background(
            .black.opacity(0.88), in: RoundedRectangle(cornerRadius: 9)
          )
          .offset(
            x: min(w - (thumb ? 140 : 70), max(0, hover - (thumb ? 70 : 35))),
            y: previewBelow ? (thumb ? 119 : 82) : (thumb ? -76 : -31)
          ).allowsHitTesting(false)
        }
        Color.clear.contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { v in
              if !dragging {
                resume = p.playing
                p.pause()
                dragging = true
              }
              p.seek(v.location.x / w * d, interactive: true)
            }.onEnded { v in
              p.seek(v.location.x / w * d)
              dragging = false
              if resume && p.position < p.range.upperBound { p.play() }
            })
        if p.trimming {
          handle(left: true, x: a, w: w, d: d)
          handle(left: false, x: b, w: w, d: d)
        }
      }.frame(height: g.size.height).coordinateSpace(name: "track")
        .animation(motion.fade(visible: hover != nil), value: hover != nil)
        .onContinuousHover { phase in
          switch phase {
          case .active(let loc): hover = loc.x
          case .ended: hover = nil
          }
        }
    }.frame(height: p.trimming ? 34 : 22)
      .accessibilityElement(children: .ignore).accessibilityLabel("Playback position")
      .accessibilityValue(stamp(position))
      .accessibilityAdjustableAction { direction in s.jump(direction == .increment ? 5 : -5) }
  }
  func handle(left: Bool, x: CGFloat, w: CGFloat, d: Double) -> some View {
    RoundedRectangle(cornerRadius: 4).fill(Color.ember).frame(width: 12, height: 28)
      .overlay(Capsule().fill(.black.opacity(0.58)).frame(width: 2, height: 13))
      .frame(width: 20, height: 34).contentShape(Rectangle())
      .offset(x: x - (left ? 16 : 4))
      .gesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .named("track")).onChanged { v in
          if handleOrigin == nil {
            handleOrigin = left ? p.cut.start : p.cut.end
            hover = nil
          }
          if let handleOrigin {
            s.mark(start: left, at: handleOrigin + v.translation.width / w * d, interactive: true)
          }
        }.onEnded { v in
          if let handleOrigin {
            s.mark(start: left, at: handleOrigin + v.translation.width / w * d)
          }
          handleOrigin = nil
        }
      )
      .help(left ? "Start" : "End")
  }
}

struct Transport: View {
  @ObservedObject var s: Workspace
  @ObservedObject var p: Playback
  let previewBelow: Bool
  let move: (BarHandle.Action) -> Void
  var body: some View {
    VStack(spacing: p.trimming ? 6 : 0) {
      if p.trimming {
        HStack {
          Button("In   " + stamp(p.cut.start, precise: true)) { s.mark(start: true) }.help(
            "Start")
          Spacer()
          Text(stamp(p.cut.length, precise: true) + " selected").foregroundStyle(Color.ember)
          Spacer()
          Button("Out   " + stamp(p.cut.end, precise: true)) { s.mark(start: false) }.help(
            "End")
        }.buttonStyle(Soft()).monospacedDigit()
      }
      TimelineBar(playhead: p.playhead, p: p, s: s, previewBelow: previewBelow)
      HStack(spacing: 2) {
        HStack(spacing: 4) {
          Tool(
            p.muted || p.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
            p.muted ? "Unmute  M" : "Mute  M", hint: p.muted ? "Unmute" : "Mute"
          ) {
            p.muted.toggle()
          }
          Slider(value: $p.volume, in: 0...1).controlSize(.small).frame(maxWidth: 66).opacity(
            p.muted ? 0.45 : 1
          ).accessibilityLabel("Volume")
          Tool("repeat.1", "Loop  L", hint: p.looping ? "Unloop" : "Loop", active: p.looping) {
            p.looping.toggle()
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 6) {
          if s.files.count > 1 && !p.trimming {
            Tool("backward.end.fill", "Previous file  ⌘←", hint: "Previous") { s.move(-1) }
              .disabled(s.index == 0)
          }
          Tool("gobackward.5", "Back 5 seconds  ←", hint: "Back") { s.jump(-5) }
          Button(action: p.toggle) {
            Image(systemName: p.playing ? "pause.fill" : "play.fill").font(.system(size: 15))
              .foregroundStyle(Color.black).offset(x: p.playing ? 0 : 1).frame(
                width: 34, height: 34
              ).background(.white, in: Circle())
          }.buttonStyle(.plain).help(p.playing ? "Pause" : "Play").accessibilityLabel(
            p.playing ? "Pause" : "Play")
          Tool("goforward.5", "Forward 5 seconds  →", hint: "Forward") { s.jump(5) }
          if s.files.count > 1 && !p.trimming {
            Tool("forward.end.fill", "Next file  ⌘→", hint: "Next") { s.move(1) }.disabled(
              s.index == s.files.count - 1)
          }
        }
        HStack(spacing: 4) {
          Menu {
            ForEach(
              [0.1, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4, 5, 8, 10, 15, 20] as [Float],
              id: \.self
            ) { speed in
              Button((p.speed == speed ? "✓   " : "") + String(format: "%g×", speed)) {
                p.speed = speed
              }
            }
            Divider()
            Button("Custom Speed…") {
              s.palette = true
              s.query = "speed "
            }
          } label: {
            Text(String(format: "%g×", p.speed)).monospacedDigit()
          }
          .fixedSize().help("Speed")
          if p.subtitles != nil || (p.languages?.options.count ?? 0) > 1 {
            Menu {
              if let group = p.subtitles {
                Section("Subtitles") {
                  Button("Off") { p.select(nil, in: group) }
                  tracks(group)
                }
              }
              if let group = p.languages { Section("Audio") { tracks(group) } }
            } label: {
              Image(systemName: "captions.bubble")
            }
            .fixedSize().help("Tracks")
          }
          if s.kind == .video {
            Tool(
              p.floating ? "pip.exit" : "pip.enter", "Picture in Picture  P",
              hint: p.floating ? "Return" : "PiP", active: p.floating
            ) { p.togglePiP() }
          }
          Tool(
            s.full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
            "Full screen  F", hint: s.full ? "Exit" : "Fullscreen"
          ) { s.window?.toggleFullScreen(nil) }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(
          maxWidth: .infinity, alignment: .trailing)
      }
    }.padding(.horizontal, 18).padding(.bottom, p.trimming ? 16 : 11).padding(.top, 8)
      .background {
        if p.trimming {
          Color.panel
        } else {
          RoundedRectangle(cornerRadius: 21).fill(.ultraThinMaterial).environment(
            \.colorScheme, .dark)
          RoundedRectangle(cornerRadius: 21).fill(Color.black.opacity(0.44))
            .overlay(
              RoundedRectangle(cornerRadius: 21).stroke(.white.opacity(0.16), lineWidth: 0.8))
          BarHandle(move: move).help("Move")
            .overlay(alignment: .bottom) {
              Capsule().fill(.white.opacity(0.34)).frame(width: 28, height: 3)
                .padding(.bottom, 4).allowsHitTesting(false)
            }
        }
      }.shadow(color: .black.opacity(0.24), radius: 14, y: 6)
  }
  func tracks(_ group: AVMediaSelectionGroup) -> some View {
    ForEach(group.options, id: \.self) { option in
      let selected =
        p.av.currentItem?.currentMediaSelection.selectedMediaOption(in: group) == option
      Button((selected ? "✓  " : "") + option.displayName) { p.select(option, in: group) }
    }
  }
}

private struct TimelineBar: View {
  @ObservedObject var playhead: Playhead
  @ObservedObject var p: Playback
  let s: Workspace
  let previewBelow: Bool
  var body: some View {
    HStack(spacing: 12) {
      Text(stamp(playhead.seconds, precise: p.trimming))
      Scrubber(position: playhead.seconds, previewBelow: previewBelow, p: p, s: s)
      Text(stamp(p.cut.duration, precise: p.trimming))
    }.font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(Color.ash)
  }
}

@MainActor
final class FramePreview: ObservableObject {
  @Published private(set) var image: CGImage?
  private(set) var displayed: Int?
  private let generator: AVAssetImageGenerator
  private let cache = NSCache<NSNumber, CGImage>()
  private var requested: Int?
  private var worker: Task<Void, Never>?

  init(asset: AVAsset) {
    generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 300, height: 170)
    let slack = CMTime(value: 1, timescale: 5)
    generator.requestedTimeToleranceBefore = slack
    generator.requestedTimeToleranceAfter = slack
    cache.countLimit = 24
    cache.totalCostLimit = 4 * 1024 * 1024
  }

  func request(_ quarter: Int) {
    requested = quarter
    if let cached = cache.object(forKey: NSNumber(value: quarter)) {
      displayed = quarter
      image = cached
      return
    }
    guard worker == nil else { return }
    // One decode in flight. New pointer positions replace the pending destination.
    worker = Task {
      while let target = requested, displayed != target {
        let time = CMTime(value: Int64(target), timescale: 4)
        let frame = try? await generator.image(at: time).image
        guard !Task.isCancelled else { return }
        if let frame {
          cache.setObject(
            frame, forKey: NSNumber(value: target), cost: frame.bytesPerRow * frame.height)
          if displayed != requested {
            displayed = target
            image = frame
          }
        } else if requested == target {
          image = nil
          displayed = nil
          break
        }
        if requested != displayed {
          do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        }
      }
      worker = nil
    }
  }
  func cancel() {
    worker?.cancel()
    worker = nil
    generator.cancelAllCGImageGeneration()
    requested = nil
    displayed = nil
    image = nil
    cache.removeAllObjects()
  }
}

private struct StillFrame: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var motion: OverlayMotion { OverlayMotion(reduced: reduceMotion) }
  @StateObject private var frames: FramePreview
  let second: Int
  init(asset: AVAsset, second: Int) {
    _frames = StateObject(wrappedValue: FramePreview(asset: asset))
    self.second = second
  }
  var body: some View {
    ZStack {
      Color.black
      if let frame = frames.image { Image(decorative: frame, scale: 1).resizable().scaledToFit() }
    }.animation(motion.fade(visible: frames.image != nil), value: frames.image != nil)
      .onChange(of: second, initial: true) { _, time in frames.request(time) }
      .onDisappear { frames.cancel() }
  }
}
