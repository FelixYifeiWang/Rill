import SwiftUI

extension Color {
  static let base = Color(red: 0.055, green: 0.056, blue: 0.067)
  static let panel = Color(red: 0.102, green: 0.102, blue: 0.118)
  static let ember = Color(red: 0.80, green: 0.83, blue: 1)
  static let ash = Color(white: 0.68)
  static let edge = Color.white.opacity(0.095)
}

struct Soft: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var motion: OverlayMotion { OverlayMotion(reduced: reduceMotion) }

  var primary = false
  var bare = false
  var size: CGFloat = 32
  @LocalState private var hovered = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 13, weight: .medium))
      .padding(.horizontal, bare ? 0 : size * 0.38)
      .frame(minWidth: size).frame(height: size)
      .foregroundStyle(primary ? Color.black.opacity(0.88) : Color.white.opacity(hovered ? 1 : 0.9))
      .background(primary ? Color.ember : Color.white.opacity(bare ? 0 : 0.078))
      .overlay(Color.white.opacity(hovered ? 0.10 : 0))
      .clipShape(RoundedRectangle(cornerRadius: size * 0.28))
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.65 : 1)
      .animation(motion.fade(visible: hovered), value: hovered)
      .onHover { hovered = $0 }
  }
}
struct Tool: View {
  let symbol: String, title: String, hint: String
  var active = false
  var action: () -> Void
  init(
    _ symbol: String, _ title: String, hint: String? = nil, active: Bool = false,
    action: @escaping () -> Void
  ) {
    self.symbol = symbol
    self.title = title
    self.hint = hint ?? title
    self.active = active
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 14, weight: .regular)).foregroundStyle(
        active ? Color.ember : Color.white.opacity(0.84))
    }
    .buttonStyle(Soft(bare: true)).help(hint).accessibilityLabel(title)
  }
}

struct Silk: View, Animatable {
  var animatableData: Double {
    get { phase }
    set { phase = newValue }
  }
  var phase: Double
  var body: some View {
    Canvas { canvas, size in
      let unit = min(size.width, size.height) * 0.88
      canvas.translateBy(x: size.width * 0.48, y: size.height / 2)
      let gradient = Gradient(colors: [
        .white, Color(red: 0.74, green: 0.79, blue: 1), Color(red: 0.49, green: 0.51, blue: 0.76),
        .white,
      ])
      for i in 0..<46 {
        let t = Double(i) / 45
        var c = canvas
        let angle = (t - 0.5) * (0.94 + phase * 0.75)
        c.rotate(by: .radians(angle))
        let r = unit * (0.44 - 0.155 * t + 0.022 * sin(t * 6.28 + phase))
        var line = Path()
        line.move(to: CGPoint(x: -0.72 * r, y: -0.63 * r))
        line.addCurve(
          to: CGPoint(x: -0.13 * r, y: -0.97 * r), control1: CGPoint(x: -0.72 * r, y: -1.08 * r),
          control2: CGPoint(x: -0.50 * r, y: -1.19 * r))
        line.addLine(to: CGPoint(x: 0.97 * r, y: -0.32 * r))
        line.addCurve(
          to: CGPoint(x: 0.97 * r, y: 0.32 * r), control1: CGPoint(x: 1.34 * r, y: -0.11 * r),
          control2: CGPoint(x: 1.34 * r, y: 0.11 * r))
        line.addLine(to: CGPoint(x: -0.13 * r, y: 0.97 * r))
        line.addCurve(
          to: CGPoint(x: -0.72 * r, y: 0.63 * r), control1: CGPoint(x: -0.50 * r, y: 1.19 * r),
          control2: CGPoint(x: -0.72 * r, y: 1.08 * r))
        line.closeSubpath()
        c.opacity = 0.25 + 0.40 * pow(cos(t * 3.14 + phase * 0.3), 2)
        c.stroke(
          line,
          with: .linearGradient(
            gradient, startPoint: CGPoint(x: -r, y: -r), endPoint: CGPoint(x: r, y: r)),
          lineWidth: unit / 212)
      }
    }
  }
}

struct Home: View {
  @ObservedObject var s: Workspace
  @LocalState private var x = 0.0
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  var body: some View {
    GeometryReader { g in
      ZStack {
        Color.base
        RadialGradient(
          colors: [Color(red: 0.153, green: 0.157, blue: 0.205), Color.base],
          center: UnitPoint(x: 0.5 + x * 0.04, y: 0.34), startRadius: 0,
          endRadius: g.size.width * 0.49)
        VStack(spacing: 0) {
          Silk(phase: x).frame(width: 132, height: 132).shadow(
            color: .indigo.opacity(0.34), radius: 25
          )
          .accessibilityHidden(true)
          Text("Rill").font(.system(size: 30, weight: .medium)).tracking(-1.15).padding(.top, 13)
          Button(action: { s.palette = true }) {
            HStack(spacing: 13) {
              Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
              Text("Search files or run a command…").font(.system(size: 15))
              Spacer()
              Keycap(text: "⌘ K")
            }.foregroundStyle(.white.opacity(0.61)).padding(.horizontal, 17).frame(
              width: 490, height: 54
            )
            .background(.white.opacity(0.057), in: RoundedRectangle(cornerRadius: 15))
            .overlay(
              RoundedRectangle(cornerRadius: 15).stroke(
                LinearGradient(
                  colors: [.white.opacity(0.20), .white.opacity(0.073)], startPoint: .top,
                  endPoint: .bottom))
            )
            .shadow(color: .black.opacity(0.3), radius: 16, y: 7)
          }.buttonStyle(.plain).help("Commands").padding(.top, 31)
          HStack(spacing: 16) {
            quick("doc", "Open files", "⌘O") { s.openPanel() }
            quick("link", "Open link", "⌘L") { s.promptForLink() }
            quick("folder", "Open folder", "⇧⌘O") { s.openPanel(folder: true) }
          }.padding(.top, 16)
        }.offset(y: -10).opacity(s.palette ? 0 : 1)
        VStack {
          HStack(spacing: 15) {
            Spacer()
            Menu {
              if s.recent.isEmpty { Text("No recent files") }
              ForEach(s.recent, id: \.self) { u in Button(u.lastPathComponent) { s.open([u]) } }
              Divider()
              Button("Clear History") {
                s.player.history?.clear()
                NSDocumentController.shared.clearRecentDocuments(nil)
                s.recent = []
              }
            } label: {
              Image(systemName: "clock.arrow.circlepath").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Recents")
            Tool("keyboard", "Shortcuts  ⌘/", hint: "Shortcuts") { s.shortcuts = true }
          }.padding(.trailing, 18).frame(height: 48).padding(.top, s.full ? 28 : 0).opacity(0.72)
          Spacer()
          Text("Drop video, audio or images anywhere").font(.system(size: 12)).foregroundStyle(
            .white.opacity(0.48)
          ).padding(.bottom, 23)
        }
      }.contentShape(Rectangle()).onContinuousHover { phase in
        if !reduceMotion {
          let px: Double
          if case .active(let point) = phase { px = point.x / g.size.width - 0.5 } else { px = 0 }
          withAnimation(.easeOut(duration: 0.28)) { x = px }
        }
      }
    }
  }
  func quick(_ icon: String, _ title: String, _ shortcut: String, _ run: @escaping () -> Void)
    -> some View
  {
    Button(action: run) {
      HStack(spacing: 7) {
        Image(systemName: icon).foregroundStyle(Color.ash)
        Text(title)
        if !shortcut.isEmpty {
          Text(shortcut).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
        }
      }.padding(.horizontal, 9)
    }.buttonStyle(Soft(bare: true)).help(
      icon == "link" ? "Link" : icon == "doc" ? "Open" : "Folder")
  }
}

struct Guide: View {
  @Environment(\.dismiss) var dismiss
  let rows = [
    ("Open files", "⌘ O"), ("Open link", "⌘ L"), ("Open folder", "⇧ ⌘ O"),
    ("Play or pause", "Space"),
    ("Seek 5 seconds", "←   →"), ("Seek 1 second", "⌥ ←   ⌥ →"), ("Seek 30 seconds", "⇧ ←   ⇧ →"),
    ("Previous or next frame", ",   ."), ("Volume", "↓   ↑"), ("Mute", "M"),
    ("Loop current file", "L"), ("Previous or next file", "⌘ ←   ⌘ →"), ("Picture in Picture", "P"),
    ("Full screen", "F"), ("Edit or trim", "⌘ E"), ("Set trim start or end", "I   O"),
    ("Export copy", "⌘ S"), ("Show queue", "⌘ J"), ("Return home", "⇧ ⌘ H"), ("Commands", "⌘ K"),
    ("Adjust speed", "[   ]"),
  ]
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack {
        Text("Keyboard shortcuts").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(Soft()).keyboardShortcut(.cancelAction).help(
          "Close")
      }
      ForEach(0..<10, id: \.self) { i in
        HStack(spacing: 30) {
          ForEach([i, i + 10], id: \.self) { n in
            HStack {
              Text(rows[n].0).foregroundStyle(Color.ash)
              Spacer()
              Text(rows[n].1).fontWeight(.medium)
            }.frame(width: 225)
          }
        }
      }
    }.padding(27).background(Color.panel)
  }
}

// The standalone Command Line Tools ship the State wrapper without the SwiftUI macro plugin.
typealias LocalState<Value> = SwiftUI.State<Value>

struct Keycap: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.62))
      .padding(.horizontal, 5).frame(height: 20).background(
        .white.opacity(0.042), in: RoundedRectangle(cornerRadius: 5)
      ).overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.edge))
  }
}
