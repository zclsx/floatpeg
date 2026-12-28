<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="128" alt="FloatPeg icon">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">Keep any Mac window on top while you work in another one.</p>

<p align="center"><b>English</b> · <a href="README.zh-Hant.md">繁體中文</a></p>

Watch a build, a chat, a video, or a second editor without splitting the screen or switching back and forth.

> [!NOTE]
> FloatPeg is at an early stage (0.4.1). The download is a preview and is not notarized by Apple, so macOS asks you to approve it the first time.

## Features

- **Three ways to pin**: a shortcut for the current window, a list in the menu bar, or point and click
- **Float just the video**: point at a video in Chrome and only the video stays on screen, in the same place and at the same size
- **Scroll in place**: scroll the pinned window without leaving the app you are using
- **Click to use it**: the real window comes forward, then floats again when you switch away
- **Drag to move**: drag the pinned window by its title bar
- **Works over full-screen apps**
- **Keeps Chromium and Electron apps updating** while they are covered, after reopening them once from FloatPeg. Chromium browsers restore their tabs. Floating just a video usually works without this step; it is only needed if the video pauses over a full-screen app or when the whole screen is covered
- **English, Traditional Chinese and Simplified Chinese**

## Shortcuts

| Action | Default |
|---|---|
| Pin or unpin the current window | `⌃⌥T` |
| Point at a window or video to pin it | `⌃⌥P` |
| Hide or show the float | `⌃⌥H` |
| Pin the whole window instead of the video | Hold `⌥` while clicking |
| Cancel pointing | `Esc` or right-click |

You can change the first three shortcuts in Settings.

## Floating a video

1. Press `⌃⌥P`, point at the video until only the video is outlined, and click. The browser window moves out of view and the video stays where it was.
2. Use the player as usual: click to play or pause, and use the progress bar and buttons at the bottom.
3. After clicking the video, `←`, `→`, `Space`, `J`, `K`, `L` and `M` control it while the pointer stays over it. Move the pointer away to type in your other app again.
4. Drag the picture to move it, or drag its top-right corner to resize it. The next video opens at the same place and size.
5. Move the pointer over the video for two buttons in the top-left corner: stop floating, or go back to the browser. The browser hides again when you switch to another app.

If FloatPeg quits unexpectedly while the browser is hidden, open it again and the window returns to its place.

## Install

You need macOS 14 or later on Apple silicon.

1. Download `FloatPeg-0.4.1-macos-arm64.zip` from [Releases](https://github.com/zclsx/floatpeg/releases) and unzip it.
2. Move FloatPeg to your Applications folder and open it. macOS blocks it the first time.
3. Open **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**.

Only do this for a copy you downloaded from this repository. If you prefer, build it yourself with the Xcode Command Line Tools (`xcode-select --install`):

```sh
git clone https://github.com/zclsx/floatpeg.git
cd floatpeg
./mac/build.sh
open mac/build/FloatPeg.app
```

FloatPeg lives in the menu bar and has no Dock icon. On first launch it guides you through two permissions:

| Permission | Used for |
|---|---|
| Accessibility | Switching to, moving and controlling the pinned window |
| Screen & System Audio Recording | Showing the pinned window live. FloatPeg does not record audio |

If macOS still reports a permission as missing after you allow it, restart FloatPeg.

### Why macOS asks about your screen again

Recent versions of macOS show one more dialog when an app starts capturing the screen without the system window picker. FloatPeg needs this to pin windows from a shortcut or a list. Choose **Allow**; the setup guide includes this step. macOS repeats the question about once a month, and FloatPeg cannot turn it off. Clicking a pinned window may not work until you answer.

## Privacy

FloatPeg makes no network requests and collects no data. Window images stay in memory and are never saved. A small local log at `~/Library/Logs/FloatPeg.log` records events such as pinning and errors. When the pointer leaves a floating video, FloatPeg holds the keys you press for a fraction of a second and passes them on in order, so nothing is typed into the wrong window. Keys are never recorded.

## How it works

macOS has no public way to keep another app’s window on top. FloatPeg shows a live copy of the window above everything else, and hands over to the real window when you click it. It has no third-party dependencies.

## Limitations

- One window can be pinned at a time
- Protected video may appear black
- So far it has been tested on macOS 26 only; macOS 14 and 15 are untested
- Floating a video has been tested with YouTube in Chrome. The browser window is parked past the edge of the screen, so a thin line may show in the corner
- The floating video slides away for a moment while macOS enters or leaves full screen
- Minimized windows and windows on other desktops are not listed
- Chromium and Electron apps need the reopen step again after you restart them yourself
- FloatPeg uses a private macOS API, so it cannot be offered on the Mac App Store

## Roadmap

- Signed and notarized download
- Windows version
- Pinning several windows, opacity and click-through are under consideration

## Contributing

Bug reports and pull requests are welcome. Please include your macOS version and the app you were pinning.

```sh
./mac/tests/onboarding.sh
./mac/tests/logic.sh
```

The first runs the permission guide tests without requesting any system permission. The second checks the window and video rules and takes a few minutes.

## License

[MIT](LICENSE)
