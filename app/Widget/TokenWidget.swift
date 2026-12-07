// Token 用量面板：桌面小工具（WidgetKit）
// 讀選單列 App 寫在 ~/Library/Application Support/TokenDashboard/ 的上限 JSON，
// 小工具本身不跑任何指令；App 每次更新完會通知小工具重畫。
import WidgetKit
import SwiftUI

// 小工具在沙盒裡，家目錄要用真正的使用者家目錄，不是沙盒容器
func dataDir() -> URL {
    let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
    return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/TokenDashboard")
}

struct Meter: Identifiable {
    let id = UUID()
    let window: String     // "5h" 或 "weekly"
    var name: String { window == "5h" ? L("5 小時", "5-hour") : window == "weekly" ? L("每週", "Weekly") : window }
    let remain: Int        // 剩餘百分比
    let reset: String      // 重置倒數
    var low: Bool { remain <= 20 }
}

struct Provider: Identifiable {
    let id = UUID()
    let name: String       // Claude、Gemini
    let meters: [Meter]
    func meter(_ window: String) -> Meter? { meters.first { $0.window == window } }
}

struct Entry: TimelineEntry {
    let date: Date
    let providers: [Provider]
    let readAt: Date?
}

enum Load {
    static func providers(at now: Date) -> [Provider] {
        let dir = dataDir()
        func meters(_ g: LimitGroup) -> [Meter] {
            g.rows.map { r in
                let used = Limits.effectiveUsed(r, at: now)
                let reset = r.resetsAt.map { Limits.until($0, from: now) } ?? L("尚未使用", "Not used yet")
                return Meter(window: r.window, remain: 100 - used, reset: reset)
            }
        }
        var out: [Provider] = []
        if let c = Limits.claude(dir) { out.append(Provider(name: "Claude", meters: meters(c))) }
        if let g = Limits.antigravity(dir).first(where: { $0.title.contains("Gemini") }) {
            out.append(Provider(name: "Gemini", meters: meters(g)))
        }
        return out
    }

    static func readAt() -> Date? {
        let url = dataDir().appendingPathComponent("limits.json")
        let ag = dataDir().appendingPathComponent("ag_limits.json")
        let dates = [url, ag].compactMap {
            (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date
        }
        return dates.max()
    }

    static let sample = Entry(date: Date(), providers: [
        Provider(name: "Claude", meters: [Meter(window: "5h", remain: 66, reset: L("3 小時 12 分後重置", "Resets in 3h 12m")),
                                          Meter(window: "weekly", remain: 42, reset: L("2 天 5 小時後重置", "Resets in 2d 5h"))]),
        Provider(name: "Gemini", meters: [Meter(window: "5h", remain: 53, reset: L("1 小時 40 分後重置", "Resets in 1h 40m")),
                                          Meter(window: "weekly", remain: 78, reset: L("5 天 2 小時後重置", "Resets in 5d 2h"))]),
    ], readAt: Date())
}

struct TimelineSource: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Load.sample }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let now = Date()
        let ps = Load.providers(at: now)
        // 小工具圖庫預覽時若還沒有資料，顯示示範數字
        completion(ps.isEmpty && context.isPreview ? Load.sample : Entry(date: now, providers: ps, readAt: Load.readAt()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // 往後 2 小時每 15 分鐘一筆，倒數與「已重置」會跟著變；App 更新資料時會再叫小工具重讀
        let now = Date(), readAt = Load.readAt()
        let entries = (0..<8).map { i -> Entry in
            let t = now.addingTimeInterval(Double(i) * 15 * 60)
            return Entry(date: t, providers: Load.providers(at: t), readAt: readAt)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - 畫面

let accent = Color(red: 0.15, green: 0.49, blue: 0.88)   // 與面板的 --series-1 一致
let warn = Color(red: 0.85, green: 0.47, blue: 0.02)     // 與面板的 --warn 一致

struct Bar: View {
    let remain: Int
    let low: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(low ? warn : accent)
                    .frame(width: max(geo.size.width * CGFloat(remain) / 100, remain > 0 ? 4 : 0))
            }
        }
        .frame(height: 5)
    }
}

struct Ring: View {
    let provider: Provider?
    let label: String
    let window: String
    var body: some View {
        let m = provider?.meter(window)
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 7)
                Circle()
                    .trim(from: 0, to: CGFloat(m?.remain ?? 0) / 100)
                    .stroke(m?.low == true ? warn : accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(m.map { "\($0.remain)%" } ?? "–")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
            }
            .frame(width: 54, height: 54)
            Text(m?.low == true ? "⚠️ \(label)" : label)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct SmallView: View {
    let entry: Entry
    let window: String   // "5h" 或 "weekly"
    func find(_ n: String) -> Provider? { entry.providers.first { $0.name == n } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(window == "weekly" ? L("本週上限剩餘", "Weekly limit left") : L("5 小時限制剩餘", "5-hour limit left")).font(.caption).fontWeight(.semibold).lineLimit(1)
            HStack(spacing: 4) {
                Ring(provider: find("Claude"), label: "Claude", window: window)
                Ring(provider: find("Gemini"), label: "Gemini", window: window)
            }
            Spacer(minLength: 0)
            Footer(entry: entry)
        }
    }
}

struct MediumView: View {
    let entry: Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if entry.providers.isEmpty {
                Empty()
            } else {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(entry.providers) { p in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(p.name).font(.caption).fontWeight(.semibold).lineLimit(1)
                            ForEach(p.meters) { m in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                        Text(m.name).font(.caption2).foregroundStyle(.secondary)
                                        Spacer(minLength: 2)
                                        Text((m.low ? "⚠️ " : "") + L("剩 \(m.remain)%", "\(m.remain)% left"))
                                            .font(.caption2).fontWeight(.medium).monospacedDigit()
                                    }
                                    .lineLimit(1)
                                    Bar(remain: m.remain, low: m.low)
                                    Text(m.reset).font(.system(size: 9)).foregroundStyle(.secondary)
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Spacer(minLength: 0)
            Footer(entry: entry)
        }
    }
}

struct Empty: View {
    var body: some View {
        Text(L("還沒有資料\n請打開 Token 用量面板按「重新整理」", "No data yet.\nOpen Token Dashboard and click Refresh."))
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct Footer: View {
    let entry: Entry
    var body: some View {
        if let r = entry.readAt {
            Text(L("更新於 ", "Updated ") + r.formatted(.dateTime.hour().minute().locale(Locale(identifier: L("zh-TW", "en-US")))))
                .font(.system(size: 9)).foregroundStyle(.tertiary).lineLimit(1)
        }
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var window = "5h"
    var body: some View {
        Group {
            if family == .systemSmall { SmallView(entry: entry, window: window) } else { MediumView(entry: entry) }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct TokenWidgets: WidgetBundle {
    var body: some Widget {
        TokenWidget()
        WeeklyWidget()
    }
}

// 小型：本週上限（中型本來就同時有 5 小時與每週）
struct WeeklyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TokenWeekly", provider: TimelineSource()) { WidgetView(entry: $0, window: "weekly") }
            .configurationDisplayName(L("Token 用量 · 本週", "Token Usage · Weekly"))
            .description(L("Claude 與 Antigravity 本週上限剩多少。", "How much of your Claude and Antigravity weekly limits is left."))
            .supportedFamilies([.systemSmall])
    }
}

struct TokenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TokenLimits", provider: TimelineSource()) { WidgetView(entry: $0) }
            .configurationDisplayName(L("Token 用量", "Token Usage"))
            .description(L("Claude 與 Antigravity 方案上限剩多少。", "How much of your Claude and Antigravity plan limits is left."))
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
