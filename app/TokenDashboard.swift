// Token 用量面板
// 選單列常駐顯示 Claude 與 Antigravity（Gemini）5 小時限制剩餘百分比，點開看四個上限與重置時間；
// 「打開完整面板」顯示 build_dashboard.py 產生的網頁面板。
// 開啟時與每 15 分鐘自動更新；⌘R、選單或面板上的「重新整理」可手動更新。
import Cocoa
import WebKit
import ServiceManagement
import WidgetKit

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

    // 選單列要顯示哪個上限：5h、weekly 或 both（記在使用者偏好設定裡）
    var barMode: String {
        get { UserDefaults.standard.string(forKey: "barMode") ?? "5h" }
        set { UserDefaults.standard.set(newValue, forKey: "barMode"); updateStatusTitle() }
    }

    func updateStatusTitle() {
        guard let button = statusItem.button else { return }
        let claude = Limits.claude(dataDir)
        let gemini = Limits.antigravity(dataDir).first { $0.title.contains("Gemini") }
        func remain(_ g: LimitGroup?, _ name: String) -> Int? {
            g?.rows.first(where: { $0.window == name }).map { 100 - Limits.effectiveUsed($0) }
        }
        func left(_ g: LimitGroup?) -> (String, Bool) {
            let names = barMode == "weekly" ? ["weekly"] : barMode == "both" ? ["5h", "weekly"] : ["5h"]
            let vals = names.map { remain(g, $0) }
            if vals.allSatisfy({ $0 == nil }) { return ("–", false) }
            let text = vals.map { $0.map(String.init) ?? "–" }.joined(separator: "/") + "%"
            return (text, vals.contains { ($0 ?? 100) <= 20 })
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
        let what = barMode == "weekly" ? L("本週上限剩餘", "Weekly limit left") : barMode == "both" ? L("5 小時限制／本週上限剩餘", "5-hour / weekly limit left") : L("5 小時限制剩餘", "5-hour limit left")
        button.toolTip = L("\(what)：C = Claude，G = Antigravity Gemini", "\(what): C = Claude, G = Antigravity Gemini")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let groups = [Limits.claude(dataDir)].compactMap { $0 } + Limits.antigravity(dataDir)
        if groups.isEmpty {
            menu.addItem(disabled(L("還沒有資料，請按「重新整理」", "No data yet. Click Refresh.")))
        }
        for (i, g) in groups.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            menu.addItem(info(g.title, bold: true))
            for r in g.rows {
                let used = Limits.effectiveUsed(r)
                let reset = r.resetsAt.map { Limits.until($0) } ?? L("尚未使用", "Not used yet")
                let warn = used >= 80 ? "  ⚠️" : ""
                menu.addItem(info(L("\(r.name)　剩 \(100 - used)%　·　\(reset)\(warn)", "\(r.name)  \(100 - used)% left  ·  \(reset)\(warn)")))
            }
        }
        menu.addItem(.separator())
        if let read = Limits.claude(dataDir).flatMap({ _ in readTime() }) {
            menu.addItem(disabled(L("資料更新於 \(read)", "Updated \(read)")))
        }
        if let err = lastError { menu.addItem(disabled(L("上次更新失敗：", "Last refresh failed: ") + err.prefix(60))) }
        menu.addItem(item(running ? L("更新中…", "Updating…") : L("重新整理", "Refresh"), #selector(refresh), "r", enabled: !running))
        menu.addItem(item(L("打開完整面板", "Open Dashboard"), #selector(showWindow), "d"))
        menu.addItem(.separator())
        let barItem = NSMenuItem(title: L("選單列顯示", "Show in Menu Bar"), action: nil, keyEquivalent: "")
        let barMenu = NSMenu()
        for (mode, title) in [("5h", L("5 小時限制", "5-Hour Limit")), ("weekly", L("本週上限", "Weekly Limit")), ("both", L("兩個都顯示", "Both"))] {
            let i = item(title, #selector(setBarMode(_:)), "")
            i.representedObject = mode
            i.state = barMode == mode ? .on : .off
            barMenu.addItem(i)
        }
        barItem.submenu = barMenu
        menu.addItem(barItem)
        let login = item(L("登入時自動開啟", "Open at Login"), #selector(toggleLogin), "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item(L("結束 Token 用量面板", "Quit Token Dashboard"), #selector(quit), "q"))
    }

    func readTime() -> String? {
        let url = dataDir.appendingPathComponent("limits.json")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let d = attrs[.modificationDate] as? Date else { return nil }
        let f = DateFormatter(); f.dateFormat = "M/d HH:mm"
        return f.string(from: d)
    }

    /// 上限資訊列：用一般（非停用）項目，文字才不會被系統變灰；點了打開完整面板
    func info(_ s: String, bold: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: s, action: #selector(showWindow), keyEquivalent: "")
        i.target = self
        let font = bold ? NSFont.boldSystemFont(ofSize: 13) : NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        i.attributedTitle = NSAttributedString(string: s, attributes: [.font: font])
        return i
    }

    // 自訂結束動作：用系統的 terminate: 時 macOS 會自動加圖示，讓選單對不齊
    @objc func quit() { NSApp.terminate(nil) }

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

    @objc func setBarMode(_ sender: NSMenuItem) {
        if let mode = sender.representedObject as? String { barMode = mode }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = L("無法設定登入時自動開啟", "Couldn’t turn on Open at Login")
            a.informativeText = error.localizedDescription + L("\n\n可以改到「系統設定 › 一般 › 登入項目」手動加入 Token 用量面板。", "\n\nYou can add Token Dashboard yourself in System Settings › General › Login Items.")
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
        w.title = L("Token 用量面板", "Token Dashboard")
        w.minSize = NSSize(width: 420, height: 400)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        w.setFrameAutosaveName("TokenDashboardWindow")
        w.toolbar = NSToolbar(identifier: "main")
        w.toolbarStyle = .unifiedCompact

        let button = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: L("重新整理", "Refresh"))!,
                              target: self, action: #selector(refresh))
        button.bezelStyle = .texturedRounded
        button.toolTip = L("重新整理（⌘R）", "Refresh (⌘R)")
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
        appMenu.addItem(withTitle: L("重新整理", "Refresh"), action: #selector(refresh), keyEquivalent: "r")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("結束 Token 用量面板", "Quit Token Dashboard"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let editMenu = NSMenu(title: L("編輯", "Edit"))
        editMenu.addItem(withTitle: L("拷貝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("全選", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        let winItem = NSMenuItem(); main.addItem(winItem)
        let winMenu = NSMenu(title: L("視窗", "Window"))
        winMenu.addItem(withTitle: L("關閉", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winMenu.addItem(withTitle: L("縮到最小", "Minimize"), action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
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
                if p.terminationStatus != 0 { errText = String(data: data, encoding: .utf8) ?? L("未知錯誤", "Unknown error") }
            } catch {
                errText = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.running = false
                self.lastError = errText.isEmpty ? nil : errText.trimmingCharacters(in: .whitespacesAndNewlines)
                self.spinner?.stopAnimation(nil)
                self.refreshButton?.isEnabled = true
                self.updateStatusTitle()
                WidgetCenter.shared.reloadAllTimelines()  // 桌面小工具跟著更新
                if errText.isEmpty {
                    self.load()
                } else {
                    self.web?.evaluateJavaScript("window.setRefreshing && window.setRefreshing(false)")
                    if let w = self.window, w.isVisible {
                        let a = NSAlert()
                        a.messageText = L("更新面板時出錯", "Couldn’t refresh the dashboard")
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

@main
enum Main {
    static let delegate = AppDelegate()
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)  // 不佔 Dock，只在選單列
        app.run()
    }
}
