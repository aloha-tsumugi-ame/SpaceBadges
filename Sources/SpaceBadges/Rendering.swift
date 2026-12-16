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
        guard !icons.isEmpty, icons.count == badge.apps.count else { return }
        NSColor(calibratedWhite: 0.062, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        let side = badge.placement.iconSide
        let width = rect.width / CGFloat(icons.count)
        if icons.count == 2 {
            NSColor.white.withAlphaComponent(0.25).setFill()
            NSRect(x: rect.midX - 0.5, y: rect.minY + 6, width: 1, height: rect.height - 12).fill()
        }
        for (index, icon) in icons.enumerated() {
            let x = rect.minX + CGFloat(index) * width
            let target = CGRect(x: x + (width - side) / 2, y: rect.maxY - side - 3, width: side, height: side)
            icon.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
            if badge.placement.hasText {
                drawLabel(
                    badge.apps[index].name,
                    in: CGRect(x: x + 4, y: rect.minY + 3, width: width - 8, height: 15),
                    size: icons.count == 2 ? 11 : 11.5)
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
    func present(_ badge: Badge, icons: [NSImage]) {
        let old = badgeView.model
        badgeView.model = badge
        badgeView.icons = icons
        if frame != badge.placement.frame { setFrame(badge.placement.frame, display: false) }
        if old?.apps != badge.apps || old?.placement.frame.size != badge.placement.frame.size || !isVisible {
            badgeView.needsDisplay = true
        }
        if !isVisible { orderFrontRegardless() }
    }
}
@MainActor
final class Renderer {
    private var pool: [Overlay] = []
    private var icons: [AppIdentity: NSImage] = [:]
    var allocated: Int { pool.count }
    var visible: Int { pool.filter(\.isVisible).count }
    func hide() {
        for panel in pool where panel.isVisible { panel.orderOut(nil) }
    }
    func reset() {
        hide()
        pool.removeAll()
        icons.removeAll()
    }
    func draw(_ badges: [Badge]) -> Set<Int> {
        var displayed = Set<Int>()
        for badge in badges {
            let resolved = badge.apps.compactMap { app -> NSImage? in
                if icons[app] == nil {
                    icons[app] =
                        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundle)
                        .first(where: { !$0.isTerminated && $0.localizedName == app.name })?.icon
                }
                return icons[app]
            }
            guard resolved.count == badge.apps.count else { continue }
            let index = displayed.count
            if pool.count <= index { pool.append(Overlay()) }
            pool[index].present(badge, icons: resolved)
            displayed.insert(badge.tile)
        }
        for panel in pool.dropFirst(displayed.count) where panel.isVisible { panel.orderOut(nil) }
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
