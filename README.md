# Token 用量面板

Mac 選單列小工具，一眼看 Claude 與 Antigravity 的方案上限剩多少，點開看完整的 token 用量面板。全部讀本機資料，不上傳。

## 功能
- **選單列**：常駐顯示 `C 75%  G 57%`（Claude、Antigravity Gemini 的 5 小時限制剩餘），剩 20% 以下變橘色。點開看四組上限（5 小時、每週）與重置倒數。
- **完整面板**：每日 token 長條圖、依模型、token 組成、用量最多的對話；可切 7 天、30 天、全部。
- **更新**：開啟時與每 15 分鐘自動更新；選單、⌘R、面板上的「↻ 重新整理」可手動更新。
- **登入時自動開啟**：選單裡可開關。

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
- macOS 13 以上、Xcode Command Line Tools（`swiftc`）
- [Claude Code](https://claude.ai/install.sh) 命令列工具（已登入 Claude 帳號）
- [Antigravity CLI](https://antigravity.google/docs/cli/install)（`agy`）

## 編譯與安裝
```bash
bash build.sh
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
- `build_dashboard.py`：讀取用量與上限，產生面板
- `dashboard_template.html`：面板版面
- `build.sh`：編譯、產生圖示、安裝

## 授權
[MIT](LICENSE)
