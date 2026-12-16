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
    struct Measurement: Codable {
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
    }
    let mode: Mode
    let start: TimeInterval
    private(set) var events: [Event] = []
    private(set) var peak = 0
    private(set) var separate = 0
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
        guard active(time) && events.count < 400 else { return }
        let count = sample.matched.count
        peak = max(peak, count)
        if offTiles && sample.finding == .expanded { separate = max(separate, Self.distinct(sample)) }
        var rows: [Measurement] = []
        for tile in sample.tiles {
            let aliases = tile.match.apps.compactMap { app -> Int? in
                if ids[app.bundle] == nil { ids[app.bundle] = ids.count + 1 }
                return ids[app.bundle]
            }
            var suppression: Reason?
            if !aliases.isEmpty, mode == .all, !shown.contains(tile.id) {
                suppression = plans.contains { $0.tile == tile.id } ? .noIcon : .unsafeLayout
            }
            rows.append(
                Measurement(
                    id: tile.id, rect: tile.rect, apps: aliases,
                    reason: tile.match.reason, suppression: suppression))
        }
        var transition: String?
        if mode != .readOnly {
            if !previouslyExpanded && !shown.isEmpty { transition = "show" }
            if previouslyExpanded && sample.finding != .expanded { transition = "hide" }
            previouslyExpanded = !shown.isEmpty
        }
        events.append(
            Event(
                ms: Int((time - start) * 1000), finding: sample.finding, host: sample.host,
                viaPoint: sample.viaPoint, roles: sample.roleCounts, list: sample.listFrame, rows: rows,
                noHover: offTiles, matched: count, unknown: sample.unknown, displayed: shown.count, pool: pool,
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
