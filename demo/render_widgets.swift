// 用示範資料畫出桌面小工具與選單列的示意圖（README 用，不含真實用量）
// 用法：見 demo/make_images.sh
import SwiftUI
import AppKit

@MainActor func save<V: View>(_ v: V, _ name: String) {
    let r = ImageRenderer(content: v.environment(\.colorScheme, .light)); r.scale = 2
    let rep = NSBitmapImageRep(data: r.nsImage!.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
}

let desktop = LinearGradient(colors: [Color(red: 0.55, green: 0.70, blue: 0.86), Color(red: 0.80, green: 0.66, blue: 0.78)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)

struct Card<C: View>: View {
    let w: CGFloat; let h: CGFloat; @ViewBuilder let content: C
    var body: some View {
        content.padding(16).frame(width: w, height: h)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.97)))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
}

struct Widgets: View {
    var body: some View {
        HStack(spacing: 18) {
            Card(w: 170, h: 170) { SmallView(entry: Load.sample, window: "5h") }
            Card(w: 170, h: 170) { SmallView(entry: Load.sample, window: "weekly") }
            Card(w: 364, h: 170) { MediumView(entry: Load.sample) }
        }
        .padding(28).background(desktop)
    }
}

// 選單列示意：標題顯示「兩個都顯示」，並展開「選單列顯示」子選單
struct MenuMock: View {
    let mono = Font.system(size: 13).monospacedDigit()
    func row(_ name: String, _ remain: Int, _ reset: String) -> some View {
        Text(L("\(name)　剩 \(remain)%　·　\(reset)", "\(name)  \(remain)% left  ·  \(reset)")).font(mono)
            .padding(.horizontal, 14).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
    }
    func header(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .bold)).padding(.horizontal, 14).padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    func item(_ s: String, _ key: String = "", check: Bool = false, arrow: Bool = false, hi: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(check ? "✓" : " ").font(.system(size: 12, weight: .semibold)).frame(width: 12)
            Text(s).font(.system(size: 13))
            Spacer()
            if !key.isEmpty { Text(key).font(.system(size: 13)).foregroundStyle(hi ? .white.opacity(0.8) : .secondary) }
            if arrow { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
        }
        .foregroundStyle(hi ? .white : .primary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(hi ? Color.accentColor : .clear))
        .padding(.horizontal, 5)
    }
    var sep: some View { Divider().padding(.horizontal, 14).padding(.vertical, 4) }
    func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { c() }.padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.96)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(.black.opacity(0.12)))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }
    var body: some View {
        let five = L("5 小時限制", "5-hour limit"), week = L("每週上限", "Weekly limit")
        VStack(alignment: .leading, spacing: 0) {
            // 選單列
            HStack(spacing: 18) {
                Spacer()
                (Text("C ") + Text("66/42%").fontWeight(.medium) + Text("  G ") + Text("53/78%").fontWeight(.medium))
                    .font(.system(size: 13).monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.3)))
                Image(systemName: "wifi"); Image(systemName: "battery.75percent")
                Text(L("12月7日 週一 下午 2:30", "Mon 7 Dec 2:30 PM"))
            }
            .font(.system(size: 13)).foregroundStyle(.black.opacity(0.85))
            .padding(.horizontal, 16).frame(height: 28).background(.white.opacity(0.55))

            HStack(alignment: .top, spacing: 2) {
                panel {
                    header(L("Claude（Pro）", "Claude (Pro)"))
                    row(five, 66, L("3 小時 12 分後重置", "Resets in 3h 12m")); row(week, 42, L("2 天 5 小時後重置", "Resets in 2d 5h"))
                    sep
                    header("Antigravity · Gemini")
                    row(five, 53, L("1 小時 40 分後重置", "Resets in 1h 40m")); row(week, 78, L("5 天 2 小時後重置", "Resets in 5d 2h"))
                    sep
                    header(L("Antigravity · Claude 與 GPT", "Antigravity · Claude and GPT"))
                    row(five, 100, L("尚未使用", "Not used yet")); row(week, 100, L("尚未使用", "Not used yet"))
                    sep
                    Text(L("資料更新於 12/7 14:24", "Updated 12/7 14:24")).font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 3)
                    item(L("重新整理", "Refresh"), "⌘R")
                    item(L("打開完整面板", "Open Dashboard"), "⌘D")
                    sep
                    item(L("選單列顯示", "Show in Menu Bar"), arrow: true, hi: true)
                    item(L("登入時自動開啟", "Open at Login"), check: true)
                    item(L("結束 Token 用量面板", "Quit Token Dashboard"), "⌘Q")
                }
                .frame(width: isChinese ? 330 : 360)
                panel {
                    item(L("5 小時限制", "5-Hour Limit"))
                    item(L("本週上限", "Weekly Limit"))
                    item(L("兩個都顯示", "Both"), check: true)
                }
                .frame(width: 170)
                .padding(.top, 298)
            }
            .padding(.leading, isChinese ? 250 : 210).padding(.trailing, 16).padding(.top, 2)
        }
        .frame(width: 780, height: 520, alignment: .top)
        .background(desktop)
    }
}

@main enum Render { @MainActor static func main() {
    let lang = isChinese ? "zh" : "en"
    save(Widgets(), "widgets-\(lang).png")
    save(MenuMock(), "menubar-\(lang).png")
}}
