import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1])
func paint(_ size: Int) throws -> Data {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  let context = NSGraphicsContext(bitmapImageRep: bitmap)!
  NSGraphicsContext.current = context
  let g = context.cgContext
  g.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
  let rect = CGRect(x: 85, y: 85, width: 854, height: 854)
  let mask = NSBezierPath(roundedRect: rect, xRadius: 196, yRadius: 196)
  g.saveGState()
  g.setShadow(
    offset: CGSize(width: 0, height: -12), blur: 28,
    color: NSColor.black.withAlphaComponent(0.27).cgColor)
  NSColor.black.setFill()
  mask.fill()
  g.restoreGState()
  mask.addClip()
  // Flat, even rows keep the subtle gradient compressible without dithering.
  g.saveGState()
  g.setShouldAntialias(false)
  for row in 0..<size {
    let t = CGFloat(row) / CGFloat(size)
    g.setFillColor(
      red: 0.048 + 0.082 * t, green: 0.045 + 0.065 * t, blue: 0.07 + 0.14 * t, alpha: 1)
    g.fill(CGRect(x: 0, y: t * 1024, width: 1024, height: 1024 / CGFloat(size)))
  }
  g.restoreGState()
  for i in 0..<46 {
    g.saveGState()
    g.translateBy(x: 498, y: 512)
    let t = CGFloat(i) / 45
    g.rotate(by: (t - 0.5) * 0.94)
    let r = 650 * (0.44 - 0.155 * t + 0.022 * sin(t * 6.28))
    g.move(to: CGPoint(x: -0.72 * r, y: -0.63 * r))
    g.addCurve(
      to: CGPoint(x: -0.13 * r, y: -0.97 * r), control1: CGPoint(x: -0.72 * r, y: -1.08 * r),
      control2: CGPoint(x: -0.50 * r, y: -1.19 * r))
    g.addLine(to: CGPoint(x: 0.97 * r, y: -0.32 * r))
    g.addCurve(
      to: CGPoint(x: 0.97 * r, y: 0.32 * r), control1: CGPoint(x: 1.34 * r, y: -0.11 * r),
      control2: CGPoint(x: 1.34 * r, y: 0.11 * r))
    g.addLine(to: CGPoint(x: -0.13 * r, y: 0.97 * r))
    g.addCurve(
      to: CGPoint(x: -0.72 * r, y: 0.63 * r), control1: CGPoint(x: -0.50 * r, y: 1.19 * r),
      control2: CGPoint(x: -0.72 * r, y: 1.08 * r))
    g.closePath()
    g.setStrokeColor(
      NSColor(srgbRed: 0.97 - 0.28 * t, green: 0.98 - 0.24 * t, blue: 1, alpha: 0.79).cgColor)
    g.setLineWidth(size < 128 ? 9 : 4.8)
    g.strokePath()
    g.restoreGState()
  }
  context.flushGraphics()
  NSGraphicsContext.restoreGraphicsState()
  return bitmap.representation(using: .png, properties: [:])!
}
for i in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let name = "icon_\(i)x\(i)" + (scale == 2 ? "@2x" : "") + ".png"
    try paint(i * scale).write(to: destination.appendingPathComponent(name))
  }
}
