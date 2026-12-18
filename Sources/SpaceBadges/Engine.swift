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
    private(set) var latest: Survey?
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
        consume(Survey(result), generation: token)
    }

    @discardableResult
    mutating func consume(_ result: Survey, generation token: UInt64) -> Bool {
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

struct Placement: Equatable {
    let frame: CGRect
    let iconSide: CGFloat
    let hasText: Bool
    let hasTitle: Bool
    let lineHeight: CGFloat
    var hasIcon: Bool { iconSide > 0 }

    static func make(
        in tile: CGRect, neighbors: [CGRect], split: Bool = false,
        settings: Appearance = Appearance(), title: Bool = false
    ) -> Placement? {
        let control = CGRect(x: tile.minX, y: tile.maxY - 20, width: 20, height: 20)
        let available = floor(tile.height - 23)
        let maxWidth = min(settings.size == .large ? 190 : 168, floor(tile.width - 14))
        guard maxWidth >= 30, available >= 22 else { return nil }
        let line: CGFloat = settings.size == .large ? 17 : 15
        let minWidth: CGFloat = split ? 84 : 68
        let wantsIcon = settings.content != .name
        // Preserve both halves and the system control. Drop the optional title
        // first, then text for very small thumbnails in the combined mode.
        func fit(text: Bool, subtitle: Bool) -> Placement? {
            let extra: CGFloat = subtitle ? 13 : 0
            let padding: CGFloat = text ? line + 7 + extra : 6
            var side: CGFloat = wantsIcon ? min(settings.size.icon, available - padding) : 0
            let minimum: CGFloat = split && !text ? 20 : 24
            if wantsIcon && side < minimum { return nil }
            if side + padding > available { return nil }
            let y = tile.minY + 15 + (available - side - padding) / 2
            let clearWidth = y + side + padding > control.minY ? floor(tile.width - 40) : maxWidth
            let width: CGFloat
            if text {
                width = min(maxWidth, clearWidth)
                guard width >= minWidth else { return nil }
                if split && wantsIcon { side = min(side, floor((width - 15) / 2)) }
            } else {
                let limit = split ? floor((clearWidth - 15) / 2) : maxWidth - 6
                side = min(side, limit)
                width = split ? 2 * side + 15 : side + 6
            }
            guard !wantsIcon || side >= minimum else { return nil }
            let h = side + padding
            var frame = CGRect(
                x: tile.midX - width / 2, y: tile.minY + 15 + (available - h) / 2, width: width, height: h)
            if !text && frame.intersects(control) { frame.origin.y = tile.minY + 15 }
            guard tile.insetBy(dx: 5, dy: 5).contains(frame), !frame.intersects(control),
                !neighbors.contains(where: { $0.intersects(frame) })
            else { return nil }
            return Placement(frame: frame, iconSide: side, hasText: text, hasTitle: subtitle, lineHeight: line)
        }
        if settings.content != .icon {
            if title && settings.titles && !split, let result = fit(text: true, subtitle: true) {
                return result
            }
            if let result = fit(text: true, subtitle: false) { return result }
        }
        return wantsIcon ? fit(text: false, subtitle: false) : nil
    }
}

struct Badge: Equatable {
    let apps: [AppIdentity]
    let placement: Placement
    let tile: Int
    let display: UInt32
    let appearance: Appearance
    let title: String?
    var key: TileKey { TileKey(display: display, tile: tile) }

    static func plan(
        _ sample: Sample, on screen: Screen, settings: Appearance = Appearance(),
        counts: [String: Int]? = nil
    ) -> [Badge] {
        guard sample.finding == .expanded, sample.display == screen.id else { return [] }
        let counts =
            counts
            ?? Dictionary(grouping: sample.matched.flatMap { $0.match.apps }, by: \.bundle).mapValues(\.count)
        return sample.matched.compactMap { item in
            guard let rect = item.rect, screen.inStrip(rect) else { return nil }
            var title: String?
            if settings.titles, settings.content != .icon, let app = item.match.app,
                counts[app.bundle, default: 0] > 1, let raw = item.match.windowTitle, raw != app.name
            {
                let line = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                if !line.isEmpty { title = line.count > 36 ? String(line.prefix(35)) + "…" : line }
            }
            let others = sample.tiles.filter { $0.id != item.id }.compactMap(\.rect).map(screen.convert)
            guard
                let placement = Placement.make(
                    in: screen.layoutBounds(rect), neighbors: others,
                    split: item.match.apps.count == 2, settings: settings, title: title != nil)
            else { return nil }
            return Badge(
                apps: item.match.apps, placement: placement, tile: item.id, display: screen.id,
                appearance: settings, title: placement.hasTitle ? title : nil)
        }
    }
}
