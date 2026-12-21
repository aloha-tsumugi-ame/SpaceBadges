import AppKit

@MainActor
final class BadgeView: NSView {
    var model: Badge?
    var icons: [NSImage] = []
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let model else { return }
        Self.paint(model, icons: icons, in: bounds)
    }
    static func paint(_ badge: Badge, icons: [NSImage], in rect: CGRect) {
        let layout = badge.placement
        let count = badge.apps.count
        guard count > 0, !layout.hasIcon || icons.count == count else { return }
        NSColor(calibratedWhite: 0.062, alpha: badge.appearance.background.alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        let width = rect.width / CGFloat(count)
        if count == 2 {
            NSColor.white.withAlphaComponent(0.25).setFill()
            NSRect(x: rect.midX - 0.5, y: rect.minY + 6, width: 1, height: rect.height - 12).fill()
        }
        for (index, app) in badge.apps.enumerated() {
            let x = rect.minX + CGFloat(index) * width
            if layout.hasIcon {
                let side = layout.iconSide
                let target = CGRect(
                    x: x + (width - side) / 2, y: rect.maxY - side - 3, width: side, height: side)
                icons[index].draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
            }
            if layout.hasText {
                let label = CGRect(
                    x: x + 4, y: rect.minY + 3 + (layout.hasTitle ? 13 : 0),
                    width: width - 8, height: layout.lineHeight)
                drawLabel(app.name, in: label, size: badge.appearance.size.font - (count == 2 ? 0.5 : 0))
                if let title = badge.title {
                    drawLabel(
                        title, in: CGRect(x: x + 4, y: rect.minY + 3, width: width - 8, height: 13),
                        size: 10, color: NSColor.white.withAlphaComponent(0.86))
                }
            }
        }
    }
    static func drawLabel(_ value: String, in rect: CGRect, size: CGFloat, color: NSColor = .white) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(
            in: rect,
            withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: color, .paragraphStyle: style,
            ])
    }
}

@MainActor
final class Overlay: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let badgeView = BadgeView()
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        level = .statusBar
        contentView = badgeView
        setAccessibilityElement(false)
    }
    func dismiss() {
        if isVisible { orderOut(nil) }
        badgeView.model = nil
        badgeView.icons = []
    }
    func present(_ badge: Badge, icons: [NSImage]) {
        let old = badgeView.model
        badgeView.model = badge
        badgeView.icons = icons
        if frame != badge.placement.frame { setFrame(badge.placement.frame, display: false) }
        if old != badge || !isVisible {
            badgeView.needsDisplay = true
        }
        if !isVisible { orderFrontRegardless() }
    }
}
// A panel that is already visible in one Space must not be moved to a
// different display when another row folds, times out or changes order.
struct PanelSlots {
    private(set) var active: [TileKey: Int] = [:]
    private var free: [UInt32: [Int]] = [:]
    private(set) var count = 0

    mutating func assign(_ keys: Set<TileKey>) {
        for (key, slot) in active where !keys.contains(key) {
            active.removeValue(forKey: key)
            free[key.display, default: []].append(slot)
        }
        for key in keys where active[key] == nil {
            if let slot = free[key.display]?.popLast() {
                active[key] = slot
            } else {
                active[key] = count
                count += 1
            }
        }
    }
}

// AppKit visibility can outlive the panel's membership in the on-screen list.
// Only retry a continuously requested tile, once per appearance.
struct PanelCheck {
    let checked: Set<TileKey>
    let missing: Set<TileKey>
    let retry: Set<TileKey>
}

struct PanelRecovery {
    private var previous = Set<TileKey>()
    private var missed = Set<TileKey>()
    private var retried = Set<TileKey>()
    private var next: TimeInterval = 0

    mutating func check(
        _ requested: Set<TileKey>, now: TimeInterval, onScreen: () -> Set<TileKey>?
    ) -> PanelCheck? {
        missed.formIntersection(requested)
        retried.formIntersection(requested)
        if previous.isEmpty { next = now + 0.35 }
        let stable = previous.intersection(requested)
        previous = requested
        guard !stable.isEmpty, now >= next else { return nil }
        next = now + 0.30
        guard let visible = onScreen() else {
            missed.removeAll()
            return nil
        }
        let missing = stable.subtracting(visible)
        let retry = missing.intersection(missed).subtracting(retried)
        retried.formUnion(retry)
        missed = missing
        return PanelCheck(checked: stable, missing: missing, retry: retry)
    }
}

@MainActor
final class Renderer {
    private var recovery = PanelRecovery()
    private(set) var panelCheck: PanelCheck?
    private var pool: [Overlay] = []
    private var slots = PanelSlots()
    private var icons: [AppIdentity: NSImage] = [:]
    var allocated: Int { pool.count }
    var visible: Int { pool.filter(\.isVisible).count }
    func hide() {
        recovery = PanelRecovery()
        panelCheck = nil
        for panel in pool { panel.dismiss() }
    }
    func reset() {
        hide()
        pool.removeAll()
        slots = PanelSlots()
        icons.removeAll()
    }
    private func icon(for app: AppIdentity) -> NSImage? {
        if let cached = icons[app] { return cached }
        for process in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle)
        where !process.isTerminated && process.localizedName == app.name {
            if let image = process.icon ?? process.bundleURL.map({ NSWorkspace.shared.icon(forFile: $0.path) })
            {
                icons[app] = image
                return image
            }
        }
        return nil
    }
    func draw(_ badges: [Badge]) -> Set<TileKey> {
        var ready: [TileKey: (Badge, [NSImage])] = [:]
        for badge in badges where ready[badge.key] == nil {
            let resolved = badge.placement.hasIcon ? badge.apps.compactMap(icon) : []
            guard !badge.placement.hasIcon || resolved.count == badge.apps.count else { continue }
            ready[badge.key] = (badge, resolved)
        }
        let displayed = Set(ready.keys)
        panelCheck = recovery.check(displayed, now: ProcessInfo.processInfo.systemUptime) {
            guard let numbers = NSWindow.windowNumbers(options: []) else { return nil }
            let ids = Set(numbers.map(\.intValue))
            return Set(slots.active.compactMap { key, index in
                ids.contains(pool[index].windowNumber) ? key : nil
            })
        }
        if let panelCheck {
            for key in panelCheck.retry {
                guard let index = slots.active[key] else { continue }
                pool[index].dismiss()
                pool[index].close()
                pool[index] = Overlay()
            }
        }
        slots.assign(displayed)
        while pool.count < slots.count { pool.append(Overlay()) }
        let occupied = Set(slots.active.values)
        for index in pool.indices where !occupied.contains(index) { pool[index].dismiss() }
        for (key, index) in slots.active {
            if let (badge, images) = ready[key] { pool[index].present(badge, icons: images) }
        }
        return displayed
    }
}

// A vector illustration, drawn offscreen from Fixture only. Never reads the display.
@MainActor
enum Preview {
    static func image() -> NSImage {
        let f = Fixture()
        let sample = f.row()
        let size = CGSize(width: f.screen.primary.width, height: 204)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }
        let background = CGRect(origin: .zero, size: size)
        NSGradient(
            starting: NSColor(srgbRed: 0.08, green: 0.15, blue: 0.24, alpha: 1),
            ending: NSColor(srgbRed: 0.14, green: 0.28, blue: 0.36, alpha: 1))?.draw(in: background, angle: 0)
        BadgeView.drawLabel(
            "SpaceBadges　│　合成プレビュー　　通常 1 枚 ・ フルスクリーン 11 枚 ・ 追加ボタン",
            in: CGRect(x: 0, y: 167, width: size.width, height: 22), size: 15)
        let offset = size.height - f.screen.primary.height - 39
        for tile in sample.tiles {
            guard let ax = tile.rect else { continue }
            let rect = f.screen.convert(ax).offsetBy(dx: 0, dy: offset)
            if tile.match.reason == .add {
                BadgeView.drawLabel("＋", in: rect, size: 28)
                continue
            }
            let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
            if tile.id == 6 {
                NSColor.systemBlue.setStroke()
                path.lineWidth = 7
                path.stroke()
            }
            (tile.id == 0 ? NSColor.systemTeal : NSColor(white: 0.95, alpha: 1)).setFill()
            path.fill()
            if tile.id == 0 || tile.id == 1 {
                BadgeView.drawLabel(
                    tile.id == 0 ? "デスクトップ" : "Sora",
                    in: CGRect(x: rect.minX, y: rect.minY - 21, width: rect.width, height: 16), size: 12)
            }
        }
        let symbols = [
            "cloud.fill", "tree.fill", "drop.fill", "sun.max.fill", "water.waves", "lamp.desk.fill",
            "moon.fill", "wind", "snowflake", "star.fill", "leaf.fill",
        ]
        for badge in Badge.plan(sample, on: f.screen) {
            let config = NSImage.SymbolConfiguration(paletteColors: [
                NSColor(
                    calibratedHue: CGFloat(badge.tile) / 12,
                    saturation: 0.52, brightness: 1, alpha: 1)
            ])
            let symbol =
                NSImage(systemSymbolName: symbols[badge.tile - 1], accessibilityDescription: nil)?
                .withSymbolConfiguration(config) ?? NSImage(size: .zero)
            BadgeView.paint(badge, icons: [symbol], in: badge.placement.frame.offsetBy(dx: 0, dy: offset))
        }
        return image
    }
    static func save(to url: URL) throws {
        guard let tiff = image().tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url, options: .atomic)
    }
}
