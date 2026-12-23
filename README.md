<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="128" alt="FloatPeg icon">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">Keep any Mac window on top while you work in another one.</p>

<p align="center"><b>English</b> · <a href="README.zh-Hant.md">繁體中文</a></p>

Watch a build, a chat, a video, or a second editor without splitting the screen or switching back and forth.

> [!NOTE]
> FloatPeg is at an early stage (0.3.1). There is no signed download yet, so you need to build it from source.

## Features

- **Three ways to pin**: a shortcut for the current window, a list in the menu bar, or point and click
- **Scroll in place**: scroll the pinned window without leaving the app you are using
- **Click to use it**: the real window comes forward, then floats again when you switch away
- **Drag to move**: drag the pinned window by its title bar
- **Works over full-screen apps**
- **Keeps Chromium and Electron apps updating** while they are covered, after reopening them once from FloatPeg
- **English, Traditional Chinese and Simplified Chinese**

## Shortcuts

| Action | Default |
|---|---|
| Pin or unpin the current window | `⌃⌥T` |
| Point at a window to pin it | `⌃⌥P` |
| Cancel pointing | `Esc` or right-click |

You can change the two pin shortcuts in Settings.

## Install

You need macOS 14 or later on Apple silicon, and the Xcode Command Line Tools (`xcode-select --install`).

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

FloatPeg makes no network requests and collects no data. Window images stay in memory and are never saved. A small local log at `~/Library/Logs/FloatPeg.log` records events such as pinning and errors.

## How it works

macOS has no public way to keep another app’s window on top. FloatPeg shows a live copy of the window above everything else, and hands over to the real window when you click it. It has no third-party dependencies.

## Limitations

- One window can be pinned at a time
- Protected video may appear black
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
```

This runs the permission guide tests without requesting any system permission.

## License

[MIT](LICENSE)
