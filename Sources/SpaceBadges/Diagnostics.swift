import Foundation

enum Mode: String, Codable {
    case readOnly, single, all
    var title: String {
        switch self {
        case .readOnly: return "読み取り専用"
        case .single: return "仮バッジ1枚"
        case .all: return "全件と性能"
        }
    }
}
struct Diagnostic {
    // Only the explicit schema below can reach disk. No AX strings, bundle IDs, PIDs or pointer positions.
    struct Display: Codable {
        let screen: Int
        let finding: Finding
        let list: CGRect?
        let matched, unknown, displayed: Int
        var partialRead: Bool? = nil
    }
    struct Measurement: Codable {
        let screen: Int
        let id: Int
        let rect: CGRect?
        let apps: [Int]
        let reason: Reason
        let suppression: Reason?
    }
    struct Event: Codable {
        let ms: Int
        let finding: Finding
        let host: Int
        let viaPoint: Bool
        let roles: [String: Int]
        let list: CGRect?
        let displays: [Display]
        let rows: [Measurement]
        let noHover: Bool
        let matched, unknown, displayed, pool: Int
        let queryMS, commandMS: Double
        let transition: String?
    }
    struct Report: Codable {
        let mode: Mode
        let durationMS, peakMatched, peakNoHoverApps: Int
        let showMedianMS, hideMedianMS: Double?
        let samples: [Event]

        // Aggregate by anonymized display ID, even when the AX traversal order changes.
        // Displayed counts are draw requests, not proof of visibility on the monitor.
        var displaySummary: [String] {
            guard mode == .all else { return [] }
            let observations = samples.flatMap(\.displays).filter { $0.screen > 0 }
            let ids = Set(observations.map(\.screen)).sorted()
            guard !ids.isEmpty else { return [] }
            let simultaneous = samples.map { $0.displays.filter { $0.finding == .expanded }.count }.max() ?? 0
            var lines = ["同時に展開を検出　最大 \(simultaneous)画面"]
            let incomplete = samples.filter { ($0.roles["incompleteWindowLookup"] ?? 0) > 0 }.count
            if incomplete > 0 { lines.append("ウインドウ一覧の取得が一部未完了　\(incomplete)回") }
            for id in ids {
                let records = observations.filter { $0.screen == id }
                let open = records.filter { $0.finding == .expanded }
                let timeouts = records.filter { $0.finding == .timeout || $0.partialRead == true }.count
                let shown = open.map(\.displayed).max() ?? 0
                let unknown = open.map(\.unknown).max() ?? 0
                let suppressed = open.map { $0.matched - $0.displayed }.max() ?? 0
                lines.append("画面\(id)　展開 \(open.count)回　表示指示 最大\(shown)枚　取得中断 \(timeouts)回")
                let grouped =
                    samples.map { sample in
                        sample.rows.filter { $0.screen == id && $0.reason == .displayTitleGroup }.count
                    }.max() ?? 0
                if grouped > 0 { lines.append("　同じ画面のウインドウ名で照合　最大\(grouped)枚") }
                if unknown > 0 || suppressed > 0 {
                    lines.append("　未判定 最大\(unknown)枚　配置・アイコン取得不可 最大\(suppressed)枚")
                }
            }
            return lines
        }
    }
    let mode: Mode
    let start: TimeInterval
    private(set) var events: [Event] = []
    private(set) var peak = 0
    private(set) var separate = 0
    private var screens: [UInt32: Int] = [:]
    private var ids: [String: Int] = [:]
    private var previouslyExpanded = false
    init(mode: Mode, start: TimeInterval) {
        self.mode = mode
        self.start = start
    }
    func active(_ now: TimeInterval) -> Bool { now < start + 30 }
    static func offTiles(_ sample: Sample, pointer: CGPoint, screen: Screen) -> Bool {
        // Exclude unknown geometry as well. A missing frame cannot prove a lack of hover.
        sample.tiles.allSatisfy { item in
            guard let frame = item.rect else { return false }
            return !screen.convert(frame).contains(pointer)
        }
    }
    static func distinct(_ sample: Sample) -> Int {
        Set(sample.matched.flatMap { $0.match.apps.map(\.bundle) }).count
    }
    mutating func record(
        _ sample: Sample, at time: TimeInterval, offTiles: Bool, plans: [Badge],
        shown: Set<Int>, pool: Int, query: Double, command: Double
    ) {
        record(
            Survey(sample), at: time, offTiles: offTiles, plans: plans,
            shown: Set(shown.map { TileKey(display: sample.display, tile: $0) }),
            pool: pool, query: query, command: command)
    }

    mutating func record(
        _ survey: Survey, at time: TimeInterval, offTiles: Bool, plans: [Badge],
        shown: Set<TileKey>, pool: Int, query: Double, command: Double
    ) {
        guard active(time) && events.count < 400 else { return }
        let count = survey.matched.count
        peak = max(peak, count)
        if offTiles && survey.finding == .expanded { separate = max(separate, survey.distinct) }
        var rows: [Measurement] = []
        var displays: [Display] = []
        for sample in survey.rows {
            if screens[sample.display] == nil { screens[sample.display] = screens.count + 1 }
            guard let screen = screens[sample.display] else { continue }
            displays.append(
                Display(
                    screen: screen, finding: sample.finding, list: sample.listFrame,
                    matched: sample.matched.count, unknown: sample.finding == .expanded ? sample.unknown : 0,
                    displayed: shown.filter { $0.display == sample.display }.count,
                    partialRead: sample.partialRead ? true : nil))
            for tile in sample.tiles {
                let aliases = tile.match.apps.compactMap { app -> Int? in
                    if ids[app.bundle] == nil { ids[app.bundle] = ids.count + 1 }
                    return ids[app.bundle]
                }
                let key = TileKey(display: sample.display, tile: tile.id)
                var suppression: Reason?
                if !aliases.isEmpty, mode == .all, !shown.contains(key) {
                    suppression = plans.contains { $0.key == key } ? .noIcon : .unsafeLayout
                }
                rows.append(
                    Measurement(
                        screen: screen, id: tile.id, rect: tile.rect, apps: aliases,
                        reason: tile.match.reason, suppression: suppression))
            }
        }
        var transition: String?
        if mode != .readOnly {
            if !previouslyExpanded && !shown.isEmpty { transition = "show" }
            if previouslyExpanded && shown.isEmpty { transition = "hide" }
            previouslyExpanded = !shown.isEmpty
        }
        events.append(
            Event(
                ms: Int((time - start) * 1000), finding: survey.finding, host: survey.rows.first?.host ?? 0,
                viaPoint: survey.rows.contains(where: { $0.viaPoint }), roles: survey.roles,
                list: survey.rows.first?.listFrame, displays: displays, rows: rows,
                noHover: offTiles, matched: count, unknown: survey.unknown, displayed: shown.count, pool: pool,
                queryMS: query * 1000, commandMS: command * 1000, transition: transition))
    }
    func report(now: TimeInterval) -> Report {
        func median(_ direction: String) -> Double? {
            let times = events.filter { $0.transition == direction }.map(\.commandMS).sorted()
            guard !times.isEmpty else { return nil }
            return (times[(times.count - 1) / 2] + times[times.count / 2]) / 2
        }
        return Report(
            mode: mode, durationMS: min(30000, Int((now - start) * 1000)),
            peakMatched: peak, peakNoHoverApps: separate,
            showMedianMS: median("show"), hideMedianMS: median("hide"), samples: events)
    }
    static func write(_ report: Report, to directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let destination = directory.appendingPathComponent("diagnosis-\(report.mode.rawValue).json")
        let data = try JSONEncoder().encode(report)
        try data.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }
}
