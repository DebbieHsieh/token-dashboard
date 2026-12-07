// 選單列 App 與桌面小工具共用：讀 build_dashboard.py 寫出的 limits.json、ag_limits.json
import Foundation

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
    static func effectiveUsed(_ r: LimitRow, at now: Date = Date()) -> Int {
        if let t = r.resetsAt, t < now { return 0 }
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

    static func until(_ d: Date, from now: Date = Date()) -> String {
        let s = Int(d.timeIntervalSince(now))
        if s <= 0 { return "已重置" }
        let days = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        if days > 0 { return "\(days) 天 \(h) 小時後重置" }
        if h > 0 { return "\(h) 小時 \(m) 分後重置" }
        return "\(m) 分後重置"
    }
}
