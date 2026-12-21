import Foundation

extension Screen {
    // Both AX windows and AX strips are expressed in global points. Exclude
    // mirrored destinations, offscreen windows and Split View-sized halves.
    static func fullScreenOwner(of rect: CGRect, among screens: [Screen]) -> UInt32? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let matches = screens.filter { screen in
            let bounds = screen.axFrame
            return bounds.insetBy(dx: -3, dy: -3).contains(rect)
                && rect.width >= bounds.width * 0.90 && rect.height >= bounds.height * 0.80
        }
        return matches.count == 1 ? matches[0].id : nil
    }
}

extension Resolver {
    // Dock can label two full-screen Spaces of the same app on a single
    // display with window titles, but use app names on different displays.
    // Require agreement of every field and a localized full-screen description.
    func fullTitle(_ tile: TileAttributes) -> String? {
        guard !tile.add, !tile.multiple, !tile.tooManyWindows, tile.related.count <= 1 else { return nil }
        let fields = [tile.title, tile.detail].filter { !$0.isEmpty }
        guard let title = fields.compactMap({ labels.capture($0, formats: labels.fullscreen) }).first,
            !title.isEmpty, labels.splits(of: title).isEmpty,
            candidates(title).isEmpty, !labels.add.contains(title),
            labels.capture(title, formats: labels.desktop) == nil,
            tile.linkedTitle == nil || tile.linkedTitle == title,
            fields.allSatisfy({ $0 == title || labels.capture($0, formats: labels.fullscreen) == title })
        else { return nil }
        return title
    }

    func repeatedLabels(_ fields: [TileKey: TileAttributes]) -> [UInt32: Set<String>] {
        var titles = [UInt32: Set<String>]()
        var counts = [UInt32: Int]()
        for (key, tile) in fields {
            guard let name = fullTitle(tile) else { continue }
            titles[key.display, default: []].insert(name)
            counts[key.display, default: 0] += 1
        }
        // The menu can establish a common app even for identical window titles.
        return titles.filter { counts[$0.key, default: 0] >= 2 }
    }

    // This path never uses a lone title from an incomplete catalog. On the
    // same display at least two distinct exact titles must map one-to-one to
    // the complete, independently positioned set of one owner's AXFullScreen
    // windows. A title claimed by another owner or a conflicting PID vetoes it.
    func displayTitleGroups(
        _ fields: [TileKey: TileAttributes], windows: [FullScreenWindow]
    ) -> [TileKey: Match] {
        guard fields.count >= 2, windows.contains(where: { $0.display != nil }) else { return [:] }
        var byDisplay = [UInt32: [String: [TileKey]]]()
        for (key, tile) in fields {
            if let name = fullTitle(tile) {
                byDisplay[key.display, default: [:]][name, default: []].append(key)
            }
        }
        let byTitle = Dictionary(grouping: windows, by: \.title)
        var matches = [TileKey: Match]()
        for (owner, owned) in Dictionary(grouping: windows, by: \.owner) {
            let processes = apps.filter { $0.app == owner }
            guard processes.count == 1, let process = processes.first, candidates(owner.name) == [owner],
                owned.allSatisfy({ $0.display != nil })
            else { continue }
            for (display, group) in Dictionary(grouping: owned, by: \.display) where group.count >= 2 {
                guard let display, let labels = byDisplay[display] else { continue }
                var verified = [TileKey]()
                for window in group {
                    guard byTitle[window.title]?.count == 1,
                        let keys = labels[window.title], keys.count == 1, let key = keys.first,
                        let tile = fields[key],
                        tile.related.allSatisfy({ $0 == process.pid }),
                        !apps.contains(where: { $0.app != owner && $0.app.bundle == tile.identifier })
                    else { break }
                    verified.append(key)
                }
                guard verified.count == group.count else { continue }
                // Only the app identity is exposed by this fallback.
                for key in verified { matches[key] = Match(.displayTitleGroup, owner) }
            }
        }
        return matches
    }

    func resolveRows(
        _ rows: inout [Sample], pending: [TileKey: TileAttributes], windows: WindowCatalog, titles: Bool
    ) {
        let numbered = numberedGroups(pending, windows: windows.windows)
        let grouped = windows.complete ? [:] : displayTitleGroups(pending, windows: windows.windows)
        for i in rows.indices where rows[i].finding == .expanded {
            for j in rows[i].tiles.indices {
                let key = TileKey(display: rows[i].display, tile: rows[i].tiles[j].id)
                guard let attr = pending[key] else { continue }
                let match = resolveWithWindows(
                    attr, windows: windows.windows, complete: windows.complete, titles: titles)
                if match.reason == .noMatch {
                    rows[i].tiles[j].match = grouped[key] ?? numbered[key] ?? match
                } else {
                    rows[i].tiles[j].match = match
                }
            }
        }
    }
}
