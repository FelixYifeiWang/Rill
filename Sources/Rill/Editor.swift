import SwiftUI

struct PhotoControls: View {
  @ObservedObject var s: Workspace
  @Binding var edit: Adjustments
  func slider(_ title: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>)
    -> some View
  {
    VStack(spacing: 5) {
      HStack {
        Text(title)
        Spacer()
        Text(String(format: "%.0f%%", binding.wrappedValue * 100)).monospacedDigit()
          .foregroundStyle(Color.ash)
      }
      Slider(value: binding, in: range).controlSize(.small).accessibilityLabel(title)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Transform").fontWeight(.semibold)
          Spacer()
          Tool("rotate.left", "Rotate left", hint: "Left") { edit.turns = (edit.turns + 3) % 4 }
          Tool("rotate.right", "Rotate right", hint: "Right") { edit.turns = (edit.turns + 1) % 4 }
          Tool(
            "arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontally",
            hint: "Flip",
            active: edit.mirror
          ) { edit.mirror.toggle() }
        }
        Picker("Crop", selection: $edit.crop.ratio) {
          Text("Original").tag(0.0)
          Text("Square").tag(1.0)
          Text("16 : 9").tag(16.0 / 9)
          Text("4 : 3").tag(4.0 / 3)
          Text("4 : 5").tag(0.8)
          Text("9 : 16").tag(9.0 / 16)
        }
        slider("Area width & height", $edit.crop.scale, 0.1...1)
        if edit.crop.scale < 1 || edit.crop.ratio > 0 {
          slider("Horizontal position", $edit.crop.x, 0...1)
          slider("Vertical position", $edit.crop.y, 0...1)
        }
        Divider()
        Text("Adjust").fontWeight(.semibold)
        slider("Brightness", $edit.brightness, -0.5...0.5)
        slider("Contrast", $edit.contrast, 0.5...1.5)
        slider("Saturation", $edit.saturation, 0...2)
        Divider()
        if let photo = s.photo {
          let size = edit.outputSize(photo.size)
          Text("\(Int(size.width)) × \(Int(size.height)) px").foregroundStyle(Color.ash)
            .monospacedDigit()
        }
        Text("Export saves a new still image.").font(.caption).foregroundStyle(Color.ash)
      }.padding(18)
    }.frame(width: 235).background(Color.panel)
  }
}

struct FileQueue: View {
  @ObservedObject var s: Workspace
  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Text("Queue").fontWeight(.semibold)
        Text("\(s.files.count)").foregroundStyle(Color.ash)
        Spacer()
        Tool("plus", "Add files", hint: "Add") { s.openPanel(add: true) }
        Tool("xmark", "Hide queue", hint: "Hide") { s.sidebar = false }
      }.padding(.horizontal, 10)
      ScrollViewReader { reader in
        ScrollView {
          LazyVStack(spacing: 3) {
            ForEach(s.files, id: \.self) { url in
              Button(action: { s.select(url) }) {
                HStack(spacing: 10) {
                  Image(systemName: Kind(url)?.symbol ?? "doc").frame(width: 28, height: 32)
                    .foregroundStyle(url == s.current ? Color.ember : Color.ash)
                  VStack(alignment: .leading, spacing: 4) {
                    Text(url.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(
                      .middle)
                    Text(url.pathExtension.uppercased()).font(.system(size: 10, weight: .medium))
                      .foregroundStyle(Color.ash)
                  }
                  Spacer(minLength: 1)
                }.padding(9).background(
                  .white.opacity(url == s.current ? 0.10 : 0),
                  in: RoundedRectangle(cornerRadius: 10)
                ).contentShape(Rectangle())
              }.buttonStyle(.plain).id(url).help("Open").accessibilityHint(url.path)
                .contextMenu {
                  Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                  Button("Remove from Queue") { s.remove(url) }
                }
            }
          }.padding(.horizontal, 8)
        }.onChange(of: s.current, initial: true) { _, new in if let new { reader.scrollTo(new) } }
      }
    }.padding(.vertical, 10).frame(width: 220).background(Color.panel)
  }
}

struct Stage: View {
  @ObservedObject var s: Workspace
  @ObservedObject var p: Playback
  @LocalState private var startZoom: Double?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    ZStack {
      Color.black
      if s.kind == .video {
        MovieLayer(player: p)
        if p.floating {
          VStack(spacing: 15) {
            Image(systemName: "pip").font(.largeTitle)
            Text("Playing in Picture in Picture")
            Button("Bring Back", action: p.togglePiP).buttonStyle(Soft()).help("Return")
          }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.base)
        } else {
          Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) {
            s.window?.toggleFullScreen(nil)
          }.onTapGesture { p.toggle() }
        }
      } else if s.kind == .image, let preview = s.preview {
        GeometryReader { g in
          let fit = min(
            g.size.width / CGFloat(preview.width), g.size.height / CGFloat(preview.height))
          ScrollView([.horizontal, .vertical]) {
            Image(decorative: preview, scale: 1).resizable()
              .frame(
                width: CGFloat(preview.width) * fit * s.zoom,
                height: CGFloat(preview.height) * fit * s.zoom
              )
              .frame(minWidth: g.size.width, minHeight: g.size.height)
              .animation(
                startZoom == nil && !reduceMotion ? .easeOut(duration: 0.18) : nil, value: s.zoom)
          }.defaultScrollAnchor(.center)
            .scrollDisabled(s.zoom == 1)
            .onChange(of: g.size) { _, size in
              if max(size.width, size.height) * (s.window?.backingScaleFactor ?? 1) > 2048 {
                s.requestDetail()
              }
            }
            .onTapGesture(count: 2) { s.zoom = s.zoom == 1 ? 2 : 1 }
            .gesture(
              MagnifyGesture().onChanged { value in
                if startZoom == nil { startZoom = s.zoom }
                s.zoom = max(1, min(6, (startZoom ?? 1) * value.magnification))
              }.onEnded { _ in startZoom = nil })
        }
      } else if s.kind == .audio && p.ready {
        GeometryReader { g in
          let side = min(296, g.size.height * 0.58)
          VStack(spacing: 12) {
            Group {
              if let cover = p.cover {
                Image(nsImage: cover).resizable().scaledToFill()
              } else {
                Silk(phase: 0.22).padding(22)
              }
            }.frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 18)).shadow(
              color: .black.opacity(0.45), radius: 28, y: 16
            ).padding(.bottom, 10)
            Text(s.displayName).font(.title2.bold())
              .lineLimit(1).truncationMode(.middle)
            Text(s.current?.pathExtension.uppercased() ?? "").foregroundStyle(Color.ash)
          }.padding(.horizontal, 30).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.background(
          RadialGradient(
            colors: [Color(red: 0.16, green: 0.17, blue: 0.235), .base], center: .center,
            startRadius: 0, endRadius: 500))
      }
      if !p.busy.isEmpty {
        VStack(spacing: 14) {
          ProgressView().controlSize(.small)
          Text(p.busy)
          Button("Cancel", action: s.home).buttonStyle(Soft()).help("Cancel")
        }
      }
      if let message = p.failure {
        VStack(spacing: 14) {
          Image(systemName: "exclamationmark.triangle").font(.title)
          Text(message).multilineTextAlignment(.center).frame(maxWidth: 400)
          Button("Open Another File") { s.openPanel() }.buttonStyle(Soft()).help("Open")
        }
      }
      ZStack {
        if !s.hud.isEmpty {
          Text(s.hud).monospacedDigit().padding(12).background(.black.opacity(0.76), in: Capsule())
            .transition(.opacity)
        }
      }
      .allowsHitTesting(false)
      .animation(
        OverlayMotion(reduced: reduceMotion).fade(visible: !s.hud.isEmpty), value: s.hud.isEmpty)
    }.clipped()
  }
}

struct Editor: View {
  @ObservedObject var s: Workspace
  @ObservedObject var p: Playback
  var body: some View {
    HStack(spacing: 10) {
      Button("Cancel") { s.edit(false) }.buttonStyle(Soft(bare: true)).help("Cancel")
      Button("Reset", action: s.reset).buttonStyle(Soft(bare: true)).help("Reset")
      Spacer()
      if s.kind == .video && s.format == "mp4" { Toggle("Remove audio", isOn: $s.silent) }
      if s.kind == .audio {
        Text("Gain")
        Slider(value: $s.gain, in: -18...12).frame(width: 92).controlSize(.small)
          .accessibilityLabel("Export gain")
        Text(String(format: "%+.1f dB", s.gain)).monospacedDigit()
      }
      Picker("Format", selection: $s.format) {
        ForEach(s.formats, id: \.self) { Text($0.uppercased()) }
      }.labelsHidden().frame(width: 80).help("Format")
      Button("Export Copy…", action: s.export).buttonStyle(Soft(primary: true)).help("Export")
    }
  }
}
