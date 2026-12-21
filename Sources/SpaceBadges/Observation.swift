import AppKit
import ApplicationServices

struct Tile {
    var id: Int
    var rect: CGRect?
    var match: Match

}
enum Finding: String, Codable {
    case idle, collapsed, expanded, noHost, noList, noRows, otherDisplay, timeout, denied
}
struct Sample {
    var finding: Finding
    var tiles: [Tile] = []
    var display: UInt32 = 0
    var host = 0
    var viaPoint = false
    var partialRead = false
    var menuLookup: MenuLookup?
    var menuEvidence: MenuEvidence?
    var groupLookups: [WindowLookup]?
    var listFrame: CGRect?
    var roleCounts: [String: Int] = [:]
    var matched: [Tile] { tiles.filter { !$0.match.apps.isEmpty && $0.rect != nil } }
    var unknown: Int {
        tiles.filter { $0.match.apps.isEmpty && ![.desktop, .add].contains($0.match.reason) }.count
    }

    static func classify(_ rows: [Tile], screen: Screen, display: UInt32?, frame: CGRect?) -> Sample {
        guard display == screen.id || (display == nil && screen.only) else {
            return Sample(finding: .otherDisplay)
        }
        var sample = Sample(finding: .noRows, display: screen.id, listFrame: frame)
        let plausible = rows.filter { $0.match.reason != .add }.compactMap(\.rect).filter {
            screen.inStrip($0) && $0.width >= 32 && $0.height >= 40
        }
        guard let middle = plausible.map(\.midY).sorted().dropFirst(plausible.count / 2).first else {
            sample.finding = rows.isEmpty ? .noRows : .collapsed
            sample.tiles = rows.map { Tile(id: $0.id, rect: $0.rect, match: Match(.noFrame)) }
            return sample
        }
        // A collapsed text row is shallow. Only accept thumbnail-shaped siblings on one line.
        sample.tiles = rows.map { tile in
            guard tile.match.reason != .add else { return tile }
            guard let rect = tile.rect, screen.inStrip(rect), rect.height >= 40,
                rect.width >= 32, rect.width / rect.height <= 3.6,
                abs(rect.midY - middle) <= rect.height * 0.48
            else {
                return Tile(id: tile.id, rect: tile.rect, match: Match(.noFrame))
            }
            return tile
        }
        sample.finding =
            sample.tiles.contains { ![.noFrame, .add].contains($0.match.reason) } ? .expanded : .collapsed
        return sample
    }
}

func checkSession() -> Bool {
    guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return info[kCGSessionOnConsoleKey] as? Bool == true && info[kCGSessionLoginDoneKey] as? Bool == true
        && info["CGSSessionScreenIsLocked"] as? Bool != true
}

extension Labels {
    static func system() -> Labels {
        let dock = Bundle(path: "/System/Library/CoreServices/Dock.app")
        func localized(_ key: String, _ table: String = "Accessibility") -> [String] {
            guard let string = dock?.localizedString(forKey: key, value: nil, table: table),
                string != key
            else { return [] }
            return [string]
        }
        return Labels(
            fullscreen: localized("AXExitToFullscreenDesktop") + localized("AXSelectFullscreenDesktop"),
            desktop: localized("AXExitToDesktop") + localized("AXSelectDesktop")
                + localized("DesktopNum", "Localizable"),
            add: localized("AXAddDesktop"),
            split: ["%@ & %@", "%@と%@"] + localized("2_APP_TILED_SPACE", "Localizable"))
    }
}

// Each instance lives on the single AX queue for one pass. Never descend into ordinary windows.
final class AXProbe {
    static let providers = ["com.apple.dock", "com.apple.WindowManager"]
    private var deadline: TimeInterval
    private let diagnostics: Bool
    private var failed = false
    private var stats: [String: Int] = [:]
    private var expired: Bool { ProcessInfo.processInfo.systemUptime >= deadline }

    private let titles: Bool
    static func budget(diagnostics: Bool, displays: Int) -> TimeInterval {
        (diagnostics ? 0.32 : 0.18) + min(0.12, Double(max(0, displays - 1)) * 0.04)
    }
    init(diagnostics: Bool, displays: Int = 1, titles: Bool = false) {
        self.titles = titles
        self.diagnostics = diagnostics
        deadline =
            ProcessInfo.processInfo.systemUptime + Self.budget(diagnostics: diagnostics, displays: displays)
    }
    static func stripDeadline(now: TimeInterval, end: TimeInterval, remaining: Int) -> TimeInterval {
        now + max(0, end - now) / Double(max(1, remaining))
    }
    private var timeout: Float {
        Float(max(0.001, min(0.018, deadline - ProcessInfo.processInfo.systemUptime)))
    }
    private func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        guard !expired else { return nil }
        AXUIElementSetMessagingTimeout(element, timeout)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key as CFString, &value)
        if error == .cannotComplete || error == .invalidUIElement { failed = true }
        return error == .success ? value : nil
    }
    private func string(_ el: AXUIElement, _ key: String) -> String {
        read(el, key) as? String ?? ""
    }
    private func asElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func children(_ element: AXUIElement) -> [AXUIElement] {
        guard !expired else { return [] }
        for _ in 0..<2 where !expired {
            var array: CFArray?
            AXUIElementSetMessagingTimeout(element, timeout)
            let status = AXUIElementCopyAttributeValues(
                element, kAXChildrenAttribute as CFString, 0, 96, &array)
            if status != .cannotComplete { return array as? [AXUIElement] ?? [] }
            note("childrenRetry")
        }
        failed = true
        return []
    }
    private func frame(_ element: AXUIElement) -> CGRect? {
        frame { read(element, $0) }
    }
    private func frame(_ lookup: (String) -> CFTypeRef?) -> CGRect? {
        Self.geometry(lookup, fallback: { note("frameFallback") })
    }
    static func geometry(_ lookup: (String) -> CFTypeRef?, fallback: () -> Void = {}) -> CGRect? {
        func unpack<T>(_ key: String, type: AXValueType, into output: inout T) -> Bool {
            guard let raw = lookup(key), CFGetTypeID(raw) == AXValueGetTypeID() else { return false }
            let value = raw as! AXValue
            return AXValueGetType(value) == type
                && withUnsafeMutablePointer(to: &output) {
                    AXValueGetValue(value, type, $0)
                }
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        if !unpack(kAXPositionAttribute, type: .cgPoint, into: &origin)
            || !unpack(kAXSizeAttribute, type: .cgSize, into: &size)
        {
            var bounds = CGRect.zero
            guard unpack("AXFrame", type: .cgRect, into: &bounds) else { return nil }
            origin = bounds.origin
            size = bounds.size
            fallback()
        }
        guard origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
            abs(origin.x) < 1e6, abs(origin.y) < 1e6, size.width < 1e6, size.height < 1e6,
            size.width > 0, size.height > 0
        else { return nil }
        return CGRect(origin: origin, size: size)
    }
    private func note(_ role: String) {
        if diagnostics { stats[role, default: 0] += 1 }
    }
    private func attributes(_ snapshot: TileSnapshot, id: String) -> TileAttributes {
        var value = TileAttributes(
            title: snapshot.string(kAXTitleAttribute),
            detail: snapshot.string(kAXDescriptionAttribute), identifier: id,
            add: id == "mc.spaces.add")
        if !value.title.isEmpty { note("hasTitle") }
        if !value.detail.isEmpty { note("hasDescription") }
        if !id.isEmpty { note("hasIdentifier") }
        let split = snapshot.string(kAXSubroleAttribute) == "AXSplitGroup"
        var related: [AXUIElement] = []
        for key in [kAXWindowAttribute, "AXLinkedUIElements", "AXServesAsTitleForUIElements"] {
            let raw = snapshot.values[key]
            if let window = asElement(raw) { related.append(window) }
            if let elements = raw as? [AXUIElement] { related.append(contentsOf: elements) }
        }
        var windows = Set<AXUIElement>()
        var associated = Set<AXUIElement>()
        for item in related.prefix(8) where string(item, kAXRoleAttribute) == kAXWindowRole {
            associated.insert(item)
            if read(item, "AXFullScreen") as? Bool == true { windows.insert(item) }
        }
        value.multiple = split || associated.count > 1 || related.count > 8
        value.tooManyWindows = associated.count > 2 || related.count > 8
        var located: [(pid_t, CGRect)] = []
        for window in windows {
            var pid: pid_t = 0
            if AXUIElementGetPid(window, &pid) == .success {
                value.related.append(pid)
                if titles && !value.multiple && windows.count == 1 {
                    value.linkedTitle = read(window, kAXTitleAttribute) as? String
                }
                if windows.count == 2, let rect = frame(window) { located.append((pid, rect)) }
            }
        }
        // AX collection order is not evidence of left/right position.
        if located.count == 2 {
            located.sort { $0.1.minX < $1.1.minX }
            let left = located[0].1
            let right = located[1].1
            if left.maxX <= right.minX + 1, abs(left.minY - right.minY) < 4,
                abs(left.height - right.height) < 4, abs(left.maxX - right.minX) < 40
            {
                value.related = located.map { $0.0 }
                value.orderedWindows = true
            }
        }
        return value
    }

    // Two probes distinguish top-left from center reporting without moving the pointer.
    // Compare to the actual button, never use a hit on a different control as evidence.
    private func usesCenter(_ node: AXUIElement, in root: AXUIElement, rect: CGRect) -> Bool {
        func sameButton(_ fraction: CGFloat) -> Bool {
            guard !expired else { return false }
            var hit: AXUIElement?
            AXUIElementSetMessagingTimeout(root, timeout)
            let x = rect.minX + rect.width * fraction
            let y = rect.minY + rect.height * fraction
            guard AXUIElementCopyElementAtPosition(root, Float(x), Float(y), &hit) == .success else {
                return false
            }
            return hit == node
        }
        let topLeft = sameButton(0.70)
        let centered = sameButton(-0.25)
        if topLeft == centered {
            note("anchorInconclusive")
            return false
        }
        note(centered ? "anchorCenter" : "anchorTopLeft")
        return centered
    }

    struct Reading {
        var sample: Sample
        var unresolved = [Int: TileAttributes]()
    }

    private func snapshot(_ node: AXUIElement) -> TileSnapshot? {
        if let batch = TileSnapshot.capture(node, timeout: timeout) { return batch }
        guard !expired else { return nil }
        note("tileRetry")
        // Older providers may only implement single-attribute queries.
        var values: [AnyObject] = []
        for key in TileSnapshot.keys {
            guard !expired, !failed else { return nil }
            values.append(read(node, key) ?? NSNull())
        }
        return failed ? nil : TileSnapshot(batch: values)
    }

    private func inspect(
        _ list: AXUIElement, root: AXUIElement, screen: Screen, bounds: CGRect?, resolver: Resolver,
        remaining: Int = 1
    ) -> Reading {
        let end = deadline
        deadline = Self.stripDeadline(
            now: ProcessInfo.processInfo.systemUptime, end: end, remaining: remaining)
        defer { deadline = end }
        return inspectRow(
            children(list), screen: screen, bounds: bounds, resolver: resolver,
            capture: snapshot, center: { usesCenter($0, in: root, rect: $1) })
    }

    func inspectRow(
        _ nodes: [AXUIElement], screen: Screen, bounds: CGRect?, resolver: Resolver,
        capture: (AXUIElement) -> TileSnapshot?, center: (AXUIElement, CGRect) -> Bool
    ) -> Reading {
        var rows: [Tile] = []
        var unresolved: [Int: TileAttributes] = [:]
        var queue = nodes.map { ($0, 0) }
        var anchor: (AXUIElement, CGRect)?
        var index = 0
        var interrupted = failed
        while index < queue.count && index < 128 && !expired {
            let (node, depth) = queue[index]
            index += 1
            failed = false
            guard let snapshot = capture(node) else {
                note("tileUnavailable")
                interrupted = true
                rows.append(Tile(id: index, rect: nil, match: Match(.noFrame)))
                continue
            }
            let role = snapshot.string(kAXRoleAttribute)
            note("rowDepth\(depth)")
            if role == kAXButtonRole || role == kAXRadioButtonRole || role == "AXSplitGroup" {
                note(role)
                let id = snapshot.string(kAXIdentifierAttribute)
                let bounds = frame { snapshot.values[$0] }
                var attr = attributes(snapshot, id: id)
                if failed || expired {
                    note("tileUnavailable")
                    interrupted = true
                    rows.append(Tile(id: index, rect: bounds, match: Match(.unavailable)))
                    continue
                }
                if role == "AXSplitGroup" { attr.multiple = true }
                var match = resolver.resolve(attr)
                if match.app != nil, attr.related.count == 1, !attr.multiple {
                    match.windowTitle = attr.linkedTitle
                }
                if diagnostics && match.apps.isEmpty && ![.desktop, .add].contains(match.reason) {
                    let fields = [attr.title, attr.detail]
                    if fields.contains(where: { !resolver.labels.splits(of: $0).isEmpty }) {
                        note("unresolvedPairFormat")
                    }
                    if fields.contains(where: {
                        resolver.labels.capture($0, formats: resolver.labels.fullscreen) != nil
                    }) {
                        note("unresolvedFullFormat")
                    }
                }
                if [.noMatch, .conflicting].contains(match.reason), !attr.title.isEmpty || !attr.detail.isEmpty
                {
                    unresolved[index] = attr
                }
                if anchor == nil, let bounds, bounds.height >= 40, match.reason != .add {
                    anchor = (node, bounds)
                }
                rows.append(Tile(id: index, rect: bounds, match: match))
            } else if depth < 3 && [kAXGroupRole, kAXRowRole].contains(role) {
                note("AXGroup")
                queue += children(node).map { ($0, depth + 1) }
                if failed { interrupted = true }
            } else {
                note("other")
            }
        }
        if index < queue.count {
            interrupted = true
            note("stripIncomplete")
        }
        if let (node, rect) = anchor, center(node, rect) {
            for index in rows.indices {
                if let r = rows[index].rect {
                    rows[index].rect = r.offsetBy(dx: -r.width / 2, dy: -r.height / 2)
                }
            }
        }
        var row = Sample.classify(rows, screen: screen, display: screen.id, frame: bounds)
        // Keep only evidence from this pass. A timeout must not erase healthy siblings.
        failed = interrupted || failed || expired
        if failed && row.finding != .expanded {
            return Reading(sample: Sample(finding: .timeout, display: screen.id))
        }
        row.partialRead = failed
        return Reading(sample: row, unresolved: row.finding == .expanded ? unresolved : [:])
    }

    // A missing row may be reached through a hit on the same AX host. Neither
    // the hit alone nor a list belonging to another display authorizes drawing.
    private func byPosition(
        _ root: AXUIElement, screen: Screen, screens: [Screen], resolver: () -> Resolver, remaining: Int
    ) -> Reading? {
        let end = deadline
        deadline = Self.stripDeadline(now: ProcessInfo.processInfo.systemUptime, end: end, remaining: remaining)
        defer { deadline = end }
        let bounds = screen.axFrame
        for fraction in [0.04, 0.09, 0.15] where !expired {
            var hit: AXUIElement?
            AXUIElementSetMessagingTimeout(root, timeout)
            guard
                AXUIElementCopyElementAtPosition(
                    root, Float(bounds.midX),
                    Float(bounds.minY + bounds.height * fraction), &hit) == .success
            else { continue }
            for _ in 0..<7 {
                guard let current = hit else { break }
                if string(current, kAXIdentifierAttribute) == "mc.spaces.list" {
                    let list = frame(current)
                    var parent = asElement(read(current, kAXParentAttribute))
                    var display: UInt32?
                    for _ in 0..<5 {
                        guard let ancestor = parent, ancestor != root else { break }
                        if string(ancestor, kAXIdentifierAttribute) == "mc.display" {
                            display = (read(ancestor, "AXDisplayID") as? NSNumber)?.uint32Value
                            break
                        }
                        parent = asElement(read(ancestor, kAXParentAttribute))
                    }
                    guard !failed, Screen.owner(of: list, display: display, among: screens) == screen,
                        list.map(screen.inStrip) ?? true
                    else { return nil }
                    var reading = inspect(
                        current, root: root, screen: screen, bounds: list, resolver: resolver())
                    reading.sample.viaPoint = true
                    return reading
                }
                hit = asElement(read(current, kAXParentAttribute))
            }
        }
        return nil
    }
    func survey(screens: [Screen], hosts: [Int32], labels: Labels) -> Survey {
        guard AXIsProcessTrusted() else { return Survey(Sample(finding: .denied)) }
        guard !hosts.isEmpty else { return Survey(Sample(finding: .noHost)) }
        var best = [UInt32: Reading]()
        var fallback: Finding = .idle
        var catalog: Resolver?
        func resolver() -> Resolver {
            if let catalog { return catalog }
            let apps = NSWorkspace.shared.runningApplications.compactMap { app -> Candidate? in
                guard app.activationPolicy == .regular, !app.isTerminated,
                    app.processIdentifier != getpid(), !hosts.contains(app.processIdentifier),
                    let name = app.localizedName, let id = app.bundleIdentifier,
                    !name.isEmpty, !id.isEmpty, !Self.providers.contains(id)
                else { return nil }
                return Candidate(
                    pid: app.processIdentifier, app: AppIdentity(bundle: id, name: name),
                    bundleURL: app.bundleURL)
            }
            let result = Resolver(apps: apps, labels: labels)
            catalog = result
            return result
        }
        for (index, pid) in hosts.enumerated() {
            failed = false
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.035)
            note("host\(index+1)")
            var queue = children(root).map { ($0, 0, UInt32?.none, false) }
            var cursor = 0
            while cursor < queue.count && cursor < 160 && !expired {
                let (element, depth, parentID, inSpaces) = queue[cursor]
                cursor += 1
                let key = string(element, kAXIdentifierAttribute)
                if key == "mc.windows" {
                    note("centralExcluded")
                    continue
                }
                let isList =
                    key == "mc.spaces.list" || (inSpaces && string(element, kAXRoleAttribute) == kAXListRole)
                if isList {
                    note("AXList")
                    note("listDepth\(depth)")
                    let bounds = frame(element)
                    guard let screen = Screen.owner(of: bounds, display: parentID, among: screens) else {
                        note("unassignedList")
                        continue
                    }
                    guard best[screen.id]?.sample.finding != .expanded else { continue }
                    failed = false
                    var found = inspect(
                        element, root: root, screen: screen, bounds: bounds, resolver: resolver(),
                        remaining: screens.count - best.count)
                    found.sample.host = index + 1
                    best[screen.id] = found
                    if best.count == screens.count && best.values.allSatisfy({ $0.sample.finding == .expanded })
                    {
                        break
                    }
                    continue
                }
                guard depth < 7 else { continue }
                let known = ["mc", "mc.display", "mc.spaces"].contains(key)
                guard known || (depth > 0 && string(element, kAXRoleAttribute) == kAXGroupRole) else {
                    continue
                }
                if fallback == .idle { fallback = .noList }
                if known { note(key) }
                var display = parentID
                if key == "mc.display" {
                    display = (read(element, "AXDisplayID") as? NSNumber)?.uint32Value
                }
                queue += children(element).map { ($0, depth + 1, display, inSpaces || key == "mc.spaces") }
            }
            if failed { fallback = .timeout }
            // Do not poll by position on ordinary desktops. A verified expanded
            // row on this host permits a bounded retry for missing siblings.
            let activeHost = best.values.contains {
                $0.sample.host == index + 1 && $0.sample.finding == .expanded
            }
            if diagnostics || activeHost {
                let missing = screens.filter { best[$0.id] == nil || best[$0.id]?.sample.finding == .timeout }
                for (offset, screen) in missing.enumerated() where !expired {
                    failed = false
                    if var hit = byPosition(
                        root, screen: screen, screens: screens,
                        resolver: resolver, remaining: missing.count - offset)
                    {
                        hit.sample.host = index + 1
                        best[screen.id] = hit
                    }
                }
            }
            if expired
                || (best.count == screens.count && best.values.allSatisfy({ $0.sample.finding == .expanded }))
            {
                break
            }
        }

        var rows = screens.map { screen in
            best[screen.id]?.sample ?? Sample(finding: expired ? .timeout : fallback, display: screen.id)
        }
        var pending = [TileKey: TileAttributes]()
        for row in rows where row.finding == .expanded {
            for tile in row.tiles where tile.match.reason != .noFrame {
                pending[TileKey(display: row.display, tile: tile.id)] = best[row.display]?.unresolved[tile.id]
            }
        }
        // Read the catalog once, after all strips. A slow app cannot starve a second display.
        if !pending.isEmpty, let catalog {
            let repeated = catalog.repeatedLabels(pending)
            let windows = FullScreenWindows(deadline: deadline).collect(
                catalog.apps, screens: screens, repeatedLabels: repeated)
            if !windows.complete { note("incompleteWindowLookup") }
            if diagnostics {
                stats["fullWindows"] = windows.windows.count
                stats["fixtureWindows"] =
                    windows.windows.filter { $0.owner.bundle == "local.spacebadges.test.a" }.count
            }
            catalog.resolveRows(&rows, pending: pending, windows: windows, titles: titles)
            if !repeated.isEmpty && !expired {
                let menu = WindowMenu(deadline: deadline)
                catalog.resolveWindowMenus(
                    &rows, pending: pending, windows: windows,
                    counts: {
                        guard let records = CGWindowListCopyWindowInfo(
                            [.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
                        else { return nil }
                        return WindowMenu.counts(
                            records, screens: screens, pids: Set(catalog.apps.map(\.pid)))
                    },
                    titles: { menu.titles(pid: $0, sought: $1) })
            }
        }
        if diagnostics {
            for row in rows where row.finding == .expanded {
                for tile in row.matched {
                    if tile.match.apps.count == 2 { note("splitPair") }
                    for app in tile.match.apps {
                        switch app.bundle {
                        case "local.spacebadges.test.a": note("fixture1")
                        case "local.spacebadges.test.b": note("fixture2")
                        default: break
                        }
                    }
                }
            }
        }
        return Survey(rows, roles: stats)
    }
    static func hostPIDs() -> [Int32] {
        providers.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .filter { !$0.isTerminated && $0.processIdentifier != getpid() }.map(\.processIdentifier)
    }
}
