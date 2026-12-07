// Token 用量面板
// 選單列常駐顯示 Claude 與 Antigravity（Gemini）5 小時限制剩餘百分比，點開看四個上限與重置時間；
// 「打開完整面板」顯示 build_dashboard.py 產生的網頁面板。
// 開啟時與每 15 分鐘自動更新；⌘R、選單或面板上的「重新整理」可手動更新。
import Cocoa
import WebKit
import ServiceManagement

// MARK: - 讀 build_dashboard.py 寫出的上限 JSON

struct LimitRow { let name: String; let used: Int; let resetsAt: Date? }
struct LimitGroup { let title: String; let rows: [LimitRow] }

enum Limits {
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    static let isoPlain = ISO8601DateFormatter()
    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        return iso.date(from: s) ?? isoPlain.date(from: s)
    }
    static func json(_ url: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    /// 已過重置時間的上限視為 0% 已用
    static func effectiveUsed(_ r: LimitRow) -> Int {
        if let t = r.resetsAt, t < Date() { return 0 }
        return r.used
    }

    static func claude(_ dir: URL) -> LimitGroup? {
        guard let j = json(dir.appendingPathComponent("limits.json")),
              let ws = j["windows"] as? [[String: Any]] else { return nil }
        let names = ["5-hour limit": "5 小時限制", "Weekly · all models": "每週上限"]
        let rows = ws.map { w -> LimitRow in
            let label = w["label"] as? String ?? ""
            return LimitRow(name: names[label] ?? label, used: w["percentUsed"] as? Int ?? 0, resetsAt: date(w["resetsAt"]))
        }
        let plan = (j["plan"] as? String).map { "（\($0)）" } ?? ""
        return LimitGroup(title: "Claude\(plan)", rows: rows)
    }

    static func antigravity(_ dir: URL) -> [LimitGroup] {
        guard let j = json(dir.appendingPathComponent("ag_limits.json")),
              let gs = j["groups"] as? [[String: Any]] else { return [] }
        let groupNames = ["Gemini Models": "Antigravity · Gemini", "Claude and GPT models": "Antigravity · Claude 與 GPT"]
        return gs.map { g in
            let name = g["name"] as? String ?? ""
            let buckets = (g["buckets"] as? [[String: Any]] ?? []).sorted {
                ($0["window"] as? String ?? "") == "5h" && ($1["window"] as? String ?? "") != "5h"
            }
            let rows = buckets.map { b -> LimitRow in
                let w = b["window"] as? String ?? ""
                return LimitRow(name: w == "5h" ? "5 小時限制" : w == "weekly" ? "每週上限" : w,
                                used: b["percentUsed"] as? Int ?? 0, resetsAt: date(b["resetsAt"]))
            }
            return LimitGroup(title: groupNames[name] ?? "Antigravity · \(name)", rows: rows)
        }
    }

    static func until(_ d: Date) -> String {
        let s = Int(d.timeIntervalSinceNow)
        if s <= 0 { return "已重置" }
        let days = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        if days > 0 { return "\(days) 天 \(h) 小時後重置" }
        if h > 0 { return "\(h) 小時 \(m) 分後重置" }
        return "\(m) 分後重置"
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate,
                         WKNavigationDelegate, WKScriptMessageHandler {
    var window: NSWindow?
    var web: WKWebView?
    var spinner: NSProgressIndicator?
    var refreshButton: NSButton?
    var statusItem: NSStatusItem!
    var refreshTimer: Timer?
    var tickTimer: Timer?
    var running = false
    var lastError: String?

    let dataDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TokenDashboard")
    var htmlURL: URL { dataDir.appendingPathComponent("token-dashboard.html") }

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusTitle()

        // 登入時自動開啟的話只放在選單列；手動打開就顯示完整面板
        if !launchedAsLoginItem() { showWindow() }

        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.updateStatusTitle() }
    }

    func launchedAsLoginItem() -> Bool {
        guard let ev = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return ev.eventID == kAEOpenApplication &&
            ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    // 從 Spotlight 或 Dock 再次打開時顯示面板
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(); return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    // MARK: 選單列

    func updateStatusTitle() {
        guard let button = statusItem.button else { return }
        let claude = Limits.claude(dataDir)
        let gemini = Limits.antigravity(dataDir).first { $0.title.contains("Gemini") }
        func left(_ g: LimitGroup?) -> (String, Bool) {
            guard let r = g?.rows.first(where: { $0.name == "5 小時限制" }) else { return ("–", false) }
            let remain = 100 - Limits.effectiveUsed(r)
            return ("\(remain)%", remain <= 20)
        }
        let (c, cLow) = left(claude), (g, gLow) = left(gemini)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let text = NSMutableAttributedString()
        // 文字用選單列預設顏色（跟著桌布與深淺色自動變白或黑），只有快用完時改橘色
        let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        func add(_ s: String, warn: Bool = false, label: Bool = false) {
            var attrs: [NSAttributedString.Key: Any] = [.font: label ? labelFont : font]
            if warn { attrs[.foregroundColor] = NSColor.systemOrange }
            text.append(NSAttributedString(string: s, attributes: attrs))
        }
        add("C ", label: true); add(c, warn: cLow); add("  G ", label: true); add(g, warn: gLow)
        if running { add("  ↻", label: true) }
        button.attributedTitle = text
        button.toolTip = "5 小時限制剩餘：C = Claude，G = Antigravity Gemini"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let groups = [Limits.claude(dataDir)].compactMap { $0 } + Limits.antigravity(dataDir)
        if groups.isEmpty {
            menu.addItem(disabled("還沒有資料，請按「重新整理」"))
        }
        for (i, g) in groups.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            menu.addItem(header(g.title))
            for r in g.rows {
                let used = Limits.effectiveUsed(r)
                let reset = r.resetsAt.map { Limits.until($0) } ?? "尚未使用"
                let warn = used >= 80 ? "  ⚠️" : ""
                menu.addItem(disabled("\(r.name)　剩 \(100 - used)%　·　\(reset)\(warn)", mono: true))
            }
        }
        menu.addItem(.separator())
        if let read = Limits.claude(dataDir).flatMap({ _ in readTime() }) {
            menu.addItem(disabled("資料更新於 \(read)"))
        }
        if let err = lastError { menu.addItem(disabled("上次更新失敗：\(err.prefix(60))")) }
        menu.addItem(item(running ? "更新中…" : "重新整理", #selector(refresh), "r", enabled: !running))
        menu.addItem(item("打開完整面板", #selector(showWindow), "d"))
        menu.addItem(.separator())
        let login = item("登入時自動開啟", #selector(toggleLogin), "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("結束 Token 用量面板", #selector(NSApplication.terminate(_:)), "q"))
    }

    func readTime() -> String? {
        let url = dataDir.appendingPathComponent("limits.json")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let d = attrs[.modificationDate] as? Date else { return nil }
        let f = DateFormatter(); f.dateFormat = "M/d HH:mm"
        return f.string(from: d)
    }

    func header(_ s: String) -> NSMenuItem {
        let i = NSMenuItem(); i.isEnabled = false
        i.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
        return i
    }
    func disabled(_ s: String, mono: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(); i.isEnabled = false
        let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular) : NSFont.menuFont(ofSize: 12)
        i.attributedTitle = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        return i
    }
    func item(_ title: String, _ action: Selector, _ key: String, enabled: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: key)
        i.target = action == #selector(NSApplication.terminate(_:)) ? NSApp : self
        return i
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "無法設定登入時自動開啟"
            a.informativeText = "\(error.localizedDescription)\n\n可以改到「系統設定 › 一般 › 登入項目」手動加入 Token 用量面板。"
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
    }

    // MARK: 完整面板視窗

    @objc func showWindow() {
        if window == nil { makeWindow() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func makeWindow() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "refresh")  // 頁面上的「重新整理」按鈕
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        self.web = web

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 860),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "Token 用量面板"
        w.minSize = NSSize(width: 420, height: 400)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        w.setFrameAutosaveName("TokenDashboardWindow")
        w.toolbar = NSToolbar(identifier: "main")
        w.toolbarStyle = .unifiedCompact

        let button = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "重新整理")!,
                              target: self, action: #selector(refresh))
        button.bezelStyle = .texturedRounded
        button.toolTip = "重新整理（⌘R）"
        let sp = NSProgressIndicator()
        sp.style = .spinning; sp.controlSize = .small; sp.isDisplayedWhenStopped = false
        let accessory = NSStackView(views: [sp, button])
        accessory.spacing = 8
        accessory.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 10)
        let acc = NSTitlebarAccessoryViewController()
        acc.view = accessory
        acc.layoutAttribute = .trailing
        w.addTitlebarAccessoryViewController(acc)
        refreshButton = button; spinner = sp
        if running { sp.startAnimation(nil); button.isEnabled = false }

        w.contentView = web
        window = w
        if FileManager.default.fileExists(atPath: htmlURL.path) { load() }
    }

    func load() {
        guard let web = web else { return }
        // 每次加上時間參數，避免讀到舊的快取
        var comps = URLComponents(url: htmlURL, resolvingAgainstBaseURL: false)!
        comps.query = "t=\(Int(Date().timeIntervalSince1970))"
        web.loadFileURL(comps.url!, allowingReadAccessTo: dataDir)
    }

    func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "重新整理", action: #selector(refresh), keyEquivalent: "r")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "結束 Token 用量面板", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let editMenu = NSMenu(title: "編輯")
        editMenu.addItem(withTitle: "拷貝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        let winItem = NSMenuItem(); main.addItem(winItem)
        let winMenu = NSMenu(title: "視窗")
        winMenu.addItem(withTitle: "關閉", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winMenu.addItem(withTitle: "縮到最小", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = winMenu
        NSApp.mainMenu = main
    }

    // MARK: 更新資料

    @objc func refresh() {
        if running { return }
        running = true
        updateStatusTitle()
        web?.evaluateJavaScript("window.setRefreshing && window.setRefreshing(true)")
        spinner?.startAnimation(nil)
        refreshButton?.isEnabled = false
        let script = Bundle.main.path(forResource: "build_dashboard", ofType: "py")!
        let dataDir = self.dataDir
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.arguments = [script, "--no-open"]
            var env = ProcessInfo.processInfo.environment
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            env["TOKEN_DASHBOARD_DIR"] = dataDir.path
            env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            p.environment = env
            let errPipe = Pipe()
            p.standardError = errPipe
            p.standardOutput = FileHandle.nullDevice
            var errText = ""
            do {
                try p.run()
                let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus != 0 { errText = String(data: data, encoding: .utf8) ?? "未知錯誤" }
            } catch {
                errText = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.running = false
                self.lastError = errText.isEmpty ? nil : errText.trimmingCharacters(in: .whitespacesAndNewlines)
                self.spinner?.stopAnimation(nil)
                self.refreshButton?.isEnabled = true
                self.updateStatusTitle()
                if errText.isEmpty {
                    self.load()
                } else {
                    self.web?.evaluateJavaScript("window.setRefreshing && window.setRefreshing(false)")
                    if let w = self.window, w.isVisible {
                        let a = NSAlert()
                        a.messageText = "更新面板時出錯"
                        a.informativeText = String(errText.suffix(800))
                        a.beginSheetModal(for: w)
                    }
                }
            }
        }
    }

    // 面板裡的外部連結用預設瀏覽器開
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.scheme == "http" || url.scheme == "https" {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "refresh" { refresh() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // 不佔 Dock，只在選單列
app.run()
