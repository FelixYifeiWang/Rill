import AppKit

struct FloatingPlacement: Codable {
  private static let key = "floatingPlacement"
  let displayID: UInt32
  let longSide: CGFloat
  let anchor: CGPoint

  init(frame: CGRect, screen: CGRect, displayID: UInt32) {
    self.displayID = displayID
    longSide = max(frame.width, frame.height)
    let area = FloatingLayout.area(screen)
    func fraction(_ offset: CGFloat, _ travel: CGFloat) -> CGFloat {
      travel > 0 ? min(1, max(0, offset / travel)) : 0.5
    }
    anchor = CGPoint(
      x: fraction(frame.minX - area.minX, area.width - frame.width),
      y: fraction(frame.minY - area.minY, area.height - frame.height))
  }

  func save(in defaults: UserDefaults = .standard) {
    do {
      defaults.set(try JSONEncoder().encode(self), forKey: Self.key)
    } catch { NSLog("Could not save PiP placement: %@", error.localizedDescription) }
  }

  static func load(from defaults: UserDefaults = .standard) -> Self? {
    guard let data = defaults.data(forKey: key) else { return nil }
    do {
      let value = try JSONDecoder().decode(Self.self, from: data)
      guard value.longSide > 0, (0...1).contains(value.anchor.x), (0...1).contains(value.anchor.y)
      else { return nil }
      return value
    } catch {
      NSLog("Could not restore PiP placement: %@", error.localizedDescription)
      return nil
    }
  }
}

enum FloatingLayout {
  typealias Edge = NSCursor.FrameResizePosition
  static func area(_ screen: CGRect) -> CGRect { screen.insetBy(dx: 20, dy: 20) }

  static func frame(video: CGSize, screen: CGRect, saved: FloatingPlacement? = nil) -> CGRect {
    let ratio: CGFloat = video.width > 0 && video.height > 0 ? video.width / video.height : 16.0 / 9
    let area = area(screen)
    let target =
      saved.map { $0.longSide * min(1, ratio) }
      ?? min(screen.width * 0.5, screen.height * 0.7 * ratio)
    let width = min(max(minWidth(ratio), target), area.width, area.height * ratio)
    let height = width / ratio
    let anchor = saved?.anchor ?? CGPoint(x: 1, y: 0)
    return CGRect(
      x: area.minX + (area.width - width) * anchor.x,
      y: area.minY + (area.height - height) * anchor.y, width: width, height: height)
  }

  static func moved(_ proposed: CGRect, screen: CGRect, previous: CGRect) -> CGRect {
    let area = area(screen)
    let scale = min(1, area.width / proposed.width, area.height / proposed.height)
    let width = proposed.width * scale
    let height = proposed.height * scale
    // Separate capture and release distances keep a docked edge steady during a parallel drag.
    func snap(_ value: CGFloat, _ last: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
      let nearest = value < (low + high) / 2 ? low : high
      let distance: CGFloat = abs(last - nearest) < 1 ? 46 : 28
      return abs(value - nearest) <= distance ? nearest : min(high, max(low, value))
    }
    return CGRect(
      x: snap(proposed.minX, previous.minX, area.minX, area.maxX - width),
      y: snap(proposed.minY, previous.minY, area.minY, area.maxY - height),
      width: width, height: height)
  }

  static func edge(at p: CGPoint, in bounds: CGRect) -> Edge? {
    let x = p.x - bounds.minX
    let y = p.y - bounds.minY
    let right = bounds.maxX - p.x
    let top = bounds.maxY - p.y
    if x < 16 && y < 16 { return .bottomLeft }
    if right < 16 && y < 16 { return .bottomRight }
    if x < 16 && top < 16 { return .topLeft }
    if right < 16 && top < 16 { return .topRight }
    if x < 9 { return .left }
    if right < 9 { return .right }
    if y < 9 { return .bottom }
    if top < 9 { return .top }
    return nil
  }

  private static func minWidth(_ ratio: CGFloat) -> CGFloat {
    max(ratio >= 1 ? 240 : 190, 112 * ratio)
  }

  static func resized(_ frame: CGRect, by delta: CGSize, edge: Edge, screen: CGRect) -> CGRect {
    let area = area(screen)
    let ratio = frame.width / frame.height
    let dx: CGFloat =
      [.left, .topLeft, .bottomLeft].contains(edge)
      ? -1 : ([.right, .topRight, .bottomRight].contains(edge) ? 1 : 0)
    let dy: CGFloat =
      [.bottom, .bottomLeft, .bottomRight].contains(edge)
      ? -1 : ([.top, .topLeft, .topRight].contains(edge) ? 1 : 0)
    // Project the drag onto the aspect-ratio diagonal for corners, or one axis for sides.
    let x = frame.width * dx
    let y = frame.height * dy
    let scale = 1 + (delta.width * x + delta.height * y) / (x * x + y * y)
    let maxWidth = dx == 0 ? area.width : (dx < 0 ? frame.maxX - area.minX : area.maxX - frame.minX)
    let maxHeight =
      dy == 0 ? area.height : (dy < 0 ? frame.maxY - area.minY : area.maxY - frame.minY)
    let width = min(maxWidth, maxHeight * ratio, max(minWidth(ratio), frame.width * scale))
    let height = width / ratio
    let left = frame.minX + (frame.width - width) * (1 - dx) / 2
    let bottom = frame.minY + (frame.height - height) * (1 - dy) / 2
    return CGRect(
      x: max(area.minX, min(left, area.maxX - width)),
      y: max(area.minY, min(bottom, area.maxY - height)),
      width: width, height: height)
  }
}
