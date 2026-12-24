import CoreGraphics
import Foundation

enum Kind: String {
  case video = "Video"
  case audio = "Audio"
  case image = "Image"
  static let groups: [Kind: Set<String>] = [
    .video: [
      "mp4", "m4v", "mov", "mkv", "webm", "avi", "flv", "wmv", "mpeg", "mpg", "mts", "m2ts", "3gp",
      "ogv", "ts",
    ],
    .audio: [
      "mp3", "m4a", "aac", "aif", "aiff", "wav", "caf", "flac", "ogg", "oga", "opus", "wma", "alac",
      "m4b",
    ],
    .image: [
      "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp", "bmp", "gif", "avif", "jxl",
    ],
  ]
  init?(_ url: URL) {
    guard
      let kind = Self.groups.first(where: { $0.value.contains(url.pathExtension.lowercased()) })?
        .key
    else { return nil }
    self = kind
  }
  var symbol: String {
    switch self {
    case .video: "film"
    case .image: "photo"
    case .audio: "waveform"
    }
  }
}

struct Problem: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum Queue {
  static func files(_ roots: [URL]) throws -> [URL] {
    let manager = FileManager.default
    var result = [URL]()
    var seen = Set<URL>()
    for root in roots where root.isFileURL {
      var folder: ObjCBool = false
      guard manager.fileExists(atPath: root.path, isDirectory: &folder) else {
        throw Problem("Can’t find \(root.lastPathComponent). It may have moved.")
      }
      var entries = [root]
      if folder.boolValue {
        entries = try manager.contentsOfDirectory(
          at: root, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        entries.sort {
          $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
      }
      for file in entries where Kind(file) != nil {
        let url = file.standardizedFileURL
        if seen.insert(url).inserted,
          try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        {
          result.append(url)
        }
      }
    }
    if result.isEmpty {
      throw Problem(
        "No supported media found. Choose a video, audio file, image, or a folder containing them.")
    }
    return result
  }
}

struct Cut: Equatable {
  let duration: Double
  private(set) var start: Double = 0
  private(set) var end: Double
  var length: Double { end - start }
  init(duration: Double) {
    self.duration = duration
    end = duration
  }
  mutating func moveStart(to value: Double) { start = max(0, min(end - 0.1, value)) }
  mutating func moveEnd(to value: Double) { end = min(duration, max(start + 0.1, value)) }
}

struct Crop: Equatable {
  var ratio: Double = 0
  var scale: Double = 1
  var x: Double = 0.5
  var y: Double = 0.5
  func rect(in size: CGSize) -> CGRect {
    let r: CGFloat = ratio > 0 ? CGFloat(ratio) : size.width / size.height
    let w = min(size.width, size.height * r) * CGFloat(scale)
    let h = min(size.height, size.width / r) * CGFloat(scale)
    let width = max(1, w.rounded())
    let height = max(1, h.rounded())
    let left = ((size.width - width) * CGFloat(x)).rounded()
    let top = ((size.height - height) * CGFloat(y)).rounded()
    return CGRect(x: left, y: top, width: width, height: height)
  }
}

func stamp(_ value: Double, precise: Bool = false) -> String {
  let v = value.isFinite ? max(0, value) : 0
  let s = Int(v)
  let time =
    s >= 3600
    ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    : String(format: "%d:%02d", s / 60, s % 60)
  return precise ? time + String(format: ".%02d", Int(v * 100) % 100) : time
}

enum Output {
  static func check(_ url: URL) throws {
    if FileManager.default.fileExists(atPath: url.path) {
      throw Problem("Choose a new name to keep the existing file intact.")
    }
  }
  static func write(to url: URL, _ generate: (URL) throws -> Void) throws {
    try check(url)
    let temporary = url.deletingLastPathComponent().appendingPathComponent(
      ".rill-" + UUID().uuidString
    ).appendingPathExtension(url.pathExtension)
    defer {
      if FileManager.default.fileExists(atPath: temporary.path) {
        do { try FileManager.default.removeItem(at: temporary) } catch {
          NSLog("Cleanup failed: %@", error.localizedDescription)
        }
      }
    }
    try generate(temporary)
    try FileManager.default.moveItem(at: temporary, to: url)
  }
}

struct Seeker {
  var pending: Double?
  mutating func jump(_ delta: Double, from position: Double, within range: ClosedRange<Double>) {
    pending = max(range.lowerBound, min(range.upperBound, (pending ?? position) + delta))
  }
}
