import Foundation

// Untrusted AX text and system identifiers exist only for one observation.
struct AppIdentity: Hashable {
    let bundle: String
    let name: String
}
struct Candidate {
    let pid: Int32
    let app: AppIdentity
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
    case localizedFullscreen, exactName, exactBundle, linkedWindow, fullWindowTitle, numberedGroup
    case desktop, add, split, splitPair, conflicting, ambiguous, noMatch, noFrame, noIcon, unsafeLayout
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
        guard names.count <= 1 else { return Match(.conflicting) }
        let linked = tile.related.first.flatMap { pid in apps.first { $0.pid == pid }?.app }
        if !tile.related.isEmpty && linked == nil { return Match(.conflicting) }
        let byID = apps.first { $0.app.bundle == tile.identifier }?.app
        if let text = names.first {
            let matches = Set(apps.map(\.app).filter { $0.name == text || $0.bundle == text })
            if matches.count > 1 { return Match(.ambiguous) }
            guard let app = matches.first else { return Match(.noMatch) }
            if (linked != nil && linked != app) || (byID != nil && byID != app) {
                return Match(.conflicting)
            }
            return Match(full ? .localizedFullscreen : (text == app.bundle ? .exactBundle : .exactName), app)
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
        let appSet = Set(apps.map(\.app))
        // A composite or partial split label must never match a single window title.
        guard !normalized.contains(where: { !labels.splits(of: $0).isEmpty }) else { return original }

        var winners = Set<AppIdentity>()
        var titleMatches: [String] = []
        var qualified = Set<AppIdentity>()
        for window in windows where !window.title.isEmpty && appSet.contains(window.owner) {
            let app = window.owner
            let title = window.title
            let formats = [" - ", " – ", " — ", " − ", " ・ ", " | ", "：", ": "]
            var exact = Set([title, "\(app.name) (\(title))", "\(app.name)（\(title)）"])
            for separator in formats {
                exact.insert(app.name + separator + title)
                exact.insert(title + separator + app.name)
            }
            guard !normalized.isDisjoint(with: exact),
                normalized.isSubset(of: exact.union([app.name, app.bundle]))
            else { continue }
            // If another app also has the same title or name, never prefer one by order.
            winners.insert(app)
            titleMatches.append(title)
            // A successful read from another app can still disprove a match.
            // For a partial catalog, require a whole owner + title template, a
            // separate owner field, or an independently linked full-screen window.
            if !normalized.isDisjoint(with: exact.subtracting([title]))
                || normalized.contains(app.name) || normalized.contains(app.bundle)
                || tile.identifier == app.bundle || !tile.related.isEmpty
                || formats.contains(where: { separator in
                    // Only after an exact title match to this owner's AXFullScreen window.
                    let parts = title.components(separatedBy: separator)
                    return parts.count == 2 && (parts.first == app.name || parts.last == app.name)
                })
            {
                qualified.insert(app)
            }
        }
        if winners.count > 1 { return Match(.ambiguous) }
        guard let winner = winners.first else { return original }
        if !complete {
            guard qualified.contains(winner),
                !apps.contains(where: { $0.app.name == winner.name && $0.app != winner })
            else { return original }
        }
        guard
            !apps.contains(where: {
                $0.app != winner
                    && (normalized.contains($0.app.name) || normalized.contains($0.app.bundle)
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
            guard Set(apps.filter { $0.app.name == owner.name }.map(\.app)) == [owner] else { continue }
            let indices = 1...group.count
            let templates: [(Int) -> String] = [
                { "\(owner.name) \($0)" }, { "\(owner.name) (\($0))" }, { "\(owner.name)（\($0)）" },
                { "\(owner.name) – \($0)" }, { "\(owner.name) - \($0)" }, { "\(owner.name) — \($0)" },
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
                            $0 == name || $0 == owner.name
                                || labels.capture($0, formats: labels.fullscreen) == name
                        }),
                        !apps.contains(where: {
                            $0.app.name == name || $0.app.bundle == name
                                || ($0.app != owner && $0.app.bundle == tile.identifier)
                        }),
                        tile.related.allSatisfy({ pid in apps.contains { $0.pid == pid && $0.app == owner } }),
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
        return claims.compactMapValues { $0.count == 1 ? Match(.numberedGroup, $0.first) : nil }
    }
}
