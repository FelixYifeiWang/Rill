import SwiftUI

@main
@MainActor final class Rill: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let space = Workspace()
  var window: NSWindow!
  var monitor: Any?
  private var spaceCheck: Task<Void, Never>?
  @objc func changedSpace(_ note: Notification) {
    spaceCheck?.cancel()
    spaceCheck = Task {
      try? await Task.sleep(for: .milliseconds(180))
      if !Task.isCancelled {
        space.spaceChanged()
        space.updateCursor()
      }
    }
  }
  func windowDidChangeOcclusionState(_ notification: Notification) { changedSpace(notification) }
  func windowDidResignKey(_ notification: Notification) {
    space.restoreCursor()
    space.pointerDown = false
    space.hoveringHeader = false
    space.hoveringTransport = false
  }
  func windowDidBecomeKey(_ notification: Notification) { space.updateCursor() }
  func applicationWillResignActive(_ notification: Notification) { space.restoreCursor() }
  func applicationDidBecomeActive(_ notification: Notification) { space.updateCursor() }
  func windowWillExitFullScreen(_ notification: Notification) {
    space.full = false
    space.restoreCursor()
    space.spaceChanged()
  }
  static func main() {
    let app = NSApplication.shared
    let delegate = Rill()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationWillFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1020, height: 670),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "Rill"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.acceptsMouseMovedEvents = true
    window.backgroundColor = NSColor(white: 0.07, alpha: 1)
    window.delegate = self
    window.minSize = NSSize(width: 820, height: 520)
    window.collectionBehavior.insert(.fullScreenPrimary)
    space.window = window
    space.player.history = ResumeHistory(defaults: .standard)
    space.player.mainWindow = window
    space.recent = NSDocumentController.shared.recentDocumentURLs
    let host = NSHostingView(rootView: WindowContent(s: space, p: space.player))
    host.sizingOptions = []
    window.contentView = host
    window.center()
    window.setFrameAutosaveName("RillMain")
    menus()
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(changedSpace(_:)),
      name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .keyDown, .mouseMoved, .leftMouseDown, .leftMouseUp,
    ]) {
      [weak self] event in
      guard let self else { return event }
      if event.type == .leftMouseUp {
        self.space.pointerDown = false
        return event
      }
      guard self.window.isKeyWindow, self.window.attachedSheet == nil,
        NSApp.modalWindow == nil
      else { return event }
      if event.type != .keyDown {
        if event.window === self.window && self.space.immersive {
          if event.type == .leftMouseDown {
            self.space.pointerDown = true
          } else {
            // AppKit controls can consume mouse-up in their own tracking loop.
            if self.space.pointerDown && NSEvent.pressedMouseButtons & 1 == 0 {
              self.space.pointerDown = false
            } else {
              self.space.wake()
            }
          }
        }
        return event
      }
      return self.key(event) ? nil : event
    }
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    window?.makeKeyAndOrderFront(nil)
    space.open(urls)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ notification: Notification) {
    space.restoreCursor()
    space.job?.cancel()
    space.player.stop()
  }
  func windowDidEnterFullScreen(_ notification: Notification) {
    space.full = true
    if space.kind == .video { space.sidebar = false }
    space.playbackChanged()
  }
  func windowDidExitFullScreen(_ notification: Notification) {
    space.full = false
    space.wake()
  }
  func key(_ event: NSEvent) -> Bool {
    if space.palette { return space.paletteKey(event.keyCode) }
    guard space.current != nil, space.job == nil,
      !event.modifierFlags.contains(.command),
      !event.modifierFlags.contains(.control)
    else { return false }
    let step = Workspace.interval(
      shift: event.modifierFlags.contains(.shift), option: event.modifierFlags.contains(.option))
    let p = space.player
    switch event.keyCode {
    case 123, 124: space.jump(event.keyCode == 123 ? -step : step)
    case 125, 126:
      p.volume = max(0, min(1, p.volume + (event.keyCode == 125 ? -0.05 : 0.05)))
      space.show("Volume   \(Int((p.volume*100).rounded()))%")
    case 49: if !event.isARepeat { p.toggle() }
    case 53:
      if space.editing {
        space.edit(false)
      } else if space.full {
        window.toggleFullScreen(nil)
      } else if space.sidebar {
        space.sidebar = false
      } else {
        return false
      }
    default:
      switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
      case "[", "]":
        let change: Float = event.charactersIgnoringModifiers == "[" ? -1 : 1
        p.speed = min(20, max(0.1, ((p.speed * 10).rounded() + change) / 10))
        space.show(String(format: "%g×", p.speed))
      case "\\":
        p.speed = 1
        space.show("1×")
      case "m":
        p.muted.toggle()
        space.show(p.muted ? "Muted" : "Sound on")
      case "l":
        p.looping.toggle()
        space.show(p.looping ? "Loop on" : "Loop off")
      case "p" where space.kind == .video: p.togglePiP()
      case "f": window.toggleFullScreen(nil)
      case "," where space.kind == .video: p.step(-1)
      case "." where space.kind == .video: p.step(1)
      case "i" where p.trimming: space.mark(start: true)
      case "o" where p.trimming: space.mark(start: false)
      case "0"..."9":
        if let digit = Int(event.charactersIgnoringModifiers ?? "") {
          p.seek(p.cut.duration * Double(digit) / 10)
        }
      default: return false
      }
    }
    return true
  }
  func menus() {
    let main = NSMenu()
    func menu(_ name: String) -> NSMenu {
      let item = NSMenuItem()
      main.addItem(item)
      let menu = NSMenu(title: name)
      item.submenu = menu
      return menu
    }
    func command(
      _ menu: NSMenu, _ title: String, _ key: String, _ tag: Int,
      _ flags: NSEvent.ModifierFlags = .command
    ) {
      let item = menu.addItem(
        withTitle: title, action: #selector(performItem(_:)), keyEquivalent: key)
      item.target = self
      item.tag = tag
      item.keyEquivalentModifierMask = flags
    }
    let app = menu("Rill")
    app.addItem(
      withTitle: "About Rill", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
      keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(
      withTitle: "Hide Rill", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "Quit Rill", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = menu("File")
    command(file, "Open Files…", "o", 1)
    command(file, "Open Link…", "l", 16)
    command(file, "Open Folder…", "o", 2, [.shift, .command])
    command(file, "Add to Queue…", "o", 3, [.option, .command])
    file.addItem(.separator())
    command(file, "Edit Media", "e", 4)
    command(file, "Export Copy…", "s", 5)
    command(file, "Return Home", "h", 6, [.shift, .command])
    file.addItem(
      withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = menu("Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    for (title, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
      edit.addItem(
        withTitle: title,
        action: Selector(
          title.replacingOccurrences(of: " ", with: "").prefix(1).lowercased()
            + title.replacingOccurrences(of: " ", with: "").dropFirst() + ":"), keyEquivalent: key)
    }
    let view = menu("View")
    command(view, "Commands…", "k", 15)
    command(view, "Show or Hide Queue", "j", 7)
    command(view, "Picture in Picture", "p", 8, [.command, .option])
    command(view, "Toggle Full Screen", "f", 9, [.command, .control])
    let play = menu("Playback")
    command(play, "Play or Pause", " ", 10, [])
    command(play, "Previous File", String(UnicodeScalar(NSLeftArrowFunctionKey)!), 11)
    command(play, "Next File", String(UnicodeScalar(NSRightArrowFunctionKey)!), 12)
    let help = menu("Help")
    command(help, "Keyboard Shortcuts", "/", 13)
    NSApp.mainMenu = main
  }
  @objc func performItem(_ item: NSMenuItem) {
    guard space.job == nil, window.attachedSheet == nil, NSApp.modalWindow == nil else { return }
    if item.tag != 15 { space.palette = false }
    switch item.tag {
    case 1: space.openPanel()
    case 2: space.openPanel(folder: true)
    case 3: space.openPanel(add: true)
    case 4: space.edit(!space.editing)
    case 5: space.export()
    case 6: space.home()
    case 7: if !space.online && !space.editing { space.sidebar.toggle() }
    case 8: if space.kind == .video && space.player.ready { space.player.togglePiP() }
    case 9: window.toggleFullScreen(nil)
    case 10: space.player.toggle()
    case 11: space.move(-1)
    case 12: space.move(1)
    case 13: space.shortcuts = true
    case 15: space.palette.toggle()
    case 16: space.promptForLink()
    default: break
    }
  }
}
