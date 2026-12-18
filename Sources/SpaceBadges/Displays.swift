import AppKit

struct Screen: Equatable {
    let id: UInt32
    let primary: CGRect
    let only: Bool
    var scale: CGFloat
    let frame: CGRect

    init(id: UInt32, primary: CGRect, only: Bool, scale: CGFloat = 1, frame: CGRect? = nil) {
        self.id = id
        self.primary = primary
        self.only = only
        self.scale = scale
        self.frame = frame ?? primary
    }

    @MainActor static func connected() -> [Screen] {
        let screens = NSScreen.screens
        guard let primary = screens.first?.frame else { return [] }
        return screens.compactMap { display in
            guard let number = display.deviceDescription[.init("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return Screen(
                id: number.uint32Value, primary: primary, only: screens.count == 1,
                scale: display.backingScaleFactor, frame: display.frame)
        }
    }

    // NSScreen enumeration order is not part of the coordinate system. A real
    // change of main display, scale or origin still invalidates pending reads.
    static func sameConfiguration(_ before: [Screen], _ after: [Screen]) -> Bool {
        before.sorted { $0.id < $1.id } == after.sorted { $0.id < $1.id }
    }

    // All displays use the SAME upper-left AX origin. Only rounding is display-specific.
    var axFrame: CGRect {
        CGRect(
            x: frame.minX - primary.minX, y: primary.maxY - frame.maxY,
            width: frame.width, height: frame.height)
    }

    func convert(_ rect: CGRect) -> CGRect {
        CGRect(
            x: primary.minX + rect.minX, y: primary.maxY - rect.maxY,
            width: rect.width, height: rect.height)
    }

    func layoutBounds(_ rect: CGRect) -> CGRect {
        let points = convert(rect)
        let x = ceil(points.minX * scale) / scale
        let y = ceil(points.minY * scale) / scale
        return CGRect(
            x: x, y: y, width: max(0, floor(points.maxX * scale) / scale - x),
            height: max(0, floor(points.maxY * scale) / scale - y))
    }

    func inStrip(_ r: CGRect) -> Bool {
        let bounds = axFrame
        return r.width > 0 && r.height > 0 && r.minY >= bounds.minY - 2
            && r.midY <= bounds.minY + bounds.height * 0.23 && r.height < bounds.height * 0.38
            && r.minX >= bounds.minX - 2 && r.maxX <= bounds.maxX + 2
    }

    // An explicit but stale ID is never reassigned. Without an ID the complete
    // strip must be attributable to a single display, even with negative origins.
    static func owner(of list: CGRect?, display: UInt32?, among screens: [Screen]) -> Screen? {
        if let display, display != 0 {
            return screens.first { $0.id == display }
        }
        if screens.count == 1, screens.first?.only == true { return screens.first }
        guard let list else { return nil }
        let owners = screens.filter { $0.inStrip(list) }
        return owners.count == 1 ? owners.first : nil
    }
}

struct TileKey: Hashable {
    let display: UInt32
    let tile: Int
}

// One observation pass, one result per screen, including missing/collapsed rows.
// Never carry forward a display's last successful frame.
struct Survey {
    var rows: [Sample]
    var roles: [String: Int]
    init(_ rows: [Sample], roles: [String: Int] = [:]) {
        self.rows = rows
        self.roles = roles
    }
    init(_ sample: Sample) { self.init([sample], roles: sample.roleCounts) }

    var finding: Finding {
        if rows.contains(where: { $0.finding == .denied }) { return .denied }
        if rows.contains(where: { $0.finding == .expanded }) { return .expanded }
        return rows.first(where: { $0.finding != .idle })?.finding ?? .idle
    }
    var active: [Sample] { finding == .expanded ? rows.filter { $0.finding == .expanded } : [] }
    var matched: [Tile] { active.flatMap(\.matched) }
    var unknown: Int { active.reduce(0) { $0 + $1.unknown } }
    var distinct: Int { Set(matched.flatMap { $0.match.apps.map(\.bundle) }).count }
    func offTiles(_ pointer: CGPoint, screens: [Screen]) -> Bool {
        active.allSatisfy { row in
            guard let screen = screens.first(where: { $0.id == row.display }) else { return false }
            return Diagnostic.offTiles(row, pointer: pointer, screen: screen)
        }
    }

    func badges(on screens: [Screen], settings: Appearance) -> [Badge] {
        let counts = Dictionary(grouping: matched.flatMap { $0.match.apps }, by: \.bundle).mapValues(\.count)
        var seen = Set<UInt32>()
        return active.flatMap { sample -> [Badge] in
            guard seen.insert(sample.display).inserted,
                let screen = screens.first(where: { $0.id == sample.display })
            else { return [] }
            return Badge.plan(sample, on: screen, settings: settings, counts: counts)
        }
    }
}
