# Token 用量面板

[English](README.md)

Mac 選單列小工具，一眼看 Claude 與 Antigravity 的方案上限剩多少，點開看完整的 token 用量面板。全部讀本機資料，不上傳。

![Token 用量面板（示範資料）](docs/screenshot.png)

> 介面跟著 Mac 的系統語言：中文系統顯示繁體中文，其他語言顯示英文。所有截圖都是示範資料。

## 安裝
1. 到 [最新版本](../../releases/latest) 下載 `TokenDashboard-v…-macOS.zip` 並解壓縮。
2. 把 **Token 用量面板.app** 拖進「應用程式」資料夾。
3. **第一次打開**：這個 App 沒有 Apple 開發者簽章，macOS 第一次會擋下來。
   - 雙擊 App，在警告視窗按「完成」。
   - 打開「系統設定 › 隱私權與安全性」，往下捲，在 Token 用量面板 那一行按「強制打開」，再確認一次。
   - 只需要做一次。
4. 安裝下面「需求」裡的官方命令列工具，再按「重新整理」。

## 功能
- **選單列**：常駐顯示 `C 75%  G 57%`（Claude、Antigravity Gemini 的 5 小時限制剩餘），可在選單的「選單列顯示」改成本週上限或兩個都顯示，剩 20% 以下變橘色。點開看四組上限（5 小時、每週）與重置倒數。
- **完整面板**：每日 token 長條圖、依模型、token 組成、用量最多的對話；可切 7 天、30 天、全部。
- **更新**：開啟時與每 15 分鐘自動更新；選單、⌘R、面板上的「↻ 重新整理」可手動更新。
- **登入時自動開啟**：選單裡可開關。
- **桌面小工具**（macOS 14 以上）：兩個小型（5 小時限制、本週上限）與一個同時顯示兩者的中型，App 每次更新時一起更新。見「[桌面小工具](#桌面小工具)」。

![選單列（示範資料）](docs/menubar-zh.png)

![桌面小工具（示範資料）](docs/widgets-zh.png)

## 資料來源
| 資料 | 來源 |
|---|---|
| Claude token 用量 | Claude Code 對話紀錄 `~/.claude/projects` |
| Antigravity token 用量 | `~/.gemini/antigravity/conversations/*.db`（protobuf 自行解讀，Antigravity 更新後可能失效） |
| Claude 方案上限 | 官方命令列工具 `claude -p /usage`（本機指令，不花 token） |
| Antigravity 方案上限 | 官方命令列工具 `agy -p /usage`（不呼叫模型） |

不讀取任何金鑰或登入憑證，也不直接呼叫 Anthropic 或 Google 的 API。

## 注意事項
- **非官方工具**：與 Anthropic、Google 無關，也未經其認可。
- **Antigravity 用量為自行解讀**：對話資料庫不是公開格式，Antigravity 更新後這部分可能失效；方案上限則來自官方 `agy` 工具，較穩定。
- **只計算本機紀錄**：claude.ai 網頁版與 Claude 桌面版一般聊天不會在本機留下 token 紀錄，不包含在內。
- 請勿把 Antigravity 或 Claude 的登入憑證拿到第三方工具使用，這違反兩家的服務條款。本專案刻意不這麼做。

## 需求
- macOS 13 以上（Apple 晶片或 Intel）
- Xcode Command Line Tools（提供 `python3`；缺少時 macOS 會跳出安裝視窗，或執行 `xcode-select --install`）
- [Claude Code](https://docs.claude.com/en/docs/claude-code/setup) 命令列工具（已登入 Claude 帳號），用來讀 Claude 上限
- [Antigravity CLI](https://antigravity.google/docs/cli/install)（`agy`，已登入），用來讀 Antigravity 上限

兩個工具都可以不裝，沒裝的那一個就不顯示上限。

## 桌面小工具
macOS 只會載入有 Apple 開發者憑證簽名的小工具，所以要自己編譯才有小工具；Releases 下載的版本沒有簽名，看不到小工具。

1. 安裝 Xcode，打開一次，到「Xcode › Settings › Accounts」登入 Apple ID（免費帳號即可）。
2. 同一頁按「Manage Certificates…」，再按「＋ › Apple Development」。
3. 執行 `bash build.sh`，會自動用這張憑證簽名。
4. 桌面按右鍵 ›「編輯小工具」，搜尋「Token」，拖到桌面。

如果簽名時出現 `unable to build chain to self-signed root`，把 Apple 的 [WWDR G3 中繼憑證](https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer) 加進「登入」鑰匙圈即可。

## 從原始碼編譯
```bash
bash build.sh          # 編譯並安裝到 ~/Applications
bash build.sh --zip    # 另外打包 dist/TokenDashboard-v<版本>-macOS.zip
```
會安裝到 `~/Applications/Token 用量面板.app`。產生的面板與上限資料在 `~/Library/Application Support/TokenDashboard/`。

只想產生網頁面板（不用 App）：
```bash
python3 build_dashboard.py            # 產生後用瀏覽器打開
python3 build_dashboard.py --no-agy   # 不查 Antigravity 配額
python3 build_dashboard.py --no-claude  # 不查 Claude 上限
```

## 檔案
- `app/TokenDashboard.swift`：選單列與視窗（Swift ＋ WKWebView）
- `app/Limits.swift`：讀上限檔案，App 與小工具共用
- `app/Widget/`：桌面小工具（WidgetKit ＋ SwiftUI）
- `build_dashboard.py`：讀取用量與上限，產生面板
- `dashboard_template.html`：面板版面
- `build.sh`：編譯通用版（Apple 晶片＋Intel）、產生圖示、安裝與打包
- `demo/make_demo.py`：用假資料產生示範面板（截圖用）
- `demo/make_images.sh`：用示範資料畫小工具與選單列示意圖

## 授權
[MIT](LICENSE)
