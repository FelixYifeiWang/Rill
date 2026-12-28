import SwiftUI

struct WindowContent: View {
  @ObservedObject var s: Workspace
  @ObservedObject var p: Playback
  @LocalState private var targeted = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var motion: OverlayMotion { OverlayMotion(reduced: reduceMotion) }
  var hidden: Bool { s.controlsHidden }
  var body: some View {
    ZStack {
      Color.base
      if s.current == nil { Home(s: s) } else { workspace }
      if s.palette {
        Color.black.opacity(0.46).ignoresSafeArea().onTapGesture { s.palette = false }
        Palette(s: s).transition(.opacity.combined(with: .scale(scale: motion.paletteScale)))
      }
      if targeted {
        RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.66)).overlay(
          RoundedRectangle(cornerRadius: 18).strokeBorder(Color.ember, lineWidth: 2)
        ).padding(8)
        Text(s.current == nil ? "Drop to open" : "Drop to add to queue").font(.title2.bold())
      }
      if let job = s.job {
        Color.black.opacity(0.52)
        VStack(spacing: 14) {
          ProgressView().controlSize(.small)
          Text("Exporting copy…")
          if s.kind != .image {
            Button("Cancel") { job.cancel() }.buttonStyle(Soft()).help("Cancel")
          }
        }.padding(32).background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
      }
      if let saved = s.saved {
        VStack {
          Spacer()
          HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.ember)
            Text("Copy saved")
            Button("Show in Finder") {
              NSWorkspace.shared.activateFileViewerSelecting([saved])
              s.saved = nil
            }.buttonStyle(Soft()).help("Reveal")
            Tool("xmark", "Dismiss") { s.saved = nil }
          }.padding(10).background(Color.panel, in: RoundedRectangle(cornerRadius: 14)).shadow(
            radius: 8
          ).padding(.bottom, 125)
        }
      }
    }
    .ignoresSafeArea()
    .animation(motion.fade(visible: s.palette), value: s.palette)
    .foregroundStyle(Color.white).tint(Color.ember).preferredColorScheme(.dark)
    .sheet(isPresented: $s.shortcuts) { Guide() }
    .alert("Rill", isPresented: Binding(get: { s.issue != nil }, set: { _ in s.issue = nil })) {
      Button("OK") { s.issue = nil }
    } message: {
      Text(s.issue ?? "")
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard s.job == nil else { return false }
      s.open(urls, add: s.current != nil)
      return true
    } isTargeted: {
      targeted = $0
    }
    .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) {
      _ in s.menuTracking = true
    }
    .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
      s.menuTracking = false
    }
    .onChange(of: hidden, initial: true) { _, value in p.controlsHidden = value }
    .onChange(of: s.immersive) { _, _ in s.playbackChanged() }
    .onChange(of: p.playing) { _, _ in s.playbackChanged() }
    .onChange(of: s.shortcuts) { _, _ in s.wake() }
    .onChange(of: s.issue) { _, _ in s.wake() }
    .onDisappear { s.restoreCursor() }
  }
  var workspace: some View {
    ZStack {
      HStack(spacing: 0) {
        ZStack(alignment: .bottom) {
          Stage(s: s, p: p).padding(.bottom, bottom)
          if s.kind == .image {
            photoBar
          } else if p.ready {
            Transport(s: s, p: p)
              .frame(maxWidth: p.trimming ? .infinity : 660)
              .onHover { s.hoveringTransport = $0 }
              .onDisappear { s.hoveringTransport = false }
              .padding(.horizontal, p.trimming ? 0 : 18)
              .padding(.bottom, p.trimming ? 0 : 21)
              .playbackOverlay(hidden: hidden, motion: motion)
          }
        }
        if s.editing && s.kind == .image {
          PhotoControls(s: s, edit: $s.adjustments)
        } else if s.sidebar {
          FileQueue(s: s)
        }
      }.padding(.top, s.immersive ? 0 : (s.full ? 80 : 52))
      VStack {
        HStack(spacing: 8) {
          if s.editing {
            Editor(s: s, p: p)
          } else {
            Tool("chevron.left", "Back to home  ⇧⌘H", hint: "Home", action: s.home)
            Text(s.displayName).font(
              .system(size: 13, weight: .medium)
            ).lineLimit(1).truncationMode(.middle)
            Text(s.current?.pathExtension.uppercased() ?? "").font(
              .system(size: 10, weight: .medium)
            ).foregroundStyle(.white.opacity(0.6))
            Spacer()
            HStack(spacing: 1) {
              if s.canEdit {
                Tool(
                  s.kind == .image ? "slider.horizontal.3" : "scissors", "Edit  ⌘E",
                  hint: s.kind == .image ? "Edit" : "Trim"
                ) {
                  s.edit(true)
                }
              }
              if s.online {
                Tool("safari", "Open in browser", hint: "Browser") {
                  if let url = s.current { NSWorkspace.shared.open(url) }
                }
              } else {
                Tool("sidebar.right", "Queue  ⌘J", hint: "Queue", active: s.sidebar) {
                  s.sidebar.toggle()
                  s.wake()
                }
              }
              Tool("command", "Commands  ⌘K", hint: "Commands") { s.palette = true }
              Menu {
                Button("Open Files…") { s.openPanel() }
                Button("Open Link…") { s.promptForLink() }
                if !s.online { Button("Add to Queue…") { s.openPanel(add: true) } }
                Button("Open Folder…") { s.openPanel(folder: true) }
                Divider()
                if s.kind == .video {
                  Toggle("Auto PiP When Switching Desktops", isOn: $s.autoPip)
                  Divider()
                }
                if !s.online {
                  Button("Show in Finder") {
                    if let url = s.current { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                  }
                }
                Button("Keyboard Shortcuts") { s.shortcuts = true }
                Button("Close Media", action: s.home)
              } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 26)
              }
              .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More")
            }.padding(.horizontal, 5).padding(.vertical, 1).background(
              .black.opacity(s.immersive ? 0.38 : 0.12), in: Capsule()
            ).overlay(Capsule().stroke(Color.edge))
          }
        }.padding(.leading, s.full ? 14 : 76).padding(.trailing, 14).frame(height: 52).padding(
          .top, s.full ? 28 : 0
        )
        .background {
          if s.immersive {
            LinearGradient(
              colors: [.black.opacity(0.64), .clear], startPoint: .top, endPoint: .bottom
            ).frame(height: 96).offset(y: 22).allowsHitTesting(false)
          } else {
            Color.base
          }
        }
        .onHover { s.hoveringHeader = $0 }
        .onDisappear { s.hoveringHeader = false }
        .playbackOverlay(hidden: hidden, motion: motion)
        Spacer()
      }
    }
  }
  var bottom: CGFloat {
    if s.kind == .image { return 55 }
    if s.immersive || !p.ready { return 0 }
    return p.trimming ? 145 : 113
  }
  var photoBar: some View {
    HStack(spacing: 10) {
      if s.files.count > 1 && !s.editing {
        Tool("chevron.left", "Previous") { s.move(-1) }.disabled(s.index == 0)
        Text("\(s.index+1) of \(s.files.count)").monospacedDigit()
        Tool("chevron.right", "Next") { s.move(1) }.disabled(s.index == s.files.count - 1)
      }
      Spacer()
      Tool("minus.magnifyingglass", "Zoom out", hint: "Shrink") { s.zoom = max(1, s.zoom / 1.25) }
      Button(s.zoom == 1 ? "Fit" : String(format: "%.0f%%", s.zoom * 100)) { s.zoom = 1 }
        .buttonStyle(Soft(bare: true)).help("Fit")
      Tool("plus.magnifyingglass", "Zoom in", hint: "Enlarge") { s.zoom = min(6, s.zoom * 1.25) }
      Spacer()
      Tool(
        "arrow.up.left.and.arrow.down.right", "Full screen  F", hint: s.full ? "Exit" : "Fullscreen"
      ) {
        s.window?.toggleFullScreen(nil)
      }
    }.padding(.horizontal, 16).frame(height: 55).background(Color.panel)
  }
}
