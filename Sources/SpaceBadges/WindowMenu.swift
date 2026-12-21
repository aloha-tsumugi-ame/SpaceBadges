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
                && (target[row.display]?.values.reduce(0) { $0 + $1.count } ?? 0) >= 2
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
            if eligible.count == 1, let count = eligible.values.first {
                rows[i].menuEvidence = MenuEvidence(
                    windows: count, tiles: labels.values.reduce(0) { $0 + $1.count },
                    matches: labels.reduce(0) { total, pair in
                        total + min(pair.value.count, claims[pair.key]?.count ?? 0)
                    })
            }
            rows[i].menuLookup = .mismatch
            for (owner, count) in eligible {
                let pid = owner.pid
                let hits = claims.filter { $0.value.contains(pid) }
                guard let app = apps.first(where: { $0.pid == pid })?.app,
                    apps.filter({ $0.app == app }).count == 1, candidates(app.name) == [app]
                else { continue }
                // Compare occurrences, not just distinct strings. Two equal
                // titles can establish an app but never a particular window.
                var verified = [Int]()
                for (title, owners) in hits {
                    guard let indices = labels[title], indices.count == owners.count,
                        owners.allSatisfy({ $0 == pid }),
                        !windows.windows.contains(where: { $0.title == title && $0.owner != app }),
                        !target.contains(where: { $0.key != display && $0.value[title] != nil }),
                        indices.allSatisfy({ j in
                            let item = rows[i].tiles[j]
                            guard let tile = pending[TileKey(display: display, tile: item.id)],
                                tile.related.allSatisfy({ $0 == pid }),
                                !apps.contains(where: { $0.app != app && $0.app.bundle == tile.identifier })
                            else { return false }
                            return item.match.reason == .noMatch
                                || (item.match.reason == .fullWindowTitle && item.match.app == app)
                        })
                    else {
                        verified.removeAll()
                        break
                    }
                    verified.append(contentsOf: indices)
                }
                // Terminal can expose more large WindowServer records than
                // Spaces (observed 7 for 2). Accept a surplus only if the
                // entire unresolved row is accounted for by one Terminal menu.
                let coveredByTerminal = app.bundle == "com.apple.Terminal"
                    && eligible.count == 1 && verified.count >= 2 && verified.count < count
                    && verified.filter { rows[i].tiles[$0].match.reason == .noMatch }.count == rows[i].unknown
                guard verified.count == count || coveredByTerminal else { continue }
                for j in verified where rows[i].tiles[j].match.reason == .noMatch {
                    rows[i].tiles[j].match = Match(.windowMenuGroup, app)
                    rows[i].menuLookup = .matched
                }
            }
        }
    }
}

// Counts from the same pass. No window names, process or display IDs.
struct MenuEvidence: Codable {
    let windows, tiles, matches: Int
}

enum MenuLookup: String, Codable {
    case geometryUnavailable, noGroup, unavailable, mismatch, matched
}
