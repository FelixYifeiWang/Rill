import Foundation

/// Saved locally by file identity. Replacing an item at the same path starts a new session.
struct ResumeHistory {
  let defaults: UserDefaults
  private let storageKey = "RillResumePoints"
  static func key(for url: URL) -> String? {
    do {
      let values = try FileManager.default.attributesOfItem(atPath: url.path)
      guard let volume = values[.systemNumber] as? NSNumber,
        let id = values[.systemFileNumber] as? NSNumber,
        let date = values[.modificationDate] as? Date,
        let size = values[.size] as? NSNumber
      else { return nil }
      return "\(volume).\(id).\(date.timeIntervalSince1970).\(size)"
    } catch {
      NSLog("Cannot identify file for playback history: %@", error.localizedDescription)
      return nil
    }
  }
  private var entries: [[String: Double]] {
    defaults.array(forKey: storageKey) as? [[String: Double]] ?? []
  }
  func position(for key: String, duration: Double) -> Double? {
    guard let record = entries.first(where: { $0[key] != nil }), let t = record[key], t > 0,
      t < duration
    else { return nil }
    return t
  }
  func save(_ time: Double, for key: String, duration: Double) {
    var list = entries.filter { $0[key] == nil }
    if time > 0 && time < duration {
      list.insert([key: time], at: 0)
    }
    defaults.set(Array(list.prefix(200)), forKey: storageKey)
  }
  func clear() { defaults.removeObject(forKey: storageKey) }
}
