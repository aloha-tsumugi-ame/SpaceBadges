import ApplicationServices
import Foundation

// AXWindows can succeed with an empty list for an app on inactive Spaces.
// WindowServer rectangles narrow the search. They never identify a tile by themselves.
final class WindowMenu {
    struct Owner: Hashable {
        let display: UInt32
        let pid: pid_t
    }
    private let deadline: TimeInterval
    private let now: () -> TimeInterval
    // One reader per pass. WindowServer enumeration precedes the first AX read
    // and must not consume the 35 ms shared by all menus.
    private lazy var stop = min(deadline, now() + 0.035)

    init(deadline: TimeInterval, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.deadline = deadline
        self.now = now
    }

    static func counts(
        _ records: [[String: Any]], screens: [Screen], pids: Set<pid_t>
    ) -> [Owner: Int] {
        var result = [Owner: Int]()
        var seen = Set<UInt32>()
        for record in records {
            guard let pid = record[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                record[kCGWindowLayer as String] as? Int == 0,
                let alpha = record[kCGWindowAlpha as String] as? Double, alpha > 0,
                let number = record[kCGWindowNumber as String] as? UInt32, number != 0,
                let bounds = record[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                let screen = Screen.fullScreenOwner(of: rect, among: screens),
                seen.insert(number).inserted
            else { continue }
            result[Owner(display: screen, pid: pid), default: 0] += 1
        }
        return result
    }

    // Only the direct items of the Window menu, never keyboard actions, submenus
    // or window contents. Keep only exact matches to the current full-screen labels.
    func titles(
        pid: pid_t, sought: Set<String>, query: FullScreenWindows.ReadAttribute = FullScreenWindows.query
    ) -> [String]? {
        func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            let left = stop - now()
            var owner: pid_t = 0
            guard left > 0.001, AXUIElementGetPid(element, &owner) == .success, owner == pid else {
                return nil
            }
            let (code, value) = query(element, key, Float(min(0.008, left)))
            if code == .noValue && key == kAXTitleAttribute { return "" as NSString }
            if (code == .noValue || code == .attributeUnsupported) && key == kAXMenuItemCmdCharAttribute {
                return "" as NSString
            }
            return code == .success ? value : nil
        }
        guard let bar = read(AXUIElementCreateApplication(pid), kAXMenuBarAttribute),
            CFGetTypeID(bar) == AXUIElementGetTypeID(),
            let headers = read(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
            headers.count <= 32
        else { return nil }
        var windowMenu: AXUIElement?
        for header in headers {
            guard let name = read(header, kAXTitleAttribute) as? String else { return nil }
            if ["Window", "ウインドウ", "ウィンドウ"].contains(name) {
                guard windowMenu == nil,
                    let list = read(header, kAXChildrenAttribute) as? [AXUIElement], list.count == 1
                else { return nil }
                windowMenu = list.first
            }
        }
        guard let windowMenu,
            let items = read(windowMenu, kAXChildrenAttribute) as? [AXUIElement], items.count <= 128
        else { return nil }
        var matches = [String]()
        // AppKit places its window list below the last separator. Commands
        // elsewhere in the menu must not act as evidence for a window.
        for item in items.reversed() {
            guard let title = read(item, kAXTitleAttribute) as? String else { return nil }
            if title.isEmpty { break }
            if sought.contains(title) {
                guard read(item, kAXRoleAttribute) as? String == kAXMenuItemRole,
                    let shortcut = read(item, kAXMenuItemCmdCharAttribute) as? String,
                    shortcut.isEmpty || (shortcut.count == 1 && "0123456789".contains(shortcut))
                else { return nil }
                matches.append(title)
            }
        }
        return matches
    }
}

extension Resolver {
    // The one-to-one test is scoped to a display. A partial lookup from any
    // competing owner on that display invalidates the extra evidence.
    func resolveWindowMenus(
        _ rows: inout [Sample], pending: [TileKey: TileAttributes], windows: WindowCatalog,
        counts: () -> [WindowMenu.Owner: Int]?, titles: (pid_t, Set<String>) -> [String]?
    ) {
        var target = [UInt32: [String: [Int]]]()
        for row in rows where row.finding == .expanded {
            for (i, tile) in row.tiles.enumerated() {
                guard let field = pending[TileKey(display: row.display, tile: tile.id)],
                    let title = fullTitle(field)
                else { continue }
                target[row.display, default: [:]][title, default: []].append(i)
            }
        }
        let displays = rows.indices.filter { i in
            let row = rows[i]
            return row.finding == .expanded && !row.partialRead
                && (target[row.display]?.count ?? 0) >= 2
                && row.tiles.contains { $0.match.reason == .noMatch }
        }
        guard !displays.isEmpty else { return }
        guard let sizes = counts() else {
            for i in displays { rows[i].menuLookup = .geometryUnavailable }
            return
        }
        var cache = [pid_t: [String]]()
        var failed = Set<pid_t>()
        let sought = Set(target.values.flatMap { $0.keys })
        for i in displays {
            let display = rows[i].display
            guard let labels = target[display] else { continue }
            let eligible = sizes.filter { $0.key.display == display && $0.value >= 2 }
            guard !eligible.isEmpty else {
                rows[i].menuLookup = .noGroup
                continue
            }
            rows[i].groupLookups = eligible.keys.map { windows.lookup[$0.pid] ?? .incomplete }
            var claims = [String: [pid_t]]()
            for owner in eligible.keys {
                let pid = owner.pid
                if cache[pid] == nil && !failed.contains(pid) {
                    if let matches = titles(pid, sought) { cache[pid] = matches } else { failed.insert(pid) }
                }
                for title in cache[pid] ?? [] where labels[title] != nil {
                    claims[title, default: []].append(pid)
                }
            }
            guard !eligible.keys.contains(where: { failed.contains($0.pid) }) else {
                rows[i].menuLookup = .unavailable
                continue
            }
            rows[i].menuLookup = .mismatch
            for (owner, count) in eligible {
                let pid = owner.pid
                let hits = claims.filter { $0.value.contains(pid) }
                guard hits.count == count, hits.values.allSatisfy({ $0 == [pid] }),
                    let app = apps.first(where: { $0.pid == pid })?.app,
                    apps.filter({ $0.app == app }).count == 1, candidates(app.name) == [app]
                else { continue }
                var verified = [Int]()
                for title in hits.keys {
                    guard let indices = labels[title], indices.count == 1, let j = indices.first,
                        let tile = pending[TileKey(display: display, tile: rows[i].tiles[j].id)],
                        tile.related.allSatisfy({ $0 == pid }),
                        !apps.contains(where: { $0.app != app && $0.app.bundle == tile.identifier }),
                        !windows.windows.contains(where: { $0.title == title && $0.owner != app }),
                        !target.contains(where: { $0.key != display && $0.value[title] != nil })
                    else { break }
                    let previous = rows[i].tiles[j].match
                    guard
                        previous.reason == .noMatch
                            || (previous.reason == .fullWindowTitle && previous.app == app)
                    else { break }
                    verified.append(j)
                }
                guard verified.count == count else { continue }
                for j in verified where rows[i].tiles[j].match.reason == .noMatch {
                    rows[i].tiles[j].match = Match(.windowMenuGroup, app)
                    rows[i].menuLookup = .matched
                }
            }
        }
    }
}

enum MenuLookup: String, Codable {
    case geometryUnavailable, noGroup, unavailable, mismatch, matched
}
