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
        var menuLookup: MenuLookup? = nil
        var menuEvidence: MenuEvidence? = nil
        var groupLookups: [WindowLookup]? = nil
        var missingPanels: Int? = nil
        var recreatedPanels: Int? = nil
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
            if simultaneous == 0 {
                lines.append("診断中に Control＋↑ を押し、画面上端でサムネイルを展開してください")
            }
            let incomplete = samples.filter { ($0.roles["incompleteWindowLookup"] ?? 0) > 0 }.count
            if incomplete > 0 { lines.append("全画面共通のウインドウ一覧が一部未完了　\(incomplete)回") }
            for id in ids {
                let records = observations.filter { $0.screen == id }
                let open = records.filter { $0.finding == .expanded }
                let timeouts = records.filter { $0.finding == .timeout || $0.partialRead == true }.count
                let shown = open.map(\.displayed).max() ?? 0
                let unknown = open.map(\.unknown).max() ?? 0
                let suppressed = open.map { $0.matched - $0.displayed }.max() ?? 0
                lines.append("画面\(id)　展開 \(open.count)回　表示指示 最大\(shown)枚　取得中断 \(timeouts)回")
                let checks = open.compactMap(\.missingPanels)
                if !checks.isEmpty {
                    let retries = open.compactMap(\.recreatedPanels).reduce(0, +)
                    lines.append("　パネル確認 \(checks.count)回　表示一覧に不在 最大\(checks.max() ?? 0)枚　再作成 延べ\(retries)枚")
                }
                let grouped =
                    samples.map { sample in
                        sample.rows.filter { $0.screen == id && $0.reason == .displayTitleGroup }.count
                    }.max() ?? 0
                if grouped > 0 { lines.append("　同じ画面のウインドウ名で照合　最大\(grouped)枚") }
                let menu = open.compactMap(\.menuLookup)
                if !menu.isEmpty {
                    let successes = menu.filter { $0 == .matched }.count
                    let missing = menu.filter { $0 == .noGroup }.count
                    let failed = menu.filter { $0 == .unavailable }.count
                    let mismatch = menu.filter { $0 == .mismatch }.count
                    let geometry = menu.filter { $0 == .geometryUnavailable }.count
                    lines.append("　窓メニューで補完 \(successes)回　同じアプリの窓が2枚未満 \(missing)回")
                    if let last = open.compactMap(\.menuEvidence).last {
                        lines.append("　直近の単独候補　窓 \(last.windows)件　タイル \(last.tiles)枚　メニュー名一致 \(last.matches)枚")
                    }
                    if geometry > 0 { lines.append("　窓の位置を取得できず \(geometry)回") }
                    if failed + mismatch > 0 {
                        lines.append("　窓メニュー取得不可 \(failed)回　照合不成立 \(mismatch)回")
                    }
                }
                let groups = open.flatMap { $0.groupLookups ?? [] }
                if !groups.isEmpty {
                    let counts = Dictionary(grouping: groups, by: { $0 }).mapValues(\.count)
                    lines.append("　窓メニュー対象のアプリ延べ\(groups.count)件　一覧が空 \(counts[.empty, default: 0])件　全画面なし \(counts[.notFullScreen, default: 0])件")
                    lines.append("　属性不足 \(counts[.missingAttribute, default: 0])件　照会未完了 \(counts[.incomplete, default: 0])件　候補あり \(counts[.available, default: 0])件")
                }
                if unknown > 0 || suppressed > 0 {
                    lines.append("　未判定 最大\(unknown)枚　配置・アイコン取得不可 最大\(suppressed)枚")
                }
                if unknown > 0 {
                    // Compare events, not independent maxima. A missing lookup is
                    // different from a successful read returning zero windows.
                    let misses = samples.filter { event in
                        event.displays.contains {
                            $0.screen == id && $0.finding == .expanded && $0.unknown > 0
                        }
                    }
                    let partial = misses.filter { ($0.roles["incompleteWindowLookup"] ?? 0) > 0 }.count
                    let lookups = misses.compactMap { $0.roles["fullWindows"] }
                    let empty = lookups.filter { $0 == 0 }.count
                    lines.append("　未判定あり \(misses.count)回　うち一覧未完了と同時 \(partial)回")
                    if !lookups.isEmpty {
                        lines.append("　未判定時の一覧照会 \(lookups.count)回　全画面の候補0件 \(empty)回")
                    }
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
        shown: Set<TileKey>, pool: Int, query: Double, command: Double, panelCheck: PanelCheck? = nil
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
            let checked = panelCheck.flatMap { check in
                check.checked.contains { $0.display == sample.display } ? check : nil
            }
            displays.append(
                Display(
                    screen: screen, finding: sample.finding, list: sample.listFrame,
                    matched: sample.matched.count, unknown: sample.finding == .expanded ? sample.unknown : 0,
                    displayed: shown.filter { $0.display == sample.display }.count,
                    partialRead: sample.partialRead ? true : nil, menuLookup: sample.menuLookup,
                    menuEvidence: sample.menuEvidence, groupLookups: sample.groupLookups,
                    missingPanels: checked.map { $0.missing.filter { $0.display == sample.display }.count },
                    recreatedPanels: checked.map { $0.retry.filter { $0.display == sample.display }.count }))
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
    static func save(_ report: Report, to directory: URL, fallback: URL?) throws -> URL {
        do {
            try write(report, to: directory)
            return directory
        } catch {
            guard let fallback else { throw error }
            try write(report, to: fallback)
            return fallback
        }
    }

    private static func write(_ report: Report, to directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let destination = directory.appendingPathComponent("diagnosis-\(report.mode.rawValue).json")
        let data = try JSONEncoder().encode(report)
        try data.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }
}
