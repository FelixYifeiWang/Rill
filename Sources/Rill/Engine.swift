import AVFoundation
import AppKit
import CoreImage
import ImageIO

// Keep the original lazy until export. Decode a display-sized raster for interaction.
struct Photo {
  private let source: CGImageSource
  let size: CGSize
  var original: CIImage {
    CIImage(cgImageSource: source, index: 0, options: [.applyOrientationProperty: true])
  }
  let raster: CGImage
  let limit: Int

  init?(_ url: URL, limit: Int) {
    guard let input = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetCount(input) > 0,
      let metadata = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
      let width = metadata[kCGImagePropertyPixelWidth] as? Int,
      let height = metadata[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
    else { return nil }
    source = input
    let rotated = (metadata[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
    size = rotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    self.limit = limit
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: limit,
    ]
    if let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary) {
      raster = image
    } else if let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
      let bitmap = Adjustments().preview(image)
    {
      raster = bitmap
    } else {
      return nil
    }
  }
  func preview(_ settings: Adjustments) -> CGImage? {
    if settings == Adjustments() { return raster }
    return settings.preview(CIImage(cgImage: raster))
  }
}

struct Adjustments: Equatable {
  var turns = 0
  var mirror = false
  var brightness = 0.0
  var saturation = 1.0
  var contrast = 1.0
  var crop = Crop()
  static let context = CIContext(options: [.cacheIntermediates: false])
  func outputSize(_ original: CGSize) -> CGSize {
    let size =
      turns.isMultiple(of: 2) ? original : CGSize(width: original.height, height: original.width)
    return crop.rect(in: size).size
  }
  func render(_ image: CIImage) -> CIImage {
    var result = image.oriented([.up, .right, .down, .left][turns % 4])
    if mirror { result = result.oriented(.upMirrored) }
    let frame = crop.rect(in: result.extent.size)
    let region = CGRect(
      x: result.extent.minX + frame.minX, y: result.extent.maxY - frame.maxY, width: frame.width,
      height: frame.height)
    return result.cropped(to: region)
      .transformed(by: CGAffineTransform(translationX: -region.minX, y: -region.minY))
      .applyingFilter(
        "CIColorControls",
        parameters: [
          kCIInputBrightnessKey: brightness, kCIInputSaturationKey: saturation,
          kCIInputContrastKey: contrast,
        ])
  }
  func save(_ image: CIImage, to url: URL) throws {
    let output = render(image)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    try Output.write(to: url) { dest in
      if url.pathExtension.lowercased() == "png" {
        try Self.context.writePNGRepresentation(
          of: output, to: dest, format: .RGBA8, colorSpace: space)
      } else {
        let opaque = output.composited(over: CIImage(color: .white).cropped(to: output.extent))
        try Self.context.writeJPEGRepresentation(
          of: opaque, to: dest, colorSpace: space,
          options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95]
        )
      }
    }
  }
  func preview(_ image: CIImage) -> CGImage? {
    let result = render(image)
    let factor = min(1, 4096 / max(result.extent.width, result.extent.height))
    let scaled = result.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
    return Self.context.createCGImage(scaled, from: scaled.extent)
  }
}

/// Each operation owns at most one active child. Never invoke a shell with user-supplied paths.
final class Conversion {
  private var active: Process?
  private let lock = NSLock()
  private var cancelled = false
  func cancel() {
    lock.withLock {
      cancelled = true
      if let active, active.isRunning { active.terminate() }
    }
  }
  func run(_ source: URL, to url: URL, cut: Cut? = nil, silent: Bool = false, gain: Double = 0)
    throws
  {
    try Output.write(to: url) { dest in
      let ext = url.pathExtension.lowercased()
      var args = [
        "-hide_banner", "-nostdin", "-loglevel", "error", "-n", "-protocol_whitelist", "file",
      ]
      if let cut { args += ["-ss", String(cut.start)] }
      args += ["-i", source.path]
      if let cut { args += ["-t", String(cut.length)] }
      switch ext {
      case "mp4":
        args += [
          "-map", "0:V:0", "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-c:v", "libx264", "-preset",
          "veryfast", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        ]
        args += silent ? ["-an"] : ["-map", "0:a:0?", "-c:a", "aac", "-b:a", "192k"]
      case "png": args += ["-frames:v", "1", "-update", "1"]
      case "wav": args += ["-vn", "-map", "0:a:0", "-c:a", "pcm_s16le"]
      default: args += ["-vn", "-map", "0:a:0", "-c:a", "aac", "-b:a", "192k"]
      }
      if gain != 0 { args += ["-af", "volume=\(gain)dB"] }
      try execute("ffmpeg", args + [dest.path], source: source)
    }
  }

  // Only temporary playback copies may use packet copying. Exports always honor
  // the exact cut, filters and gain via the encoder above.
  func prepareVideo(_ source: URL, to destination: URL) throws -> Bool {
    try Output.check(destination)
    do {
      let data = try execute(
        "ffprobe",
        [
          "-v", "error", "-protocol_whitelist", "file", "-show_entries",
          "stream=codec_type,codec_name,pix_fmt:stream_disposition=attached_pic",
          "-of", "json", source.path,
        ], source: source)
      let decoder = JSONDecoder()
      decoder.keyDecodingStrategy = .convertFromSnakeCase
      let streams = try decoder.decode(Probe.self, from: data).streams
      let video = streams.first { $0.codecType == "video" && $0.disposition?["attached_pic"] != 1 }
      if let codec = video?.codecName, let pixel = video?.pixFmt,
        (codec == "h264" && pixel == "yuv420p")
          || (codec == "hevc" && ["yuv420p", "yuv420p10le"].contains(pixel))
      {
        let audio = streams.first { $0.codecType == "audio" }
        try Output.write(to: destination) { dest in
          var args = [
            "-v", "error", "-nostdin", "-n", "-protocol_whitelist", "file",
            "-i", source.path, "-map", "0:V:0", "-c:v", "copy",
          ]
          if codec == "hevc" { args += ["-tag:v", "hvc1"] }
          if let audio {
            args += ["-map", "0:a:0"]
            args += audio.codecName == "aac" ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"]
          }
          try execute("ffmpeg", args + [dest.path], source: source)
        }
        return true
      }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      NSLog("Rill: Stream copy unavailable, retrying with the encoder.")
    }
    try run(source, to: destination)
    return false
  }

  private struct Probe: Decodable {
    struct Stream: Decodable {
      let codecName, codecType, pixFmt: String?
      let disposition: [String: Int]?
    }
    let streams: [Stream]
  }

  @discardableResult
  private func execute(_ tool: String, _ args: [String], source: URL) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/" + tool)
    process.arguments = args
    let pipe = Pipe()
    if tool == "ffprobe" {
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
    } else {
      process.standardError = pipe
    }
    try lock.withLock {
      if cancelled { throw CancellationError() }
      guard FileManager.default.isExecutableFile(atPath: process.executableURL!.path) else {
        throw Problem(
          "FFmpeg is missing from /opt/homebrew/bin. Install it with Homebrew to use this feature.")
      }
      try process.run()
      active = process
    }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try lock.withLock {
      active = nil
      if cancelled { throw CancellationError() }
    }
    guard process.terminationStatus == 0 else {
      let detail = String(decoding: output.prefix(320), as: UTF8.self)
      throw Problem("Couldn’t process \(source.lastPathComponent).\n" + detail)
    }
    return output
  }
}
