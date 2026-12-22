<p align="center">
  <img src="assets/icon/app-icon-1024.png" width="128" alt="FloatPeg 圖示">
</p>

<h1 align="center">FloatPeg</h1>

<p align="center">讓任意 Mac 視窗保持在最上層，同時在另一個視窗繼續工作。</p>

<p align="center"><a href="README.md">English</a> · <b>繁體中文</b></p>

看編譯進度、聊天、影片或另一個編輯器時，不必分割畫面，也不用來回切換。

> [!NOTE]
> FloatPeg 還在早期階段（0.3.0），目前沒有已簽章的下載版，需要自行編譯。

## 功能

- **三種置頂方式**：用快捷鍵置頂目前視窗、從選單列挑選，或用滑鼠點選
- **直接捲動**：不用離開正在使用的 App，就能捲動置頂的視窗
- **點一下就能操作**：真正的視窗會來到前面，切走後再浮起來
- **拖曳移動**：拖標題列就能移動置頂的視窗
- **可以浮在全螢幕 App 上方**
- **讓 Chromium 和 Electron 類 App 被蓋住時持續更新**：從 FloatPeg 重新開啟一次即可
- **支援繁體中文、簡體中文和英文**

## 快捷鍵

| 操作 | 預設 |
|---|---|
| 置頂或取消置頂目前視窗 | `⌃⌥T` |
| 用滑鼠點選要置頂的視窗 | `⌃⌥P` |
| 取消點選 | `Esc` 或右鍵 |

前兩組快捷鍵可以在設定裡修改。

## 安裝

需要 Apple 晶片的 Mac、macOS 14 以上，以及 Xcode Command Line Tools（`xcode-select --install`）。

```sh
git clone https://github.com/zclsx/floatpeg.git
cd floatpeg
./mac/build.sh
open mac/build/FloatPeg.app
```

FloatPeg 只顯示在選單列，不會出現在 Dock。首次啟動時會引導你允許兩項權限：

| 權限 | 用途 |
|---|---|
| 輔助使用 | 切換、移動和操作置頂的視窗 |
| 螢幕與系統錄音 | 即時顯示置頂視窗的畫面，FloatPeg 不會錄音 |

如果允許後仍顯示未授權，請重新啟動 FloatPeg。

### 為什麼 macOS 會再問一次能否存取螢幕

App 不透過系統的視窗選擇器就開始擷取畫面時，較新的 macOS 會再跳出一個確認對話框。FloatPeg 要用快捷鍵或清單置頂視窗，就需要這項存取。請按**允許**，首次設定的引導已包含這一步。macOS 大約每個月會再問一次，FloatPeg 無法關閉。回答之前，點擊置頂的視窗可能沒有反應。

## 隱私

FloatPeg 不連網，也不收集資料。視窗畫面只留在記憶體，不會儲存。本機的 `~/Library/Logs/FloatPeg.log` 只記錄置頂和錯誤等事件。

## 運作方式

macOS 沒有公開方法能讓其他 App 的視窗置頂。FloatPeg 會在最上層顯示該視窗的即時畫面，點擊時再切換到真正的視窗。沒有使用第三方套件。

## 已知限制

- 一次只能置頂一個視窗
- 有版權保護的影片可能顯示為黑畫面
- 清單不含最小化或在其他桌面的視窗
- 自行重開 Chromium 和 Electron 類 App 後，需要從 FloatPeg 再重新開啟一次
- 使用了 macOS 非公開 API，無法上架 Mac App Store

## 後續計畫

- 提供已簽章並通過公證的下載版
- Windows 版
- 評估同時置頂多個視窗、透明度和滑鼠穿透

## 參與貢獻

歡迎回報問題或提交 PR。回報時請附上 macOS 版本，以及當時置頂的 App。

```sh
./mac/tests/onboarding.sh
```

這會執行授權引導的測試，不會要求任何系統授權。

## 授權條款

[MIT](LICENSE)
