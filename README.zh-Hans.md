<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="112" alt="FloatPeg 图标">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">置顶整个窗口，或只让视频悬浮在最上层。</p>

<p align="center"><a href="README.md" lang="en">English</a> · <a href="README.zh-Hant.md" lang="zh-Hant">繁體中文</a> · <b>简体中文</b></p>

<p align="center"><a href="https://github.com/zclsx/floatpeg/releases"><b>下载</b></a> · Apple 芯片 Mac，macOS 14 及以上版本 · Windows 11（测试版） · <a href="LICENSE">MIT 许可证</a></p>

按 `⌃⌥T` [置顶终端窗口](#置顶窗口)，写代码时也能查看编译进度。或者按 `⌃⌥P` [只置顶 YouTube 教学视频](#只置顶视频)，在全屏 App 中跟着操作。

## 在 Mac 上安装

目前提供的是 **Mac 预览版**，已在 macOS 26 上测试，尚未在 macOS 14 和 15 上测试。Windows 版请看[下方说明](#在-windows-上安装)。

1. 前往 [Releases](https://github.com/zclsx/floatpeg/releases)，在“Assets”下下载文件名以 `-macos-arm64.dmg` 结尾的文件。
2. 打开它，把 FloatPeg 拖到“应用程序”（Applications）文件夹，再从那里打开 FloatPeg。
3. 预览版尚未通过 Apple 公证。如果 macOS 阻止打开，请先确认文件来自本项目且你信任这个 App，再前往“系统设置 → 隐私与安全”点按“仍要打开”。

打开后，在菜单栏找到图钉。FloatPeg 不会出现在程序坞中。首次启动时，请按屏幕提示开启两项权限。FloatPeg 会自动打开对应的系统设置列表，请在里面打开 **FloatPeg** 的开关。如果找不到，就从旁边的小卡把它拖进去。

| 权限 | 用途 |
|---|---|
| 辅助功能 | 切换、移动和操作置顶的窗口。 |
| 录屏与系统录音 | 实时显示窗口画面。FloatPeg 不会录音。 |

如果 macOS 再次询问是否允许访问屏幕，请点按“允许”以继续。当 App 不通过系统窗口选择器捕获画面时，macOS 可能会定期询问。在你回应之前，点击置顶窗口可能没有反应。如果已允许但仍提示未授权，请重新启动 FloatPeg。

## 在 Windows 上安装

目前提供的是 **Windows 测试版**，适用于 64 位 Intel 或 AMD 电脑。已用 Chrome 通过自动测试，但还没有在 YouTube 和 Bilibili 上试过“只置顶视频”。

1. 前往 [Releases](https://github.com/zclsx/floatpeg/releases)，在“Assets”下下载文件名以 `-windows-x64.zip` 结尾的压缩包。
2. 解压后直接打开 `FloatPeg.exe`，不需要安装。
3. 程序尚未签名。如果出现 SmartScreen 警告，请先确认文件来自本项目且你信任这个程序，再点“更多信息 → 仍要运行”。

打开后，请找右下角通知区的图钉。下面的操作在 Windows 上也适用，把 `⌃⌥` 换成 `Ctrl+Alt` 即可。点选时按住 `Alt` 可改选整个窗口。在 Windows 上，FloatPeg 会让浏览器变透明，而不是移到屏幕外。如果 FloatPeg 崩溃，浏览器会自动恢复。

## 置顶窗口

先点击要置顶的窗口，按 `⌃⌥T`（Control + Option + T），再切换到另一个 App。你也可以点击菜单栏的图钉，直接从列表中选择窗口。

| 操作 | 默认快捷键 |
|---|---|
| 置顶或取消置顶当前窗口 | `⌃⌥T` |
| 用鼠标点选窗口或视频 | `⌃⌥P` |
| 暂时隐藏或显示浮窗，保留置顶状态 | `⌃⌥H` |
| 只框住视频时，改选整个窗口 | 按住 `⌥` 再点击 |
| 取消点选 | `Esc` 或点击鼠标右键 |

把鼠标移到浮窗上就能滚动内容，无需切换 App。拖动标题栏可以移动浮窗。点击浮窗即可操作原窗口，切换到其他 App 后，浮窗会再次出现。

一次只能置顶一个窗口或一段视频。选择其他窗口时，原窗口会取消置顶。也可以直接在图钉菜单中选择“取消置顶”。

点击菜单栏的图钉，选择“设置”，即可修改前三组快捷键、开启“登录时自动启动”，也可以切换简体中文、繁体中文和英文。

## 只置顶视频

目前已在 Chrome 的 YouTube 和哔哩哔哩网页上测试过这项功能。

1. 按 `⌃⌥P`，将鼠标移到播放器上，等边框只框住视频时点击。FloatPeg 会将浏览器窗口移到屏幕外。
2. 点击画面播放或暂停，也可以拖动进度条或使用播放器按钮。点击视频后，只要鼠标还停留在视频上，就能用 `←`、`→`、空格键、`J`、`K`、`L` 和 `M` 控制播放。移开鼠标后，就能回到原来的 App 继续打字。
3. 拖动画面可以移动浮窗，拖动右上角可以调整大小。下次置顶视频时，FloatPeg 会沿用上次的位置和大小。
4. 将鼠标移到视频上，左上角会出现两个按钮。“回到浏览器”会暂时显示网页，切换到其他 App 后视频会再次悬浮。“取消置顶”会关闭浮窗，让浏览器窗口回到原位。

如果 FloatPeg 意外退出后浏览器窗口仍在屏幕外，请重新打开 FloatPeg，让窗口回到原位。

## 窗口被遮挡后画面停止更新

部分 Chromium 浏览器和 Electron 应用在窗口被完全遮挡时会暂停更新。只置顶视频通常不需要额外设置。如果切换到全屏 App 后视频停在最后一帧，可以先退出全屏，看看播放是否恢复。

**请先保存工作进度。** 修正时会退出并重新打开整个 App，终端会话和正在运行的任务会中断。浏览器不一定能恢复所有标签页或尚未发送的内容。

保持该窗口置顶，打开图钉菜单。如果看到“修正…”，点击后选择“重新打开”。如果置顶的是视频，请按提示重新选择播放器。以后自行重启该 App 时，可能需要再次修正。

## 隐私与工作原理

FloatPeg 通过 ScreenCaptureKit 在最上层实时显示窗口画面。Mac 版不会主动联网或发送使用情况分析数据，捕获的画面只保留在内存中。鼠标离开视频时，FloatPeg 会在焦点切回原 App 的短暂间隔内缓存按键事件，再按顺序发送。按键内容不会写入日志。

设置和窗口位置保存在这台 Mac 上。本地日志 `~/Library/Logs/FloatPeg.log` 会记录置顶操作和错误等事件。

## 已知限制

- 列表中不显示已最小化或位于其他桌面的窗口。
- 受保护的视频可能显示为黑屏。屏幕角落偶尔会露出一小段浏览器窗口边缘。
- 进入或退出全屏时，视频浮窗可能短暂移出画面。快速调整大小时可能略有延迟。
- 置顶视频时会更改浏览器运行期间的一项辅助功能设置。如果其他辅助工具在该浏览器中无法正常工作，请重新启动浏览器。
- FloatPeg 使用了 macOS 非公开 API，因此无法上架 Mac App Store。

## 从源码构建与参与贡献

Mac 版使用 Swift 和 AppKit，没有第三方依赖。请安装包含 macOS 26 或更新版本 SDK 的 Xcode 命令行工具（`xcode-select --install`）。

```sh
git clone https://github.com/zclsx/floatpeg.git
cd floatpeg
./mac/build.sh
open mac/build/FloatPeg.app
```

构建完成后，运行 `./mac/package.sh` 可以制作拖拽安装的 DMG。首次运行会下载两个小型 Python 包。

以下两条命令分别测试首次设置流程以及窗口和视频的运行逻辑。前者不会申请系统权限，后者大约需要几分钟。

```sh
./mac/tests/onboarding.sh
./mac/tests/logic.sh
```

欢迎提交 PR 或[反馈问题](https://github.com/zclsx/floatpeg/issues)。反馈时请附上 macOS 和 FloatPeg 的版本、置顶的 App 以及复现步骤。

## 后续计划

我们计划为 Mac 版签名并申请 Apple 公证，也会推出 Windows 正式版。多窗口置顶、透明度调节和鼠标穿透仍在评估中。

## 许可证

版权所有 © 2026 FloatPeg contributors。根据 [MIT 许可证](LICENSE)，你可以使用、修改和分发本软件，包括用于商业用途。复制本软件的全部或实质性部分时，必须在每份副本中保留版权声明和许可声明。
