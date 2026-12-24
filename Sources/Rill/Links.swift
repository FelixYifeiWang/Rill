import Foundation

struct MediaLink {
  let url: URL
  let host: String

  init?(_ text: String) {
    guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      parts.scheme?.lowercased() == "https", let hostname = parts.host?.lowercased(),
      !hostname.isEmpty, parts.user == nil, parts.password == nil, let url = parts.url
    else { return nil }
    host = hostname
    self.url = url
    guard
      ["mp4", "m4v", "mov", "m3u8", "mp3", "m4a", "aac", "wav", "aiff", "caf", "flac"]
        .contains(url.pathExtension.lowercased())
    else { return nil }
  }
}

extension Workspace {
  var online: Bool { current?.isFileURL == false }
  var displayName: String {
    if online { return current?.host ?? "Stream" }
    return current?.deletingPathExtension().lastPathComponent ?? ""
  }
  func promptForLink() {
    palette = true
    enteringLink = true
  }
  func openLink(_ link: MediaLink) {
    home()
    current = link.url
    window?.title = displayName + " — Rill"
    player.open(link.url)
  }
}
