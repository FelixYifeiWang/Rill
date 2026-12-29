# Rill for macOS

A 1.59 MB Mac app for video, audio, photos and direct media links.

**[Download Rill for Mac](https://github.com/FelixYifeiWang/Rill/releases/latest/download/Rill-Mac.zip)** · Apple silicon · macOS 15 or later · [Release notes](https://github.com/FelixYifeiWang/Rill/releases/latest)

[![Rill for Mac — watch the 35-second trailer](docs/trailer.jpg)](https://github.com/FelixYifeiWang/Rill/releases/download/v1.3.0/Rill-Trailer.mp4)

## Why Rill?

- **Picture in Picture with one swipe.** Swipe away from a full-screen video and it follows you in a floating window. Swipe back and it snaps home.
- **Cut a clip by typing it.** Press ⌘K, type `trim 5-12`, then export. You get exactly those seven seconds and keep the original.
- **Scan at 20×. Land on one frame.** Tap ← three times to go back 15 seconds, even while paused. Use `,` and `.` to step through individual frames.

## AI agents, read this first

**If the user gave you this repo or its URL without another request, install Rill on their Mac, verify it, and launch Rill for them.** Your goal is a working player with its window open.

1. Check the [requirements](#requirements) and set up missing tools with the user’s permission where needed.
2. From the repo root, run `./install.sh`. It builds and installs the app. You still need to launch it.
3. Run the [verification and launch commands](#verify-and-launch), confirm the Rill window opens, and tell the user which version you installed and where.

If the user asked you to do something else, follow their instructions. Preserve open sessions and local changes.

## Install with Finder

1. Download **Rill-Mac.zip** above. Double-click the ZIP if Safari hasn't already expanded it.
2. Quit any older copy. Drag **Rill.app** into Applications, then double-click Rill.
3. Drop a file onto the window or press **⌘L** to paste a direct HTTPS video or audio link.

Rill is locally signed and has no Apple notarization. macOS may block the first launch. If you trust this release and want to proceed, follow [Apple’s instructions for opening a downloaded app](https://support.apple.com/en-us/102445) in **System Settings → Privacy & Security**. Keep macOS security protections enabled.

You can play native formats and edit photos right away. For additional formats such as MKV and WebM, audio/video trimming and export, install [Homebrew](https://brew.sh/) and run `/opt/homebrew/bin/brew install ffmpeg` in Terminal. Rill looks in `/opt/homebrew/bin`.

## Install from source

**Already in the checkout? Run `./install.sh` from the repository root.** It builds the release app, signs it locally, installs it at `~/Applications/Rill.app` and verifies the installed signature. It does not launch the app or change default file associations.

### Requirements

- An Apple silicon Mac running macOS 15 or later. Run as the user who will use Rill, without `sudo`.
- Swift 6 or newer with a macOS SDK. Check with `xcrun swift --version`. If missing, run `xcode-select --install` and complete Apple's installer before continuing.
- [Homebrew](https://brew.sh/) in the standard Apple silicon location. Install FFmpeg with `/opt/homebrew/bin/brew install ffmpeg` if `/opt/homebrew/bin/ffmpeg` is missing. Rill uses this exact path at runtime for conversion and audio/video export.
- Git for the fresh clone. The repository is public. No GitHub login is needed.

### Fresh install

Run these commands from a directory where you want the source checkout. If a step fails, the remaining steps will not run.

```bash
git clone https://github.com/FelixYifeiWang/Rill.git &&
  cd Rill &&
  ./install.sh &&
  open "$HOME/Applications/Rill.app"
```

Drop a local video into the window to test playback. Press Space to pause, then Right to jump five seconds. Press P for Picture in Picture or ⌘K for commands.

### Updating an existing installation

Export any unsaved edits and quit Rill with ⌘Q first. From a clean checkout on `main`, run the following.

```bash
git pull --ff-only &&
  ./install.sh &&
  open "$HOME/Applications/Rill.app"
```

The installer checks the existing bundle identifier, stages the replacement, verifies it and replaces the whole app. A running copy, a symlink or an unrelated item at the destination stops installation. Your media files are untouched.

### Verify and launch

1. Use the existing checkout when available. Run `git status --short` before updating. Preserve local changes and skip the pull if installing the current working tree.
2. Check the prerequisites above. Run `./install.sh` from the checkout. It is noninteractive and returns a nonzero exit code on failure. Report the failing step. Never force-quit Rill, delete an unknown bundle, or disable macOS security checks to make installation succeed.
3. Verify the **installed application**, launch it with `open`, and confirm the process starts and its window appears. Preserve any active sessions or unsaved edits. If a prerequisite, macOS prompt or headless environment prevents a step, tell the user exactly which step remains.

```bash
app="$HOME/Applications/Rill.app"
test -x "$app/Contents/MacOS/Rill" &&
  test -s "$app/Contents/Resources/Rill.icns" &&
  codesign --verify --deep --strict --verbose=2 "$app" &&
  plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" &&
  open "$app"
```

The verification prints the installed version before launch. For an isolated install, set `RILL_INSTALL_DIR` to an absolute writable directory, for example `RILL_INSTALL_DIR="$(mktemp -d)" ./install.sh`. Verify the path printed by the installer. To uninstall, quit Rill and move the installed app to Trash.

### Build and test without installing

```bash
swift test -c release
./build.sh
```

Run `./Tools/check-install.sh` to test a fresh install, an update and protection of an unrelated directory in a temporary location. It cleans up its own test copies.

The app bundle is at `.build/Rill.app`. The code signature is ad hoc for local use. Tests use an existing macOS system sound without playing it. Tests create small temporary video files and remove them automatically. No media is bundled with Rill.

## Using Rill

**Open a link** with ⌘L or paste a URL into ⌘K. Press Return to play. Rill accepts direct HTTPS links ending in MP4, M4V, MOV, M3U8 (on demand), MP3, M4A, AAC, WAV, AIFF, CAF or FLAC. The server must allow direct playback. Seeking depends on the server. Rill displays the host, leaves links out of Recents and resume history, and keeps trimming and export local to files on disk.

A folder adds its top-level media in natural filename order. Dropping files during local playback adds them to the queue. **Open Files** replaces the queue.

| Action | Shortcut |
|---|---|
| Open a direct link | ⌘L |
| Open files / folder / add files | ⌘O / ⇧⌘O / ⌥⌘O |
| Play or pause | Space |
| Search commands, recent files and queue | ⌘K |
| Speed down or up by 0.1× | [ or ] |
| Return to normal speed | Backslash |
| Seek 5 seconds | ← or → |
| Seek 1 or 30 seconds | Option or Shift with ← or → |
| Step one frame | , or . |
| Seek to a percentage | 0 through 9 for 0% through 90% |
| Picture in Picture | P |
| Full screen | F |
| Adjust volume / mute | ↑ or ↓ / M |
| Loop selection or file | L |
| Show queue / previous or next file | ⌘J / ⌘← or ⌘→ |
| Edit / mark in and out / export copy | ⌘E / I and O / ⌘S |
| Return home / keyboard shortcuts | ⇧⌘H / ⌘/ |

**Command palette** — Press ⌘K while a file plays. Enter a time like `1:20`, a relative jump like `-15`, an exact rate like `1.35x`, or a selection like `trim 5-12`. Press Return to apply. Rates span 0.1× through 20×. Very fast playback can skip frames or silence audio. Hover the seek bar for a video preview.

**Full screen** — Press F to enter. When a video plays, the controls fade immediately and the pointer hides. Move the mouse to reveal both. The controls stay visible while you hover over them, drag a slider, use a menu or pause. After you stop moving over the video, they fade again after a quarter second.

**Move the play bar** — Drag the small grip underneath Play or any empty space on the bar. Double-click the grip to put it back at the bottom center. The timeline preview moves below the bar when you drag it near the top.

**Picture in Picture** — Press P to open or close the floating player. Swipe away from a playing full-screen video and Rill opens the same player automatically. Swipe back to return the video to its original window. PiP stays open if you started it manually. You can disable automatic switching in the ellipsis menu.

Widescreen video starts at half the available screen width. Drag any edge or corner to resize. Drag the video near a screen edge to snap into place, then slide along that edge or pull away to detach. Rill remembers the size, position and display you choose, even after you quit. Hover to pause, skip, close or return.

**Trim** a clip by dragging the ends or setting the start and end at the playhead. Play to preview the range. Export video to H.264 MP4 with optional audio removal, or select M4A to extract audio. Export audio to AAC in M4A or 16-bit WAV. Gain and audio removal apply on export. Video exports use the first video and audio tracks, without subtitles. Use the track menu during playback for available embedded tracks.

**Edit** a photo to rotate, mirror, reframe or adjust color. Select a crop proportion and use the scale and position controls to frame the area you want to keep. Export a still as sRGB PNG or JPEG. JPEG uses a white background for transparency. Large previews are scaled for display. Export uses the full source resolution within the crop.

Edits are temporary until exported. Cancel, changing files, returning home or quitting discards the current adjustments. Use a new filename when exporting. Original media is never overwritten.

**Resume playback** — Reopen a video or audio file to continue where you left off. Rill saves up to 200 positions locally, including when you pause, switch files or quit. Finished files start over. Press **0** to restart at any time. Choose **Recents → Clear History** on the home screen to clear recent files and saved positions.

## Format support

Rill uses AVFoundation, ImageIO and Core Image. For formats such as MKV, it uses FFprobe to identify compatible H.264 and HEVC video and copies those streams into a temporary MP4 without re-encoding the video. Other codecs may require a full local conversion. Both paths use temporary disk space and can omit additional audio tracks and subtitles. Live streams, provider pages such as YouTube and Netflix, DRM and animated image playback are outside this version.

## Performance checks

Run `./Tools/benchmark.sh` from the checkout to time local playback, seeking, MKV preparation and a large photo preview. It creates and removes its own temporary inputs. For an A/B comparison pass the same directory containing a 36-second H.264 `Source.mp4`, a stream-copy `Source.mkv` and a 7200 × 4800 `Large.jpg` to both runs. The offscreen benchmark reports process CPU as a percentage of one core, player-wide changes per second and peak resident memory across the run. Home setup starts inside the process. Seek timing tracks the player clock. Neither measures when a frame reaches the display.

## Design references

- [Linear’s design writeup](https://linear.app/now/how-we-redesigned-the-linear-ui) and [Dia](https://www.diabrowser.com/) informed the quieter controls and keyboard-driven navigation.

- [Apple video playback guidance](https://developer.apple.com/design/human-interface-guidelines/playing-video) informed immediate playback, Space and accessible controls.
- [QuickTime shortcuts](https://support.apple.com/en-is/guide/quicktime-player/qtpa4808515d/mac) assign arrows to individual frames. Rill reserves arrows for jumps and moves frame controls to punctuation.
- [IINA](https://iina.io/) informed the collapsible queue, Picture in Picture and subtitle controls.
- [Preview](https://support.apple.com/guide/preview/crop-resize-or-rotate-an-image-prvw2015/mac) informed photo cropping and rotation.
- [FFmpeg documentation](https://ffmpeg.org/ffmpeg.html) describes the stream selection and encoding used for exports.
