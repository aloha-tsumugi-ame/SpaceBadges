import Foundation

// The two participants form ONE Space. Never flatten a pair into two tiles.
struct AppPair: Hashable {
    let left: AppIdentity
    let right: AppIdentity
    var apps: [AppIdentity] { [left, right] }
}

extension Labels {
    // Parse complete localized Dock formats. Try every separator boundary because
    // names such as "Research & Design" can themselves contain the separator.
    func splits(of text: String) -> [(String, String)] {
        var result: [(String, String)] = []
        for format in Set(split) {
            let reversed =
                format.range(of: "%2$@").map {
                    $0.lowerBound < (format.range(of: "%1$@")?.lowerBound ?? format.startIndex)
                } ?? false
            let parts = format.replacingOccurrences(of: "%1$@", with: "%@")
                .replacingOccurrences(of: "%2$@", with: "%@").components(separatedBy: "%@")
            guard parts.count == 3, !parts[1].isEmpty, text.hasPrefix(parts[0]), text.hasSuffix(parts[2]),
                text.count > parts[0].count + parts[2].count
            else { continue }
            let body = text.dropFirst(parts[0].count).dropLast(parts[2].count)
            var rest = body
            while let separator = rest.range(of: parts[1]) {
                let a = String(body[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
                let b = String(body[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !a.isEmpty && !b.isEmpty { result.append(reversed ? (b, a) : (a, b)) }
                rest = body[separator.upperBound...]
            }
        }
        return result
    }
}

extension Resolver {
    // Titles/descriptions have already been stripped of *whole* localized AX templates.
    // Only two unambiguous application identities may produce a split badge.
    func splitMatch(_ tile: TileAttributes, names: Set<String>) -> Match? {
        guard tile.related.count <= 2, !tile.tooManyWindows else { return Match(.split) }
        let linked = tile.related.compactMap { id in apps.first(where: { $0.pid == id })?.app }
        var ordered: AppPair?
        if tile.orderedWindows, linked.count == 2 {
            ordered = AppPair(left: linked[0], right: linked[1])
        }
        if names.isEmpty {
            if let ordered {
                if apps.contains(where: { $0.app.bundle == tile.identifier && !ordered.apps.contains($0.app) })
                {
                    return Match(.conflicting)
                }
                return Match(ordered)
            }
            return tile.multiple || tile.related.count > 1 ? Match(.split) : nil
        }

        var pairs = Set<AppPair>()
        var pairedFields = 0
        for field in names {
            let alternatives = labels.splits(of: field)
            if alternatives.isEmpty { continue }
            func candidates(_ label: String) -> Set<AppIdentity> {
                Set(apps.compactMap { $0.app.name == label || $0.app.bundle == label ? $0.app : nil })
            }
            var options = Set<AppPair>()
            for (left, right) in alternatives {
                let lhs = candidates(left)
                let rhs = candidates(right)
                guard !lhs.isEmpty, !rhs.isEmpty else { continue }
                guard lhs.count == 1, rhs.count == 1, let a = lhs.first, let b = rhs.first else {
                    return Match(.ambiguous)
                }
                options.insert(AppPair(left: a, right: b))
            }
            if !options.isEmpty {
                guard candidates(field).isEmpty, options.count == 1 else { return Match(.ambiguous) }
                pairs.formUnion(options)
                pairedFields += 1
            }
        }
        if !pairs.isEmpty {
            guard pairs.count == 1, let pair = pairs.first, pairedFields == names.count,
                linked.count == tile.related.count,
                ordered == nil || pair == ordered,
                linked.allSatisfy({ pair.apps.contains($0) }),
                linked.count < 2 || Set(linked) == Set(pair.apps),
                !apps.contains(where: { $0.app.bundle == tile.identifier && !pair.apps.contains($0.app) })
            else { return Match(.conflicting) }
            return Match(pair)
        }
        return tile.multiple || tile.related.count > 1 ? Match(.split) : nil
    }
}
