import AVFoundation
// Build via Tools/benchmark.sh. This is a separate executable, never part of the app.
import AppKit
import SwiftUI

@main @MainActor
struct Benchmark {
  static func now() -> Double { ProcessInfo.processInfo.systemUptime }
  static func cpu() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(
      usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
  }
  static func report(_ metric: String, _ value: Double) {
    print(metric, String(format: "%.3f", value))
    fflush(stdout)
  }
  static func waitFor(_ condition: () -> Bool) async throws {
    let start = now()
    while !condition() {
      if now() - start > 45 { throw Problem("Timed out waiting for benchmark") }
      try await Task.sleep(for: .milliseconds(2))
    }
  }
  static func main() async throws {
    let start = now()
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.finishLaunching()
    let s = Workspace()
    let p = s.player
    let host = NSHostingView(rootView: WindowContent(s: s, p: p))
    host.sizingOptions = []
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1020, height: 670), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.layoutIfNeeded()
    window.displayIfNeeded()
    report("home_setup_ms", (now() - start) * 1000)
    if CommandLine.arguments.count < 2 { return }
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    let url = folder.appendingPathComponent("Source.mp4")
    p.muted = true
    s.files = [url]
    var changes = 0
    let watch = p.objectWillChange.sink { changes += 1 }
    let open = now()
    s.select(url)
    try await waitFor { p.ready || p.failure != nil }
    if let failure = p.failure { throw Problem(failure) }
    report("native_ready_ms", (now() - open) * 1000)
    try await Task.sleep(for: .milliseconds(500))
    for idle in [false, true] {
      s.idle = idle
      let label = idle ? "hidden" : "visible"
      let began = now()
      changes = 0
      let cpuStart = cpu()
      let t = p.av.currentTime().seconds
      // Force AppKit to process pending layout in the offscreen test window.
      for _ in 0..<90 {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(16))
      }
      let elapsed = now() - began
      guard p.av.currentTime().seconds - t > 1 else { throw Problem("Playback did not advance") }
      report(label + "_cpu_pct", 100 * (cpu() - cpuStart) / elapsed)
      report(label + "_player_events_s", Double(changes) / elapsed)
    }
    p.pause()
    var times: [Double] = []
    for point in [4.0, 14.5, 25.0, 3.25, 28.0, 6.5, 12.25, 31.0, 9.25, 21.0] {
      let began = now()
      p.seek(point)
      try await waitFor { abs(p.av.currentTime().seconds - point) < 0.02 }
      times.append((now() - began) * 1000)
    }
    report("seek_clock_ms", times.sorted()[5])
    let rapid = now()
    for _ in 0..<6 { p.jump(-1) }
    try await waitFor { abs(p.av.currentTime().seconds - 15) < 0.02 }
    report("burst_ms", (now() - rapid) * 1000)
    p.stop()
    withExtendedLifetime(watch) {}
    let mkv = folder.appendingPathComponent("Source.mkv")
    let openMKV = now()
    p.open(mkv, autoplay: false)
    try await waitFor { p.ready || p.failure != nil }
    if let failure = p.failure { throw Problem(failure) }
    report("mkv_ready_ms", (now() - openMKV) * 1000)
    guard abs(p.cut.duration - 36) < 0.25 else { throw Problem("Incorrect duration") }
    p.stop()
    let photo = folder.appendingPathComponent("Large.jpg")
    let photoStart = now()
    s.select(photo)
    try await waitFor { s.preview != nil || p.failure != nil }
    guard let preview = s.preview else { throw Problem("Cannot decode photo") }
    report("photo_ms", (now() - photoStart) * 1000)
    report("photo_preview_width", Double(preview.width))
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    report("peak_rss_mb", Double(usage.ru_maxrss) / 1e6)
    s.home()
    window.close()
  }
}
