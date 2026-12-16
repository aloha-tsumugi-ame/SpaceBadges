import AppKit
import ApplicationServices

struct Screen {
    let id: UInt32
    let primary: CGRect
    let only: Bool
    var scale: CGFloat = 1
    @MainActor static func current() -> Screen? {
        guard let screen = NSScreen.screens.first,
            let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber
        else { return nil }
        return Screen(
            id: number.uint32Value, primary: screen.frame, only: NSScreen.screens.count == 1,
            scale: screen.backingScaleFactor)
    }
    // Global AX coordinates are in points relative to the primary display's top left.
    func convert(_ rect: CGRect) -> CGRect {
        CGRect(
            x: primary.minX + rect.minX, y: primary.maxY - rect.maxY,
            width: rect.width, height: rect.height)
    }
    // Round *inwards* at the backing pixel boundary. AX input and output stay in points.
    func layoutBounds(_ rect: CGRect) -> CGRect {
        let points = convert(rect)
        let x = ceil(points.minX * scale) / scale
        let y = ceil(points.minY * scale) / scale
        return CGRect(
            x: x, y: y, width: max(0, floor(points.maxX * scale) / scale - x),
            height: max(0, floor(points.maxY * scale) / scale - y))
    }
    func inStrip(_ r: CGRect) -> Bool {
        r.width > 0 && r.height > 0 && r.minY >= -2 && r.midY <= primary.height * 0.23
            && r.height < primary.height * 0.38 && r.minX >= -2 && r.maxX <= primary.width + 2
    }
}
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
    private let deadline: TimeInterval
    private let diagnostics: Bool
    private var failed = false
    private var stats: [String: Int] = [:]
    private var expired: Bool { ProcessInfo.processInfo.systemUptime >= deadline }

    init(diagnostics: Bool) {
        self.diagnostics = diagnostics
        deadline = ProcessInfo.processInfo.systemUptime + (diagnostics ? 0.32 : 0.18)
    }
    private func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        guard !expired else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.035)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key as CFString, &value)
        if error == .cannotComplete { failed = true }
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
        AXUIElementSetMessagingTimeout(element, 0.035)
        var array: CFArray?
        let status = AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString, 0, 96, &array)
        if status == .cannotComplete { failed = true }
        return array as? [AXUIElement] ?? []
    }
    private func frame(_ element: AXUIElement) -> CGRect? {
        func unpack<T>(_ key: String, type: AXValueType, into output: inout T) -> Bool {
            guard let raw = read(element, key), CFGetTypeID(raw) == AXValueGetTypeID() else { return false }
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
            note("frameFallback")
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
    private func attributes(_ element: AXUIElement, id: String) -> TileAttributes {
        var value = TileAttributes(
            title: string(element, kAXTitleAttribute),
            detail: string(element, kAXDescriptionAttribute), identifier: id,
            add: id == "mc.spaces.add")
        if !value.title.isEmpty { note("hasTitle") }
        if !value.detail.isEmpty { note("hasDescription") }
        if !id.isEmpty { note("hasIdentifier") }
        let split = string(element, kAXSubroleAttribute) == "AXSplitGroup"
        var related: [AXUIElement] = []
        for key in [kAXWindowAttribute, "AXLinkedUIElements", "AXServesAsTitleForUIElements"] {
            let raw = read(element, key)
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

    private func inspect(
        _ list: AXUIElement, root: AXUIElement, screen: Screen, display: UInt32?, resolver: Resolver
    ) -> Sample {
        var rows: [Tile] = []
        var unresolved: [Int: TileAttributes] = [:]
        var queue = children(list).map { ($0, 0) }
        var anchor: (AXUIElement, CGRect)?
        var index = 0
        while index < queue.count && index < 128 && !expired {
            let (node, depth) = queue[index]
            index += 1
            let role = string(node, kAXRoleAttribute)
            note("rowDepth\(depth)")
            if role == kAXButtonRole || role == kAXRadioButtonRole || role == "AXSplitGroup" {
                note(role)
                let id = string(node, kAXIdentifierAttribute)
                var attr = attributes(node, id: id)
                if role == "AXSplitGroup" { attr.multiple = true }
                let match = resolver.resolve(attr)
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
                let bounds = frame(node)
                if anchor == nil, let bounds, bounds.height >= 40, match.reason != .add {
                    anchor = (node, bounds)
                }
                rows.append(Tile(id: index, rect: bounds, match: match))
            } else if depth < 3 && [kAXGroupRole, kAXRowRole].contains(role) {
                note("AXGroup")
                queue += children(node).map { ($0, depth + 1) }
            } else {
                note("other")
            }
        }
        if let (node, rect) = anchor, usesCenter(node, in: root, rect: rect) {
            for index in rows.indices {
                if let r = rows[index].rect {
                    rows[index].rect = r.offsetBy(dx: -r.width / 2, dy: -r.height / 2)
                }
            }
        }
        var result = Sample.classify(rows, screen: screen, display: display, frame: frame(list))
        guard result.finding == .expanded else { return result }
        defer {
            if diagnostics {
                // Dedicated fixture IDs only. Never record a real bundle identifier.
                for tile in result.matched {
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
        guard !unresolved.isEmpty else { return result }
        let catalog = FullScreenWindows(deadline: deadline).collect(resolver.apps)
        if !catalog.complete { note("incompleteWindowLookup") }
        if diagnostics { stats["fullWindows"] = catalog.windows.count }
        for i in result.tiles.indices {
            guard let attr = unresolved[result.tiles[i].id], result.tiles[i].match.reason != .noFrame else {
                continue
            }
            result.tiles[i].match = resolver.resolveWithWindows(
                attr, windows: catalog.windows, complete: catalog.complete)
        }
        return result
    }

    // Alternative during explicit diagnosis only. The hit must lead back to a Spaces list.
    private func byPosition(_ root: AXUIElement, screen: Screen, resolver: () -> Resolver) -> Sample? {
        guard screen.only else { return nil }
        for fraction in [0.04, 0.09, 0.15] where !expired {
            var hit: AXUIElement?
            guard
                AXUIElementCopyElementAtPosition(
                    root, Float(screen.primary.width / 2),
                    Float(screen.primary.height * fraction), &hit) == .success
            else { continue }
            for _ in 0..<7 {
                guard let current = hit else { break }
                if string(current, kAXIdentifierAttribute) == "mc.spaces.list" {
                    var sample = inspect(
                        current, root: root, screen: screen, display: nil, resolver: resolver())
                    sample.viaPoint = true
                    return sample
                }
                hit = asElement(read(current, kAXParentAttribute))
            }
        }
        return nil
    }
    func sample(screen: Screen, hosts: [Int32], labels: Labels) -> Sample {
        guard AXIsProcessTrusted() else { return Sample(finding: .denied) }
        guard !hosts.isEmpty else { return Sample(finding: .noHost) }
        var best = Sample(finding: .idle)
        var catalog: Resolver?
        func resolver() -> Resolver {
            if let catalog { return catalog }
            let apps = NSWorkspace.shared.runningApplications.compactMap { app -> Candidate? in
                guard app.activationPolicy == .regular, !app.isTerminated,
                    app.processIdentifier != getpid(), !hosts.contains(app.processIdentifier),
                    let name = app.localizedName, let id = app.bundleIdentifier,
                    !name.isEmpty, !id.isEmpty, !Self.providers.contains(id)
                else { return nil }
                return Candidate(pid: app.processIdentifier, app: AppIdentity(bundle: id, name: name))
            }
            let result = Resolver(apps: apps, labels: labels)
            catalog = result
            return result
        }
        for (index, pid) in hosts.enumerated() {
            let root = AXUIElementCreateApplication(pid)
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
                    var found = inspect(
                        element, root: root, screen: screen, display: parentID, resolver: resolver())
                    found.host = index + 1
                    if found.finding != .otherDisplay {
                        best = found
                        break
                    }
                    if best.finding == .idle { best = found }
                    continue
                }
                guard depth < 7 else { continue }
                let known = ["mc", "mc.display", "mc.spaces"].contains(key)
                guard known || (depth > 0 && string(element, kAXRoleAttribute) == kAXGroupRole) else {
                    continue
                }
                if best.finding == .idle { best.finding = .noList }
                if known { note(key) }
                var display = parentID
                if key == "mc.display" {
                    display = (read(element, "AXDisplayID") as? NSNumber)?.uint32Value
                    if let display, display != screen.id { continue }
                }
                queue += children(element).map { ($0, depth + 1, display, inSpaces || key == "mc.spaces") }
            }
            if diagnostics && best.finding != .expanded,
                var hit = byPosition(root, screen: screen, resolver: resolver)
            {
                hit.host = index + 1
                best = hit
            }
            if best.finding == .expanded { break }
        }
        if expired || failed { best = Sample(finding: .timeout) }
        best.roleCounts = stats
        return best
    }
    static func hostPIDs() -> [Int32] {
        providers.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .filter { !$0.isTerminated && $0.processIdentifier != getpid() }.map(\.processIdentifier)
    }
}
