import SwiftUI

struct SpaceHandoff {
  enum Action { case start, stop, none }
  private var away = false
  private var ownsWindow = false
  mutating func update(away: Bool, playing: Bool, floating: Bool) -> Action {
    guard away != self.away else { return .none }
    self.away = away
    if away {
      ownsWindow = playing && !floating
      return ownsWindow ? .start : .none
    }
    defer { ownsWindow = false }
    return ownsWindow && floating ? .stop : .none
  }
}

enum Directive: Equatable {
  case go(Double)
  case jump(Double)
  case trim(Double, Double)
  case rate(Float)
  init?(_ raw: String) {
    let q = raw.lowercased().replacingOccurrences(of: " ", with: "")
    if q.hasPrefix("trim") {
      let parts = q.dropFirst(4).split(separator: "-", omittingEmptySubsequences: false)
      guard parts.count == 2, let a = Self.seconds(String(parts[0])),
        let b = Self.seconds(String(parts[1])), a + 0.1 <= b
      else { return nil }
      self = .trim(a, b)
    } else if q.hasSuffix("x") || q.hasSuffix("×"), let speed = Float(q.dropLast()),
      (0.1...20).contains(speed)
    {
      self = .rate(speed)
    } else if q.hasPrefix("-") || q.hasPrefix("+") {
      guard let delta = Self.seconds(String(q.dropFirst())) else { return nil }
      self = .jump(q.hasPrefix("-") ? -delta : delta)
    } else if let seconds = Self.seconds(q) {
      self = .go(seconds)
    } else {
      return nil
    }
  }
  private static func seconds(_ value: String) -> Double? {
    let fields = value.split(separator: ":", omittingEmptySubsequences: false)
    guard fields.count <= 3 else { return nil }
    var t = 0.0
    for (i, f) in fields.enumerated() {
      guard f.allSatisfy({ $0.isNumber || $0 == "." }), let number = Double(f), number.isFinite,
        number >= 0, i == 0 || number < 60
      else { return nil }
      t = t * 60 + number
    }
    return t < 10_000_000 ? t : nil
  }
}

struct ActionItem {
  let symbol: String, title: String, shortcut: String
  var run: () -> Void
  init(_ symbol: String, _ title: String, _ shortcut: String = "", run: @escaping () -> Void) {
    self.symbol = symbol
    self.title = title
    self.shortcut = shortcut
    self.run = run
  }
}

extension Workspace {
  func commands(_ raw: String) -> [ActionItem] {
    let q = raw.trimmingCharacters(in: .whitespaces)
    if enteringLink || q.lowercased().hasPrefix("https://") {
      guard let link = MediaLink(q) else { return [] }
      return [
        ActionItem("play.circle", "Play from " + link.host) {
          self.openLink(link)
        }
      ]
    }
    if player.ready, q.lowercased().hasPrefix("speed "), let v = Float(q.dropFirst(6)),
      (0.1...20).contains(v)
    {
      return [ActionItem("speedometer", "Set speed to \(v.formatted())×") { self.player.speed = v }]
    }
    if player.ready, let instruction = Directive(q) {
      switch instruction {
      case .go(let t):
        if t > player.cut.duration { return [] }
        return [ActionItem("clock", "Jump to " + stamp(t, precise: true)) { self.player.seek(t) }]
      case .jump(let t):
        return [
          ActionItem(
            "arrow.left.arrow.right",
            "Seek \(t<0 ? "back" : "forward") \(abs(t).formatted()) seconds"
          ) { self.jump(t) }
        ]
      case .rate(let v):
        return [
          ActionItem("speedometer", "Set speed to \(v.formatted())×") { self.player.speed = v }
        ]
      case .trim(let a, let b):
        if online || b > player.cut.duration { return [] }
        return [
          ActionItem(
            "scissors", "Trim from " + stamp(a, precise: true) + " to " + stamp(b, precise: true)
          ) {
            self.edit(true)
            self.player.cut = Cut(duration: self.player.cut.duration)
            self.player.cut.moveEnd(to: b)
            self.player.cut.moveStart(to: a)
            self.player.seek(a)
          }
        ]
      }
    }
    var items: [ActionItem] = []
    if kind == .video && player.ready {
      items.append(
        ActionItem(
          "pip.enter", player.floating ? "Exit Picture in Picture" : "Picture in Picture", "P"
        ) { self.player.togglePiP() })
      items.append(
        ActionItem(
          "macwindow", autoPip ? "Turn off automatic PiP" : "Turn on automatic PiP", "Spaces"
        ) { self.autoPip.toggle() })
    }
    if canEdit {
      items.append(
        ActionItem(
          kind == .image ? "slider.horizontal.3" : "scissors",
          editing ? "Cancel edits" : kind == .image ? "Edit image" : "Trim media", "⌘ E"
        ) { self.edit(!self.editing) })
      items.append(ActionItem("square.and.arrow.up", "Export a copy", "⌘ S") { self.export() })
    }
    if current != nil {
      if !online {
        items.append(
          ActionItem("list.bullet", sidebar ? "Hide queue" : "Show queue", "⌘ J") {
            self.sidebar.toggle()
          })
      }
      items.append(ActionItem("house", "Go home", "⇧ ⌘ H") { self.home() })
    }
    items.append(ActionItem("doc.badge.plus", "Open files", "⌘ O") { self.openPanel() })
    items.append(ActionItem("link", "Open link", "⌘ L") { self.promptForLink() })
    items.append(ActionItem("folder", "Open folder", "⇧ ⌘ O") { self.openPanel(folder: true) })
    items.append(ActionItem("keyboard", "Keyboard shortcuts", "⌘ /") { self.shortcuts = true })
    if player.ready {
      items.append(
        ActionItem("speedometer", "Playback speed  ·  0.1–20×", "[   ]") {
          self.palette = true
          self.query = "speed "
        })
      items.append(
        ActionItem("repeat.1", player.looping ? "Disable loop" : "Loop playback", "L") {
          self.player.looping.toggle()
        })
      items.append(ActionItem("speaker.wave.2", "Toggle mute", "M") { self.player.muted.toggle() })
      items.append(
        ActionItem("arrow.up.left.and.arrow.down.right", "Toggle full screen", "F") {
          self.window?.toggleFullScreen(nil)
        })
    }
    for url in files where url != current {
      items.append(
        ActionItem(Kind(url)?.symbol ?? "doc", url.lastPathComponent, "Queue") { self.select(url) })
    }
    for url in recent where !files.contains(url) {
      items.append(ActionItem("clock", url.lastPathComponent, "Recent") { self.open([url]) })
    }
    return items.filter {
      q.isEmpty || $0.title.localizedCaseInsensitiveContains(q)
        || (q.lowercased() == "pip" && $0.symbol == "pip.enter")
    }
  }
  func paletteKey(_ code: UInt16) -> Bool {
    let options = commands(query)
    switch code {
    case 53: palette = false
    case 125: row = min(row + 1, max(0, options.count - 1))
    case 126: row = max(0, row - 1)
    case 36, 76: if options.indices.contains(row) { choose(options[row]) }
    default: return false
    }
    return true
  }
  func choose(_ item: ActionItem) {
    palette = false
    Task {
      await Task.yield()
      item.run()
    }
  }
}

typealias FieldFocus = SwiftUI.FocusState
struct Palette: View {
  @ObservedObject var s: Workspace
  @FieldFocus private var focus: Bool
  var body: some View {
    let items = s.commands(s.query)
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "magnifyingglass").foregroundStyle(Color.ash)
        TextField(
          s.enteringLink
            ? "Paste a direct HTTPS video or audio link" : "Search files, links and commands",
          text: $s.query
        ).textFieldStyle(.plain).font(
          .system(size: 16)
        ).focused($focus).onChange(of: s.query) { _, _ in s.row = 0 }
        Keycap(text: "esc")
      }.padding(.horizontal, 20).frame(height: 58)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 2) {
            if items.isEmpty {
              Text(
                s.enteringLink || s.query.contains("://")
                  ? "Use a direct link ending in .mp4, .mp3 or another media format."
                  : "No matching commands"
              ).foregroundStyle(Color.ash).padding(24)
            }
            ForEach(items.indices, id: \.self) { n in
              let item = items[n]
              Button(action: { s.choose(item) }) {
                HStack(spacing: 11) {
                  Image(systemName: item.symbol).frame(width: 20).foregroundStyle(Color.ash)
                  Text(item.title).lineLimit(1).truncationMode(.middle)
                  Spacer()
                  if !item.shortcut.isEmpty {
                    Text(item.shortcut).font(.system(size: 12)).foregroundStyle(Color.ash)
                  }
                }.padding(.horizontal, 12).frame(height: 36).background(
                  .white.opacity(s.row == n ? 0.095 : 0), in: RoundedRectangle(cornerRadius: 8)
                ).contentShape(Rectangle())
              }.buttonStyle(.plain).help("Run").onHover { if $0 { s.row = n } }.id(n)
            }
          }.padding(7)
        }.frame(height: CGFloat(min(7, max(2, items.count)) * 38 + 14))
          .onChange(of: s.row) { _, row in proxy.scrollTo(row) }
      }
      Divider()
      HStack {
        Text(
          s.enteringLink
            ? "MP4   ·   MOV   ·   MP3   ·   HLS on demand"
            : s.player.ready ? "Try  1:20   ·   +15   ·   1.5x   ·   trim 5-12" : "↑ ↓   Navigate")
        Spacer()
        Text("Run   ↵")
      }.foregroundStyle(Color.ash).font(.system(size: 12)).padding(.horizontal, 19).frame(
        height: 39)
    }.frame(width: 530).background(Color.panel).clipShape(RoundedRectangle(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.14)))
      .shadow(color: .black.opacity(0.55), radius: 50, y: 18).task {
        await Task.yield()
        focus = true
      }
  }
}
