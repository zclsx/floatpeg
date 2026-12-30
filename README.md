<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="112" alt="FloatPeg icon">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">Keep a window or just a video on top while you work.</p>

<p align="center"><b>English</b> · <a href="README.zh-Hant.md" lang="zh-Hant">繁體中文</a> · <a href="README.zh-Hans.md" lang="zh-Hans">简体中文</a></p>

<p align="center"><a href="https://github.com/zclsx/floatpeg/releases"><b>Download</b></a> · Mac with Apple silicon, macOS 14+ · Windows 11 (test) · <a href="LICENSE">MIT License</a></p>

Press `⌃⌥T` to [pin a terminal](#pin-a-window) and watch a build while you edit code. Or press `⌃⌥P` to [float a YouTube tutorial](#float-just-the-video) over a full-screen app.

## Install on Mac

We’ve tested the **Mac preview** on macOS 26, but haven’t tested it on macOS 14 or 15 yet. For Windows, see [below](#install-on-windows).

1. Open [Releases](https://github.com/zclsx/floatpeg/releases) and download the file ending in `-macos-arm64.dmg` under **Assets**.
2. Open it and drag **FloatPeg** to **Applications**. Then open FloatPeg from there.
3. This preview has not been notarized by Apple. If macOS blocks it, choose **System Settings → Privacy & Security → Open Anyway** only if you trust the app and downloaded it from this repository.

Look for the pin in the menu bar. FloatPeg has no Dock icon. On first launch, follow the setup guide to grant two permissions. It opens each list in System Settings for you. Turn on **FloatPeg** there, or drag it in from the small card if it is missing.

| Permission | Why FloatPeg needs it |
|---|---|
| Accessibility | Switch to, move and interact with the pinned window. |
| Screen & System Audio Recording | Show a live view of the window. FloatPeg does not record audio. |

If macOS asks you to confirm screen access again, choose **Allow** to continue. This prompt can recur when an app captures a window without the system picker. Until you respond, clicks on a pinned window may not work. If a permission still appears to be missing, restart FloatPeg.

## Install on Windows

The **Windows version is a test build** for 64-bit Intel or AMD PCs. It passes automated tests with Chrome, but floating a video has not been tried on YouTube or Bilibili yet.

1. Open [Releases](https://github.com/zclsx/floatpeg/releases) and download the file ending in `-windows-x64.zip` under **Assets**.
2. Unzip it and open `FloatPeg.exe`. There is nothing to install.
3. The app is not signed. If SmartScreen warns you, choose **More info → Run anyway** only if you trust the app and downloaded it from this repository.

Look for the pin in the notification area. The steps below also apply to Windows with `Ctrl+Alt` in place of `⌃⌥`. Hold `Alt` while picking to choose the whole window. On Windows, FloatPeg makes the browser transparent instead of moving it, and brings it back by itself if FloatPeg crashes.

## Pin a window

Focus a window, press `⌃⌥T` (Control + Option + T), then switch to another app. You can also choose a window from the menu bar list.

| Action | Default shortcut |
|---|---|
| Pin or unpin the current window | `⌃⌥T` |
| Pick a window or video with the pointer | `⌃⌥P` |
| Hide or show the float without unpinning | `⌃⌥H` |
| Pick the whole window when a video is highlighted | Hold `⌥` and click |
| Cancel picking | `Esc` or right-click |

Scroll over the float without switching apps, or drag its title bar to move it. Click the float to work in the original window. It floats again when you switch away.

FloatPeg pins one item at a time. Pinning another replaces it. To stop, choose **Unpin** in the menu bar.

In the menu bar, open **Settings** to change the first three shortcuts, enable **Open at login** and switch between English, Traditional Chinese and Simplified Chinese.

## Float just the video

We’ve tested this feature with YouTube and Bilibili in Chrome.

1. Press `⌃⌥P`, point at the player and click when the outline surrounds just the video. FloatPeg moves the browser window offscreen.
2. Click to play or pause, drag the progress bar or use the player controls. After a click, `←`, `→`, `Space`, `J`, `K`, `L` and `M` control the video while the pointer stays over it. Move the pointer off the video to resume typing in your other app.
3. Drag the picture to move it or drag the top-right corner to resize it. FloatPeg remembers the position and size for the next video.
4. Hover over the video to reveal two buttons at the top left. **Back to the browser** brings the page back until you switch apps. **Unpin** ends the float and restores the browser window.

If FloatPeg quits unexpectedly while the browser is offscreen, reopen FloatPeg to bring the window back.

## If the picture stops updating

Some Chromium browsers and Electron apps pause drawing when fully covered. A floating video usually works without any changes. If the video freezes on the last frame over a full-screen app, try leaving full screen first.

**Save your work first.** The fix quits and reopens the entire affected app. This interrupts running tasks and terminal sessions. The browser may not restore every tab or unsent draft.

With the affected window pinned, open the FloatPeg menu and choose **Fix… → Reopen** if offered. For a video, pick the player again when prompted. You may need to repeat the fix after restarting that app yourself.

## Privacy and how it works

FloatPeg uses ScreenCaptureKit to display a live copy of a window. The Mac app makes no network requests, sends no analytics and keeps captured images in memory only. When the pointer leaves a video, FloatPeg briefly buffers key events while focus returns to your other app. It does not log keystrokes.

Settings and window positions stay on your Mac. A local log at `~/Library/Logs/FloatPeg.log` records events such as pinning and errors.

## Known limitations

- The window list excludes minimized windows and windows on other desktops.
- Protected video may appear black. A thin edge of the browser may be visible in a corner of the screen.
- The video may briefly move out of view during full-screen transitions. Rapid resizing can lag.
- Floating a video changes an accessibility setting in the browser while it runs. If another assistive tool stops working there, restart the browser.
- FloatPeg uses a private macOS API, which prevents Mac App Store distribution.

## Build and contribute

The Mac app uses Swift and AppKit with no third-party dependencies. You need the macOS 26 SDK or later to build it. Install the Xcode Command Line Tools with `xcode-select --install`.

```sh
git clone https://github.com/zclsx/floatpeg.git
cd floatpeg
./mac/build.sh
open mac/build/FloatPeg.app
```

To make the drag-to-install disk image after building, run `./mac/package.sh`. The first run downloads two small Python packages.

To run the tests, use the commands below. The first checks setup without requesting system permissions. The second checks window and video behavior and takes a few minutes.

```sh
./mac/tests/onboarding.sh
./mac/tests/logic.sh
```

Pull requests and [bug reports](https://github.com/zclsx/floatpeg/issues) are welcome. Include your macOS and FloatPeg versions, the app you pinned and steps to reproduce the problem.

## Roadmap

A signed and notarized Mac download and a stable Windows release are planned. Multiple pins, opacity controls and click-through are under consideration.

## License

Copyright © 2026 FloatPeg contributors. The [MIT License](LICENSE) allows use, modification and redistribution, including commercial use. Keep the copyright and permission notices in all copies or substantial portions of the software.
