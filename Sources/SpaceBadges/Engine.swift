import Foundation

enum Phase: String {
    case disabled = "一時停止"
    case denied = "許可待ち"
    case idle = "待機"
    case expanded = "展開中"
    case uncertain = "判定不能"
}

struct Engine {
    private(set) var phase: Phase = .idle
    private(set) var generation: UInt64 = 0
    private(set) var latest: Sample?
    private(set) var enabled = true
    private(set) var trusted = false
    private(set) var awake = true
    var ready: Bool { enabled && trusted && awake }
    var visible: [Tile] { phase == .expanded && ready ? (latest?.matched ?? []) : [] }

    mutating func configure(enabled: Bool, trusted: Bool, awake: Bool, reset: Bool = false) {
        guard reset || self.enabled != enabled || self.trusted != trusted || self.awake != awake else { return }
        self.enabled = enabled
        self.trusted = trusted
        self.awake = awake
        clear()
    }

    mutating func clear() {
        generation &+= 1
        latest = nil
        phase = !enabled ? .disabled : (!trusted ? .denied : .idle)
    }

    @discardableResult
    mutating func consume(_ result: Sample, generation token: UInt64) -> Bool {
        guard token == generation, ready else { return false }
        let previous = phase
        switch result.finding {
        case .expanded: phase = .expanded
        case .idle, .collapsed: phase = .idle
        case .denied:
            trusted = false
            phase = .denied
        default: phase = .uncertain
        }
        if previous != phase || phase != .expanded { generation &+= 1 }
        latest = result
        return true
    }
}

struct Placement {
    let frame: CGRect
    let iconSide: CGFloat
    let hasText: Bool
    static func make(in tile: CGRect, neighbors: [CGRect], split: Bool = false) -> Placement? {
        // All coordinates here have a lower-left origin, including the preview.
        // Keep the bottom label, outer focus ring and top-left system control clear.
        let control = CGRect(x: tile.minX, y: tile.maxY - 20, width: 20, height: 20)
        let width = min(168, floor(tile.width - 14))
        let height = floor(tile.height - 23)
        guard width >= 30, height >= 30 else { return nil }
        if split {
            // Use a single panel and a divider. Fit both halves or omit the whole badge.
            let available = min(168, floor(tile.width - (height >= 79 ? 14 : 40)))
            let text = available >= 84 && height >= 46
            let side = min(32, height - (text ? 22 : 6), floor((available - 15) / 2))
            guard side >= 20 else { return nil }
            let w = text ? available : side * 2 + 15
            let h = side + (text ? 22 : 6)
            let frame = CGRect(x: tile.midX - w / 2, y: tile.minY + 15 + (height - h) / 2, width: w, height: h)
            guard tile.insetBy(dx: 5, dy: 5).contains(frame), !frame.intersects(control),
                !neighbors.contains(where: { $0.intersects(frame) })
            else { return nil }
            return Placement(frame: frame, iconSide: side, hasText: text)
        }
        let text = width >= 68 && height >= 46
        let side = min(32, height - (text ? 22 : 6), width - 6)
        let size = CGSize(width: text ? width : side + 6, height: side + (text ? 22 : 6))
        let y = tile.minY + 15 + (height - size.height) / 2
        var frame = CGRect(x: tile.midX - size.width / 2, y: y, width: size.width, height: size.height)
        if frame.intersects(control) {
            let safeWidth = tile.width - 40
            if text && safeWidth >= 68 {
                frame.origin.x = tile.midX - safeWidth / 2
                frame.size.width = safeWidth
            } else {
                let icon = min(32, height - 6, tile.width - 16)
                guard icon >= 24 else { return nil }
                frame = CGRect(
                    x: tile.midX - (icon + 6) / 2, y: tile.minY + 15,
                    width: icon + 6, height: icon + 6)
                guard !frame.intersects(control), !neighbors.contains(where: { $0.intersects(frame) }) else {
                    return nil
                }
                return Placement(frame: frame, iconSide: icon, hasText: false)
            }
        }
        guard tile.insetBy(dx: 5, dy: 5).contains(frame), !frame.intersects(control),
            !neighbors.contains(where: { $0.intersects(frame) })
        else { return nil }
        return Placement(frame: frame, iconSide: side, hasText: text)
    }
}

struct Badge {
    let apps: [AppIdentity]
    let placement: Placement
    let tile: Int

    static func plan(_ sample: Sample, on screen: Screen) -> [Badge] {
        guard sample.finding == .expanded, sample.display == screen.id else { return [] }
        return sample.matched.compactMap { item in
            guard let rect = item.rect, screen.inStrip(rect) else { return nil }
            let others = sample.tiles.filter { $0.id != item.id }.compactMap(\.rect).map(screen.convert)
            guard
                let placement = Placement.make(
                    in: screen.layoutBounds(rect), neighbors: others, split: item.match.apps.count == 2)
            else {
                return nil
            }
            return Badge(apps: item.match.apps, placement: placement, tile: item.id)
        }
    }
}
