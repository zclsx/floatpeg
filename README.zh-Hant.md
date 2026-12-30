<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="112" alt="FloatPeg 圖示">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">置頂整個視窗，或只讓影片浮在最上層。</p>

<p align="center"><a href="README.md" lang="en">English</a> · <b>繁體中文</b> · <a href="README.zh-Hans.md" lang="zh-Hans">简体中文</a></p>

<p align="center"><a href="https://github.com/zclsx/floatpeg/releases"><b>下載</b></a> · Apple 晶片 Mac，macOS 14 以上 · Windows 11（測試版） · <a href="LICENSE">MIT 授權</a></p>

按 `⌃⌥T` [置頂終端機視窗](#置頂視窗)，寫程式時也能看到編譯進度。或按 `⌃⌥P` [只置頂 YouTube 教學影片](#只置頂影片)，在全螢幕 App 裡跟著操作。

## 在 Mac 上安裝

目前提供的是 **Mac 預覽版**，已在 macOS 26 上測試，macOS 14 和 15 尚未測試。Windows 版請看[下方說明](#在-windows-上安裝)。

1. 前往 [Releases](https://github.com/zclsx/floatpeg/releases)，在「Assets」下方下載檔名以 `-macos-arm64.dmg` 結尾的檔案。
2. 打開它，把 FloatPeg 拖到「應用程式」（Applications）資料夾，再從那裡打開 FloatPeg。
3. 預覽版尚未通過 Apple 公證。如果 macOS 阻擋開啟，請先確認檔案來自本專案且你信任這個 App，再到「系統設定 → 隱私權與安全性」按「強制打開」。

打開後，請找選單列上的圖釘。FloatPeg 不會出現在 Dock。首次啟動時，請跟著畫面上的指引開啟兩項權限。FloatPeg 會自動打開對應的系統設定列表，請在裡面打開 **FloatPeg** 的開關。如果找不到，就從旁邊的小卡把它拖進去。

| 權限 | 用途 |
|---|---|
| 輔助使用 | 切換、移動及操作置頂的視窗。 |
| 螢幕與系統錄音 | 即時顯示視窗畫面。FloatPeg 不會錄音。 |

如果 macOS 再次詢問是否允許存取螢幕，請按「允許」以繼續。App 未透過系統的視窗選擇器擷取畫面時，macOS 可能會定期詢問。回應前，點擊置頂視窗可能沒有反應。若已允許但仍顯示未授權，請重新啟動 FloatPeg。

## 在 Windows 上安裝

目前提供的是 **Windows 測試版**，適用於 64 位元 Intel 或 AMD 電腦。已用 Chrome 通過自動測試，但還沒有在 YouTube 和 Bilibili 上試過「只置頂影片」。

1. 前往 [Releases](https://github.com/zclsx/floatpeg/releases)，在「Assets」下方下載檔名以 `-windows-x64.zip` 結尾的檔案。
2. 解壓縮後直接打開 `FloatPeg.exe`，不需要安裝。
3. 程式尚未簽章。如果出現 SmartScreen 警告，請先確認檔案來自本專案且你信任這個程式，再按「其他資訊 → 仍要執行」。

打開後，請找右下角通知區的圖釘。下面的操作在 Windows 上也適用，把 `⌃⌥` 換成 `Ctrl+Alt` 即可。點選時按住 `Alt` 可改選整個視窗。在 Windows 上，FloatPeg 會讓瀏覽器變透明，而不是移到畫面外。如果 FloatPeg 當機，瀏覽器會自動恢復。

## 置頂視窗

先點一下要置頂的視窗，按 `⌃⌥T`（Control + Option + T），再切到另一個 App。也可以點選單列的圖釘，直接從清單挑選視窗。

| 操作 | 預設快捷鍵 |
|---|---|
| 置頂或取消置頂目前視窗 | `⌃⌥T` |
| 用滑鼠點選視窗或影片 | `⌃⌥P` |
| 暫時隱藏或顯示浮窗，保留置頂狀態 | `⌃⌥H` |
| 只框住影片時，改選整個視窗 | 按住 `⌥` 再點一下 |
| 取消點選 | `Esc` 或按右鍵 |

滑鼠移到浮窗上就能捲動，不必切換 App。拖曳標題列可以移動浮窗。點一下浮窗就能操作原視窗，切到其他 App 後，它會再次浮起。

一次只能置頂一個視窗或一部影片。改選其他視窗時，原本的視窗會取消置頂。也可以直接在圖釘選單按「取消置頂」。

點選單列的圖釘，再選「設定」，即可修改前三組快捷鍵、開啟「登入時自動啟動」，也能切換繁體中文、簡體中文和英文。

## 只置頂影片

目前已在 Chrome 的 YouTube 和 Bilibili 網頁上測試過這個功能。

1. 按 `⌃⌥P`，將滑鼠移到播放器上，等外框只框住影片時點一下。FloatPeg 會將瀏覽器視窗移到螢幕外。
2. 點一下播放或暫停，也可以拖曳進度條或使用播放器按鈕。點過影片後，只要滑鼠還停在影片上，就能用 `←`、`→`、空白鍵、`J`、`K`、`L` 和 `M` 控制播放。滑鼠移開後，就能回到原本的 App 繼續打字。
3. 拖曳畫面可移動浮窗，拖曳右上角可調整大小。下次置頂影片時，FloatPeg 會沿用上次的位置和大小。
4. 滑鼠移到影片上，左上角會出現兩個按鈕。「回到瀏覽器」會暫時顯示網頁，切到其他 App 後影片會再次浮起。「取消置頂」會關閉浮窗，讓瀏覽器視窗回到原位。

若 FloatPeg 意外結束後瀏覽器視窗仍在螢幕外，請重新打開 FloatPeg，讓視窗回到原位。

## 畫面被蓋住後停止更新

部分 Chromium 瀏覽器和 Electron App 在視窗完全被蓋住時會暫停更新。只置頂影片通常不需要額外設定。若切到全螢幕 App 後影片停在最後一格畫面，可以先退出全螢幕，看看播放是否恢復。

**請先儲存工作進度。** 修正時會結束並重新開啟整個 App，終端機工作階段和執行中的任務會中斷。瀏覽器不一定能還原所有分頁或未送出的內容。

保持該視窗置頂，打開圖釘選單。如果看到「修正…」，點選後按「重新開啟」。若置頂的是影片，請依提示重新點選播放器。日後自行重新啟動該 App，可能需要再修正一次。

## 隱私與運作方式

FloatPeg 透過 ScreenCaptureKit 在最上層顯示視窗的即時畫面。Mac 版不會主動連網或傳送使用分析資料，擷取的畫面只留在記憶體中。滑鼠離開影片時，FloatPeg 會在焦點切回原 App 的短暫期間暫存按鍵事件，再依序送出。按鍵內容不會寫入日誌。

設定和視窗位置儲存在這台 Mac 上。本機日誌 `~/Library/Logs/FloatPeg.log` 會記錄置頂操作和錯誤等事件。

## 已知限制

- 視窗清單不包含已最小化或位於其他桌面的視窗。
- 受保護的影片可能顯示為黑畫面。螢幕角落偶爾會露出一小段瀏覽器視窗邊緣。
- 進出全螢幕時，影片浮窗可能短暫移出畫面。快速調整大小時可能稍有延遲。
- 置頂影片時會變更瀏覽器執行期間的一項輔助使用設定。如果其他輔助工具在該瀏覽器中無法正常運作，請重新啟動瀏覽器。
- FloatPeg 使用 macOS 非公開 API，因此無法上架 Mac App Store。

## 自行編譯與參與貢獻

Mac 版使用 Swift 和 AppKit，沒有第三方相依套件。請安裝含 macOS 26 或更新版 SDK 的 Xcode Command Line Tools（`xcode-select --install`）。

```sh
git clone https://github.com/zclsx/floatpeg.git
cd floatpeg
./mac/build.sh
open mac/build/FloatPeg.app
```

編譯完成後，執行 `./mac/package.sh` 可以製作拖曳安裝的 DMG。第一次執行會下載兩個小型 Python 套件。

以下兩個指令分別測試首次設定流程，以及視窗和影片的運作邏輯。前者不會要求系統授權，後者約需幾分鐘。

```sh
./mac/tests/onboarding.sh
./mac/tests/logic.sh
```

歡迎提交 PR 或[回報問題](https://github.com/zclsx/floatpeg/issues)。回報時請附上 macOS 和 FloatPeg 的版本、置頂的 App 及重現步驟。

## 後續計畫

我們計畫為 Mac 版簽章並申請 Apple 公證，也會推出 Windows 正式版。多視窗置頂、透明度調整和滑鼠穿透仍在評估中。

## 授權條款

著作權 © 2026 FloatPeg contributors。依 [MIT 授權條款](LICENSE)，你可以使用、修改及散布本軟體，包括商業用途。複製本軟體的全部或實質部分時，必須在每份副本中保留著作權聲明及授權聲明。
