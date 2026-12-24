import AVFoundation
import AppKit
import CoreImage

struct Adjustments: Equatable {
  var turns = 0
  var mirror = false
  var brightness = 0.0
  var saturation = 1.0
  var contrast = 1.0
  var crop = Crop()
  static let context = CIContext()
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

/// Each operation owns one child. Never invoke a shell with user-supplied paths.
final class Conversion {
  let process = Process()
  private let lock = NSLock()
  private var cancelled = false
  func cancel() {
    lock.withLock {
      cancelled = true
      if process.isRunning { process.terminate() }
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
      process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
      process.arguments = args + [dest.path]
      let pipe = Pipe()
      process.standardError = pipe
      try lock.withLock {
        if cancelled { throw CancellationError() }
        guard FileManager.default.isExecutableFile(atPath: process.executableURL!.path) else {
          throw Problem(
            "FFmpeg is missing from /opt/homebrew/bin. Install it with Homebrew to use this feature."
          )
        }
        try process.run()
      }
      let errors = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      if lock.withLock({ cancelled }) { throw CancellationError() }
      guard process.terminationStatus == 0 else {
        let detail = String(decoding: errors.prefix(320), as: UTF8.self)
        throw Problem("Couldn’t process \(source.lastPathComponent).\n" + detail)
      }
    }
  }
}
