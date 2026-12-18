import Foundation

// Print aggregates only. Never echo unknown fields or the source file on decoding failure.
struct Row: Decodable {
    let suppression, reason: String?
}
struct Display: Decodable {
    let screen, matched, unknown, displayed: Int
    let finding: String
}
struct Event: Decodable {
    let displays: [Display]?
    let ms: Int
    let finding: String
    let rows: [Row]
    let roles: [String: Int]?
    let displayed, unknown, pool: Int
    let queryMS: Double
    let transition: String?
}
struct Report: Decodable {
    let durationMS, peakMatched, peakNoHoverApps: Int
    let showMedianMS, hideMedianMS: Double?
    let samples: [Event]
}
func format(_ number: Double?) -> String {
    guard let number else { return "未計測" }
    return String(format: "%.2f ms", number)
}
func median(_ values: [Double]) -> Double? {
    let v = values.sorted()
    return v.isEmpty ? nil : (v[(v.count - 1) / 2] + v[v.count / 2]) / 2
}
var found = false
for type in ["readOnly", "single", "all"] {
    let url = URL(fileURLWithPath: ".local/diagnosis-\(type).json")
    guard FileManager.default.fileExists(atPath: url.path) else { continue }
    found = true
    guard let data = try? Data(contentsOf: url), let r = try? JSONDecoder().decode(Report.self, from: data)
    else {
        print("\(type) の形式を確認してください。")
        continue
    }
    let active = r.samples.filter { $0.finding == "expanded" }
    let gaps = zip(r.samples, r.samples.dropFirst()).map { Double($1.ms - $0.ms) }
    let opens = r.samples.filter { $0.transition == "show" }.count
    let closes = r.samples.filter { $0.transition == "hide" }.count
    print("\(type)　\(r.durationMS) ms　全\(r.samples.count)標本　展開\(active.count)標本")
    print("  最大一致 \(r.peakMatched)枚　非ホバー最大 \(r.peakNoHoverApps)アプリ　未判定最大 \(active.map(\.unknown).max() ?? 0)枚")
    print("  表示指示最大 \(active.map(\.displayed).max() ?? 0)枚　最大パネル数 \(r.samples.map(\.pool).max() ?? 0)")
    print("  表示 \(opens)回 中央値 \(format(r.showMedianMS))　消去 \(closes)回 中央値 \(format(r.hideMedianMS))")
    print("  観測間隔中央値 \(format(median(gaps)))　照会中央値 \(format(median(r.samples.map(\.queryMS))))")
    let displays = r.samples.flatMap { $0.displays ?? [] }
    for id in Set(displays.map(\.screen)).sorted() {
        let frames = displays.filter { $0.screen == id && $0.finding == "expanded" }
        print(
            "  画面 \(id)　展開 \(frames.count)標本　最大一致 \(frames.map(\.matched).max() ?? 0)枚　表示指示最大 \(frames.map(\.displayed).max() ?? 0)枚　未判定最大 \(frames.map(\.unknown).max() ?? 0)枚"
        )
    }
    let split = active.map { $0.rows.filter { $0.reason == "splitPair" }.count }.max() ?? 0
    let shown =
        active.map { $0.rows.filter { $0.reason == "splitPair" && $0.suppression == nil }.count }.max() ?? 0
    if split > 0 {
        print("  Split View　最大一致 \(split)枚" + (type == "all" ? "　表示指示最大 \(shown)枚" : ""))
    }
    if let pair = active.max(by: {
        ($0.roles?["fixture1", default: 0] ?? 0) + ($0.roles?["fixture2", default: 0] ?? 0)
            < ($1.roles?["fixture1", default: 0] ?? 0) + ($1.roles?["fixture2", default: 0] ?? 0)
    }), let roles = pair.roles, roles["fixture1"] != nil || roles["fixture2"] != nil {
        print("  テストアプリの同時一致　A \(roles["fixture1",default:0])件　B \(roles["fixture2",default:0])件")
    }
    for key in ["idle", "noHost", "noList", "noRows", "otherDisplay", "timeout", "denied", "collapsed"] {
        let count = r.samples.filter { $0.finding == key }.count
        if count > 0 { print("  \(key)　\(count)標本") }
    }
    for key in ["noIcon", "unsafeLayout"] {
        let count = active.filter { $0.rows.contains { $0.suppression == key } }.count
        if count > 0 { print("  \(key)　\(count)標本") }
    }
}
if !found { print("実機の診断ファイルはありません。SpaceBadges の「診断開始（30秒）」を使用してください。") }
