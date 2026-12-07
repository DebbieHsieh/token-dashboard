# Token Dashboard

[繁體中文](README.zh-TW.md)

A small Mac menu bar app that shows how much of your **Claude** and **Google Antigravity** plan limits you have left, plus a full dashboard of your token usage. Everything is read on your own Mac. Nothing is uploaded.

![Token Dashboard (demo data)](docs/screenshot-en.png)

> The interface follows your Mac's language: Traditional Chinese on a Chinese system, English everywhere else. All screenshots use demo data.

## Features
- **Menu bar**: always shows `C 66%  G 53%`, the share of the 5-hour limit left for Claude and Antigravity's Gemini models. Choose the 5-hour limit, the weekly limit or both under **Show in Menu Bar** in the menu. It turns orange at 20% or less. Click it to see all limits (5-hour and weekly) with reset countdowns.
- **Full dashboard**: daily token chart, usage by model, token mix (input, cache, output, thinking) and your heaviest conversations. Filter by 7 days, 30 days or all time, and by tool.
- **Refresh**: on launch and every 15 minutes, or any time from the menu, ⌘R or the refresh button.
- **Open at login**: toggle it from the menu.
- **Desktop widget** (macOS 14 or later): two small widgets (5-hour limit and weekly limit) and a medium one with both. It updates whenever the app refreshes. See [Desktop widget](#desktop-widget).

![Menu bar (demo data)](docs/menubar-en.png)

![Desktop widgets (demo data)](docs/widgets-en.png)

## Install
1. Download `TokenDashboard-v…-macOS.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **Token 用量面板.app** into your Applications folder.
3. **First launch**: the app is not signed with an Apple Developer ID, so macOS blocks it the first time.
   - Double-click the app, then click **Done** on the warning.
   - Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to the Token 用量面板 message, then confirm.
   - You only need to do this once.
4. Install the official command line tools it reads limits from (see Requirements), then click **Refresh**.

## Requirements
- macOS 13 or later, Apple silicon or Intel
- Xcode Command Line Tools for `python3` (macOS offers to install them the first time if they are missing), or run `xcode-select --install`
- [Claude Code](https://docs.claude.com/en/docs/claude-code/setup), signed in with your Claude account, for Claude limits
- [Antigravity CLI](https://antigravity.google/docs/cli/install) (`agy`), signed in, for Antigravity limits

Either tool is optional. Without it, that tool's limits are simply not shown.

## Where the data comes from
| Data | Source |
|---|---|
| Claude token usage | Claude Code transcripts in `~/.claude/projects` |
| Antigravity token usage | `~/.gemini/antigravity/conversations/*.db` (decoded by this project, see Notes) |
| Claude plan limits | `claude -p /usage` from the official CLI (a local command, uses no tokens) |
| Antigravity plan limits | `agy -p /usage` from the official CLI (does not call a model) |

The app never reads keys or login credentials and never calls the Anthropic or Google APIs directly.

## Notes
- **Unofficial**: not affiliated with or endorsed by Anthropic or Google.
- **Antigravity usage is reverse engineered**: its conversation database is not a public format, so that part may break when Antigravity updates. Plan limits come from the official `agy` tool and are more stable.
- **Local records only**: chats on claude.ai or in the Claude desktop app's chat leave no token records on your Mac, so they are not counted.
- Please do not use your Antigravity or Claude login credentials in third-party tools. It breaks both services' terms. This project deliberately does not.

## Desktop widget
macOS only loads widgets signed with an Apple developer certificate, so the widget only works when you build the app yourself. The Releases download is not signed and shows no widget.

1. Install Xcode, open it once and sign in with your Apple ID in **Xcode › Settings › Accounts**. A free account works.
2. In the same place, click **Manage Certificates…**, then **+ › Apple Development**.
3. Run `bash build.sh`. It picks up the certificate automatically.
4. Right-click the desktop, choose **Edit Widgets**, search for **Token** and drag it onto the desktop.

If signing fails with `unable to build chain to self-signed root`, add Apple's [WWDR G3 intermediate certificate](https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer) to your login keychain.

## Build from source
```bash
bash build.sh          # build and install to ~/Applications
bash build.sh --zip    # also create dist/TokenDashboard-v<version>-macOS.zip
```
Generated dashboards and limit files go to `~/Library/Application Support/TokenDashboard/`.

Web dashboard only, no app:
```bash
python3 build_dashboard.py              # build and open in your browser
python3 build_dashboard.py --no-agy     # skip Antigravity limits
python3 build_dashboard.py --no-claude  # skip Claude limits
```

## Files
- `app/TokenDashboard.swift`: menu bar item and dashboard window (Swift and WKWebView)
- `app/Limits.swift`: reads the limit files, shared by the app and the widget
- `app/Widget/`: desktop widget (WidgetKit and SwiftUI)
- `build_dashboard.py`: reads usage and limits, builds the dashboard
- `dashboard_template.html`: dashboard layout
- `build.sh`: compiles a universal binary, makes the icon, installs and zips
- `demo/make_demo.py`: builds a demo dashboard with fake data for screenshots
- `demo/make_images.sh`: draws the widget and menu bar images with demo data

## License
[MIT](LICENSE)
