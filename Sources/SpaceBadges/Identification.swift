import Foundation

// Untrusted AX text and system identifiers exist only for one observation.
struct AppIdentity: Hashable {
    let bundle: String
    let name: String
}
struct Candidate {
    let pid: Int32
    let app: AppIdentity
    let names: Set<String>

    // Dock and NSRunningApplication can use different localized product names.
    // Keep the running identity intact for PID checks, display and icon lookup.
    init(pid: Int32, app: AppIdentity, bundleURL: URL? = nil) {
        self.pid = pid
        self.app = app
        var labels: Set<String> = [app.name]
        if let url = bundleURL, url.pathExtension == "app" {
            labels.insert(url.deletingPathExtension().lastPathComponent)
        }
        switch app.bundle {
        case "com.apple.Terminal": labels.formUnion(["Terminal", "ターミナル"])
        case "com.microsoft.teams2", "com.microsoft.teams":
            labels.formUnion(["Microsoft Teams", "Teams"])
        default: break
        }
        names = labels.subtracting([""])
    }
    func matches(_ text: String) -> Bool { app.bundle == text || names.contains(text) }
}
struct TileAttributes {
    var title = ""
    var detail = ""
    var identifier = ""
    var related: [Int32] = []
    var multiple = false
    var add = false
    var orderedWindows = false
    var tooManyWindows = false
    var linkedTitle: String?
}
enum Reason: String, Codable {
    case localizedFullscreen, exactName, exactBundle, linkedWindow, fullWindowTitle, numberedGroup,
        displayTitleGroup, windowMenuGroup
    case desktop, add, split, splitPair, conflicting, ambiguous, noMatch, unavailable, noFrame, noIcon,
        unsafeLayout
}
struct Match {
    let reason: Reason
    let apps: [AppIdentity]
    var windowTitle: String? = nil
    var app: AppIdentity? { apps.count == 1 ? apps.first : nil }
    init(_ reason: Reason, _ app: AppIdentity? = nil) {
        self.reason = reason
        self.apps = app.map { [$0] } ?? []
    }
    init(_ pair: AppPair) {
        reason = .splitPair
        apps = pair.apps
    }
}
struct Labels {
    var fullscreen: [String] = []
    var desktop: [String] = []
    var add: [String] = []
    var split: [String] = ["%@ & %@", "%@と%@"]

    // Capture the one placeholder only when both ends of the localized format match.
    func capture(_ text: String, formats: [String]) -> String? {
        for format in formats {
            let halves = format.replacingOccurrences(of: "%1$@", with: "%@").components(separatedBy: "%@")
            guard halves.count == 2, !halves.joined().isEmpty,
                text.hasPrefix(halves[0]), text.hasSuffix(halves[1]),
                text.count > halves[0].count + halves[1].count
            else { continue }
            return String(text.dropFirst(halves[0].count).dropLast(halves[1].count))
        }
        return nil
    }
}
struct Resolver {
    let apps: [Candidate]  // Filtered to regular apps, with the agent and AX hosts excluded.
    let labels: Labels

    func candidates(_ text: String) -> Set<AppIdentity> {
        Set(apps.compactMap { $0.matches(text) ? $0.app : nil })
    }

    func resolve(_ tile: TileAttributes) -> Match {
        let texts = Set([tile.title, tile.detail].filter { !$0.isEmpty })
        if tile.add || !texts.isDisjoint(with: labels.add) { return Match(.add) }
        var names = Set<String>()
        var full = false
        var ordinary = false
        for text in texts {
            if let name = labels.capture(text, formats: labels.fullscreen) {
                names.insert(name)
                full = true
            } else if labels.capture(text, formats: labels.desktop) != nil {
                ordinary = true
            } else {
                names.insert(text)
            }
        }
        if ordinary { return Match(full ? .conflicting : .desktop) }
        if let pair = splitMatch(tile, names: names) { return pair }
        let linked = tile.related.first.flatMap { pid in apps.first { $0.pid == pid }?.app }
        if !tile.related.isEmpty && linked == nil { return Match(.conflicting) }
        let byID = apps.first { $0.app.bundle == tile.identifier }?.app
        if !names.isEmpty {
            let fields = names.map(candidates)
            if fields.contains(where: { $0.count > 1 }) { return Match(.ambiguous) }
            guard let app = fields.first?.first, fields.allSatisfy({ $0 == [app] }) else {
                return Match(fields.count > 1 ? .conflicting : .noMatch)
            }
            if (linked != nil && linked != app) || (byID != nil && byID != app) {
                return Match(.conflicting)
            }
            return Match(full ? .localizedFullscreen : (names == [app.bundle] ? .exactBundle : .exactName), app)
        }
        // A PID is useful only for an actual, related AXFullScreen window.
        if let linked, byID == nil || linked == byID { return Match(.linkedWindow, linked) }
        return Match(.noMatch)
    }
}

// Evidence is kept for one pass, only while the upper Spaces row is expanded.
// Only uniquely attributed titles may be displayed on request. Never encode them.
struct FullScreenWindow: Hashable {
    let owner: AppIdentity
    let title: String
    // Present only after checking every full-screen window of this owner.
    var display: UInt32? = nil
}

extension Resolver {
    func resolveWithWindows(
        _ tile: TileAttributes, windows: [FullScreenWindow], complete: Bool = true, titles: Bool = false
    ) -> Match {
        let original = resolve(tile)
        guard [.noMatch, .conflicting].contains(original.reason), !tile.multiple,
            tile.related.count <= 1, !tile.add
        else { return original }
        let fields = Set([tile.title, tile.detail].filter { !$0.isEmpty })
        guard !fields.isEmpty else { return original }
        var normalized = Set<String>()
        for text in fields {
            if let name = labels.capture(text, formats: labels.fullscreen) {
                normalized.insert(name)
            } else if labels.capture(text, formats: labels.desktop) != nil {
                return original
            } else {
                normalized.insert(text)
            }
        }
        let owners = Dictionary(grouping: apps, by: \.app)
        // A composite or partial split label must never match a single window title.
        guard !normalized.contains(where: { !labels.splits(of: $0).isEmpty }) else { return original }

        var winners = Set<AppIdentity>()
        var titleMatches: [String] = []
        var qualified = Set<AppIdentity>()
        for window in windows where !window.title.isEmpty {
            let app = window.owner
            guard let processes = owners[app] else { continue }
            let names = Set(processes.flatMap(\.names))
            let title = window.title
            let formats = [" - ", " – ", " — ", " − ", " ・ ", " | ", "：", ": "]
            var exact: Set<String> = [title]
            for name in names where candidates(name) == [app] {
                exact.insert("\(name) (\(title))")
                exact.insert("\(name)（\(title)）")
                for separator in formats {
                    exact.insert(name + separator + title)
                    exact.insert(title + separator + name)
                }
            }
            guard !normalized.isDisjoint(with: exact),
                normalized.isSubset(of: exact.union(names).union([app.bundle]))
            else { continue }
            // If another app also has the same title or name, never prefer one by order.
            winners.insert(app)
            titleMatches.append(title)
            // A successful read from another app can still disprove a match.
            // For a partial catalog, require a whole owner + title template, a
            // separate owner field, or an independently linked full-screen window.
            if !normalized.isDisjoint(with: exact.subtracting([title]))
                || !normalized.isDisjoint(with: names) || normalized.contains(app.bundle)
                || tile.identifier == app.bundle || !tile.related.isEmpty
                || formats.contains(where: { separator in
                    // Only after an exact title match to this owner's AXFullScreen window.
                    let parts = title.components(separatedBy: separator)
                    return parts.count == 2 && parts.contains { names.contains($0) && candidates($0) == [app] }
                })
            {
                qualified.insert(app)
            }
        }
        if winners.count > 1 { return Match(.ambiguous) }
        guard let winner = winners.first else { return original }
        if !complete {
            guard qualified.contains(winner),
                candidates(winner.name) == [winner]
            else { return original }
        }
        guard
            !apps.contains(where: {
                $0.app != winner
                    && (!normalized.isDisjoint(with: $0.names) || normalized.contains($0.app.bundle)
                        || tile.identifier == $0.app.bundle)
            })
        else { return Match(.conflicting) }
        if let pid = tile.related.first, !apps.contains(where: { $0.pid == pid && $0.app == winner }) {
            return Match(.conflicting)
        }
        var match = Match(.fullWindowTitle, winner)
        if titles, titleMatches.count == 1, let exact = titleMatches.first,
            tile.linkedTitle == nil || tile.linkedTitle == exact
        {
            match.windowTitle = exact
        }
        return match
    }
}

extension Resolver {
    // Some systems disambiguate simultaneous full-screen windows by numbering
    // the application. A suffix alone is never a match. Require an entire set of
    // localized full-screen labels and the same number of actual owner windows.
    func numberedGroups(_ fields: [TileKey: TileAttributes], windows: [FullScreenWindow]) -> [TileKey: Match] {
        guard fields.count >= 2 else { return [:] }
        let groups = Dictionary(grouping: windows, by: \.owner)
        var claims = [TileKey: Set<AppIdentity>]()
        for (owner, group) in groups where (2...64).contains(group.count) {
            let names = Set(apps.filter { $0.app == owner }.flatMap(\.names))
            for alias in names where candidates(alias) == [owner] {
                let indices = 1...group.count
                let templates: [(Int) -> String] = [
                    { "\(alias) \($0)" }, { "\(alias) (\($0))" }, { "\(alias)（\($0)）" },
                    { "\(alias) – \($0)" }, { "\(alias) - \($0)" }, { "\(alias) — \($0)" },
                ]
                for render in templates {
                    let expected = Set(indices.map(render))
                    var members = [String: [TileKey]]()
                    for (key, tile) in fields
                    where !tile.add && !tile.multiple && !tile.tooManyWindows && tile.related.count <= 1 {
                        let fields = [tile.title, tile.detail].filter { !$0.isEmpty }
                        let full = fields.compactMap { labels.capture($0, formats: labels.fullscreen) }
                        guard let name = full.first, expected.contains(name),
                            fields.allSatisfy({
                                $0 == name || names.contains($0) && candidates($0) == [owner]
                                    || labels.capture($0, formats: labels.fullscreen) == name
                            }),
                            !apps.contains(where: {
                                $0.matches(name)
                                    || ($0.app != owner && $0.app.bundle == tile.identifier)
                            }),
                            tile.related.allSatisfy({ pid in apps.contains { $0.pid == pid && $0.app == owner }
                            }),
                            !windows.contains(where: { $0.owner != owner && $0.title == name })
                        else { continue }
                        members[name, default: []].append(key)
                    }
                    guard Set(members.keys) == expected, members.values.allSatisfy({ $0.count == 1 }) else {
                        continue
                    }
                    for key in members.values.joined() { claims[key, default: []].insert(owner) }
                }
            }
        }
        return claims.compactMapValues { $0.count == 1 ? Match(.numberedGroup, $0.first) : nil }
    }
}
