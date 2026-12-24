import Foundation
import Testing

@testable import Rill

@Test(arguments: [
  "https://youtu.be/Abc_0123-45?t=42", "https://www.youtube.com/watch?v=Abc_0123-45",
  "https://www.netflix.com/watch/12345",
])
func providerPagesRequireTheirOwnPlayer(_ input: String) {
  #expect(MediaLink(input) == nil)
}

@Test(arguments: [
  "http://example.org/a.mp4", "file:///etc/text", "javascript:alert()",
  "https://user:pw@example.org/a.mp4", "https://www.youtube.com/watch?v=abc",
  "https://youtu.be/bad", "https://youtube.com.example.org/watch?v=Abc_0123-45",
])
func malformedAndUnsupportedLinksStayOutOfThePlayer(_ input: String) {
  #expect(MediaLink(input) == nil)
}

@Test(arguments: ["clip.MP4?token=123", "album.m4a", "event.m3u8", "recording.mov"])
func directLinksPreserveTheFullAddress(_ path: String) throws {
  let input = "https://media.example.org/" + path
  #expect(MediaLink(input)?.url.absoluteString == input)
}

@Test @MainActor func streamCommandsDoNotEnableLocalEdits() throws {
  let s = Workspace()
  let url = "https://media.example.org/clip.mp4?token=private"
  let link = try #require(MediaLink(url))
  #expect(s.commands(url).first?.title == "Play from media.example.org")
  s.current = link.url
  s.player.ready = true
  #expect(!s.canEdit)
  #expect(s.commands("trim 5-12").isEmpty)
  #expect(s.kind == .video)
  #expect(s.displayName == "media.example.org")
  s.home()
}
