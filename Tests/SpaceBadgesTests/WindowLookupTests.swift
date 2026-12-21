import ApplicationServices
import XCTest

@testable import SpaceBadges

final class WindowLookupTests: XCTestCase {
    let terminal = AppIdentity(bundle: "com.apple.Terminal", name: "ターミナル")
    let other = AppIdentity(bundle: "test.other", name: "Control")
    let names = ["First — zsh — 80×24", "Second — make — 80×24"]
    var resolver: Resolver {
        Resolver(
            apps: [Candidate(pid: 11, app: terminal), Candidate(pid: 12, app: other)],
            labels: Labels(fullscreen: ["フルスクリーン%@を解除"], desktop: ["終了して%@に戻る"]))
    }

    func page(_ display: UInt32, names: [String]) -> (Sample, [TileKey: TileAttributes]) {
        var fields = [TileKey: TileAttributes]()
        let tiles = names.enumerated().map { i, title in
            let attr = TileAttributes(title: title, detail: "フルスクリーン\(title)を解除")
            fields[TileKey(display: display, tile: i)] = attr
            return Tile(
                id: i, rect: CGRect(x: 100 + i * 192, y: 28, width: 160, height: 90),
                match: resolver.resolve(attr))
        }
        return (Sample(finding: .expanded, tiles: tiles, display: display), fields)
    }

    func testMenuBudgetStartsAfterGeometryAndIsSharedAcrossOwners() {
        var now = 0.0
        let menu = WindowMenu(deadline: 1, now: { now })
        let shortPass = WindowMenu(deadline: 0.052, now: { now })
        var reads = 0
        let query: FullScreenWindows.ReadAttribute = { _, _, _ in
            reads += 1
            return (.cannotComplete, nil)
        }
        now = 0.050 // WindowServer took longer than the menu budget.
        _ = menu.titles(pid: 11, sought: Set(names), query: query)
        XCTAssertEqual(reads, 1)
        now = 0.060
        _ = shortPass.titles(pid: 11, sought: Set(names), query: query)
        XCTAssertEqual(reads, 1)
        now = 0.086
        _ = menu.titles(pid: 12, sought: Set(names), query: query)
        XCTAssertEqual(reads, 1)
    }

    func testMenuGroupDiagnosticsDistinguishEmptyAndFilteredWindows() throws {
        let (row, fields) = page(1, names: names)
        var log = Diagnostic(mode: .all, start: 0)
        let cases: [WindowLookup] = [.empty, .notFullScreen, .missingAttribute, .incomplete, .available]
        for (index, expected) in cases.enumerated() {
            let result = FullScreenWindows(deadline: ProcessInfo.processInfo.systemUptime + 1).collect(
                resolver.apps.filter { $0.app == terminal }, screens: [], repeatedLabels: resolver.repeatedLabels(fields)
            ) { element, key, _ in
                switch key {
                case kAXWindowsAttribute:
                    if expected == .incomplete { return (.cannotComplete, nil) }
                    return (.success, (expected == .empty ? [] : [element]) as CFArray)
                case "AXFullScreen":
                    return (.success, expected == .notFullScreen ? kCFBooleanFalse : kCFBooleanTrue)
                case kAXTitleAttribute:
                    if expected == .missingAttribute { return (.noValue, nil) }
                    return (.success, self.names[0] as NSString)
                default: return (.attributeUnsupported, nil)
                }
            }
            var rows = [row]
            resolver.resolveWindowMenus(
                &rows, pending: fields, windows: result,
                counts: { [WindowMenu.Owner(display: 1, pid: 11): 2] }, titles: { _, _ in self.names })
            XCTAssertEqual(rows[0].groupLookups, [expected])
            XCTAssertEqual(rows[0].matched.count, 2)
            log.record(rows[0], at: Double(index), offTiles: true, plans: [], shown: [], pool: 0, query: 0, command: 0)
        }
        let report = log.report(now: 6)
        XCTAssertTrue(report.displaySummary.contains { $0.contains("延べ5件　一覧が空 1件　全画面なし 1件") })
        XCTAssertTrue(report.displaySummary.contains { $0.contains("属性不足 1件　照会未完了 1件　候補あり 1件") })
        let json = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(json.contains("zsh"))
        XCTAssertFalse(json.contains(terminal.bundle))
    }

    func testSuccessfulEmptyArrayHasNoFullScreenEvidence() {
        let (row, fields) = page(1, names: names)
        let result = FullScreenWindows(deadline: ProcessInfo.processInfo.systemUptime + 1).collect(
            resolver.apps, screens: [], repeatedLabels: resolver.repeatedLabels(fields)
        ) { _, key, _ in
            XCTAssertEqual(key, kAXWindowsAttribute)
            return (.success, [] as CFArray)
        }
        XCTAssertTrue(result.complete)
        XCTAssertTrue(result.windows.isEmpty)
        var rows = [row]
        resolver.resolveRows(&rows, pending: fields, windows: result, titles: false)
        XCTAssertEqual(rows[0].unknown, 2)
    }

    func testCorrelatesMissesWithReadsOnTheSamePassOnly() throws {
        var log = Diagnostic(mode: .all, start: 0)
        let first = page(1, names: names).0
        let second = page(2, names: [other.name]).0
        var absent = first
        absent.tiles.removeAll()
        for i in 0..<243 {
            let misses = i < 240
            var roles = i < 239 || !misses ? ["fullWindows": i < 238 ? 0 : 1] : [:]
            if i == 0 || i > 240 { roles["incompleteWindowLookup"] = 1 }
            log.record(
                Survey([misses ? first : absent, second], roles: roles),
                at: Double(i) / 10, offTiles: true, plans: [], shown: [], pool: 0,
                query: 0.03, command: 0.001)
        }
        let report = log.report(now: 30)
        let lines = report.displaySummary
        XCTAssertTrue(lines.contains { $0.contains("一部未完了　3回") })
        XCTAssertEqual(lines.filter { $0.contains("未判定あり") }.count, 1)
        XCTAssertTrue(lines.contains { $0.contains("未判定あり 240回　うち一覧未完了と同時 1回") })
        XCTAssertTrue(lines.contains { $0.contains("未判定時の一覧照会 239回　全画面の候補0件 238回") })
        let json = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(json.contains("zsh"))
        XCTAssertFalse(json.contains(terminal.bundle))
    }
}

extension WindowLookupTests {
    private func probe(
        display: UInt32 = 1, records: [WindowMenu.Owner: Int]? = nil,
        labels: [String]? = nil, results: [String]?, catalog: [FullScreenWindow] = [],
        mutate: (inout [TileKey: TileAttributes]) -> Void = { _ in }
    ) -> Sample {
        var (row, pending) = page(display, names: labels ?? names)
        mutate(&pending)
        let sizes = records ?? [WindowMenu.Owner(display: display, pid: 11): 2]
        let windows = WindowCatalog(windows: catalog)
        var rows = [row]
        resolver.resolveRows(&rows, pending: pending, windows: windows, titles: true)
        resolver.resolveWindowMenus(
            &rows, pending: pending, windows: windows, counts: { sizes },
            titles: { _, _ in results })
        row = rows[0]
        return row
    }

    func testMenuFillsTheEmptyCatalogOnlyWithExactIndependentTitles() throws {
        for display in [UInt32(1), 2, 3] {
            let sample = probe(display: display, results: names.reversed())
            XCTAssertEqual(sample.menuLookup, .matched)
            XCTAssertEqual(sample.matched.count, 2)
            XCTAssertTrue(
                sample.tiles.allSatisfy {
                    $0.match.app == terminal && $0.match.reason == .windowMenuGroup
                        && $0.match.windowTitle == nil
                })
            var log = Diagnostic(mode: .all, start: 0)
            log.record(sample, at: 1, offTiles: true, plans: [], shown: [], pool: 0, query: 0.01, command: 0)
            let r = log.report(now: 2)
            XCTAssertTrue(r.displaySummary.contains { $0.contains("窓メニューで補完 1回") })
            let json = String(decoding: try JSONEncoder().encode(r), as: UTF8.self)
            XCTAssertFalse(json.contains("zsh"))
            XCTAssertFalse(json.contains(terminal.bundle))
        }
        let mixed = probe(results: names, catalog: [FullScreenWindow(owner: terminal, title: names[0])])
        XCTAssertEqual(mixed.tiles.map(\.match.reason), [.fullWindowTitle, .windowMenuGroup])
    }

    func testGeometryNeverSufficesOrMigratesBetweenDisplays() {
        for result: [String]? in [
            nil, [], [names[0]], [names[0], names[0]], names + [names[0]],
            [names[0], names[1] + "extra"],
        ] {
            XCTAssertEqual(probe(results: result).unknown, 2)
        }
        let a = WindowMenu.Owner(display: 1, pid: 11)
        let b = WindowMenu.Owner(display: 2, pid: 11)
        let c = WindowMenu.Owner(display: 1, pid: 12)
        for sizes in [[a: 1, b: 1], [b: 2], [a: 2, c: 2], [:]] {
            XCTAssertEqual(probe(records: sizes, results: names).unknown, 2)
        }
        let duplicate = probe(labels: names + [names[0]], results: names)
        XCTAssertEqual(duplicate.unknown, 3)
        let first = TileKey(display: 1, tile: 0)
        XCTAssertEqual(probe(results: names) { $0[first]?.related = [12] }.unknown, 2)
        XCTAssertEqual(probe(results: names) { $0[first]?.identifier = other.bundle }.unknown, 2)
        XCTAssertEqual(probe(results: names) { $0[first]?.multiple = true }.unknown, 2)
        XCTAssertEqual(probe(results: names) { $0[first]?.detail = "" }.unknown, 2)
    }

    func testWindowServerCountsFilterByPIDLayerSizeAndIdentity() {
        let screen = Screen(id: 10, primary: CGRect(x: 0, y: 0, width: 1920, height: 1080), only: true)
        func record(
            _ id: Int, pid: Int = 11, layer: Int = 0, alpha: Double = 1,
            width: Int = 1920, height: Int = 1080
        ) -> [String: Any] {
            let frame = CGRect(x: 0, y: 0, width: width, height: height)
            return [
                kCGWindowOwnerPID as String: NSNumber(value: pid),
                kCGWindowLayer as String: NSNumber(value: layer),
                kCGWindowNumber as String: NSNumber(value: id),
                kCGWindowAlpha as String: NSNumber(value: alpha),
                kCGWindowBounds as String: frame.dictionaryRepresentation,
            ]
        }
        let counts = WindowMenu.counts(
            [
                record(1), record(2), record(2), record(3, layer: 5), record(4, height: 32),
                record(5, height: 30), record(6, alpha: 0), record(7, width: 960), record(8, pid: 42), [:],
            ], screens: [screen], pids: [11])
        XCTAssertEqual(counts, [WindowMenu.Owner(display: 10, pid: 11): 2])
    }
}

extension WindowLookupTests {
    func testMenuReaderOnlyUsesWindowListAndRejectsPartialReads() {
        let token = AXUIElementCreateApplication(11)
        func lookup(_ header: String, bad: AXError? = nil, shortcut: String = "1", foreign: Bool = false)
            -> [String]?
        {
            var request = 0
            let menu = WindowMenu(deadline: ProcessInfo.processInfo.systemUptime + 1)
            return menu.titles(pid: 11, sought: Set(names)) { _, key, _ in
                defer { request += 1 }
                switch request {
                case 0:
                    XCTAssertEqual(key, kAXMenuBarAttribute)
                    return (.success, token)
                case 1:
                    XCTAssertEqual(key, kAXChildrenAttribute)
                    return (.success, [token, token] as CFArray)
                case 2: return (.success, "File" as NSString)
                case 3: return (.success, header as NSString)
                case 4:
                    XCTAssertEqual(key, kAXChildrenAttribute)
                    return (.success, [token] as CFArray)
                case 5:
                    let last = foreign ? AXUIElementCreateApplication(12) : token
                    return (.success, [token, token, token, token, last] as CFArray)
                case 6: return (.success, self.names[1] as NSString)
                case 7: return (.success, kAXMenuItemRole as NSString)
                case 8:
                    XCTAssertEqual(key, kAXMenuItemCmdCharAttribute)
                    return (.success, shortcut as NSString)
                case 9:
                    if let bad { return (bad, nil) }
                    return (.success, self.names[0] as NSString)
                case 10: return (.success, kAXMenuItemRole as NSString)
                case 11: return (.attributeUnsupported, nil)
                case 12: return (.success, "Other title" as NSString)
                case 13: return (.noValue, nil)
                default:
                    XCTFail("Read past the menu separator")
                    return (.failure, nil)
                }
            }
        }
        XCTAssertEqual(lookup("Window"), names.reversed())
        XCTAssertEqual(lookup("ウインドウ"), names.reversed())
        XCTAssertNil(lookup("Help"))
        XCTAssertNil(lookup("Window", bad: .cannotComplete))
        XCTAssertNil(lookup("Window", shortcut: "m"))
        XCTAssertNil(lookup("Window", foreign: true))
        XCTAssertNil(
            WindowMenu(deadline: 0).titles(pid: 11, sought: Set(names)) { _, _, _ in
                XCTFail("Expired budget must stop before the first read")
                return (.failure, nil)
            })
    }

    func testMenuConflictsAndReadFailuresStayLocalToOneDisplay() {
        let a = page(1, names: names)
        let b = page(2, names: ["East", "West"])
        let sizes = [
            WindowMenu.Owner(display: 1, pid: 11): 2, WindowMenu.Owner(display: 1, pid: 12): 2,
            WindowMenu.Owner(display: 2, pid: 11): 2,
        ]
        for unreadable in [true, false] {
            var rows = [a.0, b.0]
            var queried = [pid_t]()
            resolver.resolveWindowMenus(
                &rows, pending: a.1.merging(b.1) { x, _ in x }, windows: WindowCatalog(),
                counts: { sizes },
                titles: { pid, _ in
                    queried.append(pid)
                    if pid == 12 { return unreadable ? nil : [self.names[0]] }
                    return self.names + ["East", "West"]
                })
            XCTAssertEqual(queried.sorted(), [11, 12])
            XCTAssertEqual(rows[0].unknown, 2)
            XCTAssertEqual(rows[0].menuLookup, unreadable ? .unavailable : .mismatch)
            XCTAssertEqual(rows[1].matched.map(\.match.app), [terminal, terminal])
        }
    }

    func testDoesNotQueryWhenSingleCollapsedInterruptedOrAlreadyResolved() {
        let (row, fields) = page(1, names: names)
        for mode in 0..<4 {
            var rows = [row]
            if mode == 0 { rows[0].tiles.removeLast() }
            if mode == 1 { rows[0].finding = .collapsed }
            if mode == 2 { rows[0].partialRead = true }
            if mode == 3 {
                for i in rows[0].tiles.indices { rows[0].tiles[i].match = Match(.fullWindowTitle, terminal) }
            }
            resolver.resolveWindowMenus(
                &rows, pending: fields, windows: WindowCatalog(),
                counts: {
                    XCTFail("Unnecessary metadata lookup")
                    return [:]
                },
                titles: { _, _ in
                    XCTFail("Unnecessary menu lookup")
                    return nil
                })
        }
    }
}

extension WindowLookupTests {
    func testRepeatedMenuTitlesProveOnlyTheCommonOwner() {
        let owner = WindowMenu.Owner(display: 1, pid: 11)
        for count in [2, 3, 7] {
            let repeated = Array(repeating: names[0], count: count)
            let fields = page(1, names: repeated).1
            XCTAssertEqual(resolver.repeatedLabels(fields)[1], Set([names[0]]))
            let matched = probe(records: [owner: count], labels: repeated, results: repeated)
            XCTAssertEqual(matched.matched.count, count)
            XCTAssertTrue(matched.tiles.allSatisfy {
                $0.match.app == terminal && $0.match.windowTitle == nil && $0.match.reason == .windowMenuGroup
            })
            for incomplete in [Array(repeated.dropLast()), repeated + [names[0]]] {
                XCTAssertEqual(probe(records: [owner: count], labels: repeated, results: incomplete).unknown, count)
            }
            let conflict = probe(records: [owner: count], labels: repeated, results: repeated) {
                $0[TileKey(display: 1, tile: count - 1)]?.related = [12]
            }
            XCTAssertEqual(conflict.unknown, count)
        }
        let mixed = names + [names[0]]
        XCTAssertEqual(probe(records: [owner: 3], labels: mixed, results: mixed.reversed()).matched.count, 3)
        XCTAssertEqual(probe(records: [owner: 3], labels: mixed, results: names + [names[1]]).unknown, 3)
    }
}

extension WindowLookupTests {
    func testTwoTerminalSpacesWithSevenWindowServerRecords() {
        let owner = WindowMenu.Owner(display: 1, pid: 11)
        let otherOwner = WindowMenu.Owner(display: 1, pid: 12)
        let sizes = [owner: 7]
        let row = probe(records: sizes, results: names.reversed())
        XCTAssertEqual(row.matched.map(\.match.app), [terminal, terminal])
        XCTAssertEqual(row.menuLookup, .matched)
        XCTAssertEqual(row.menuEvidence?.windows, 7)
        XCTAssertEqual(row.menuEvidence?.tiles, 2)
        XCTAssertEqual(row.menuEvidence?.matches, 2)
        XCTAssertEqual(probe(records: sizes, results: []).menuEvidence?.matches, 0)
        XCTAssertEqual(probe(records: sizes, results: [names[0]]).unknown, 2)
        XCTAssertEqual(probe(records: sizes, results: nil).unknown, 2)
        XCTAssertEqual(probe(records: sizes, labels: names + ["Unrelated"], results: names).unknown, 3)
        XCTAssertEqual(probe(records: [otherOwner: 7], results: names).unknown, 2)
        XCTAssertEqual(probe(records: [owner: 7, otherOwner: 2], results: names).unknown, 2)
        XCTAssertEqual(probe(records: sizes, results: names) {
            $0[TileKey(display: 1, tile: 0)]?.related = [12]
        }.unknown, 2)
    }
}

extension WindowLookupTests {
    func testLeftDisplaySurplusProducesTwoBadgePlansWithNoWindowTitles() {
        let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let left = Screen(id: 3, primary: primary, only: false,
            frame: CGRect(x: -1920, y: -46, width: 1920, height: 1080))
        let screens = [Screen(id: 1, primary: primary, only: false, scale: 2),
            Screen(id: 2, primary: primary, only: false,
                frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080)), left]
        let records: [[String: Any]] = (1...7).map { id in
            let rect = CGRect(x: -1920, y: -16, width: 1920, height: 1044)
            return [
                kCGWindowOwnerPID as String: NSNumber(value: 11),
                kCGWindowLayer as String: NSNumber(value: 0),
                kCGWindowNumber as String: NSNumber(value: id),
                kCGWindowAlpha as String: NSNumber(value: 1.0),
                kCGWindowBounds as String: rect.dictionaryRepresentation,
            ]
        }
        let counts = WindowMenu.counts(records, screens: screens, pids: [11, 12])
        XCTAssertEqual(counts, [WindowMenu.Owner(display: 3, pid: 11): 7])
        for labels in [names, [names[0], names[0]]] {
            let (original, fields) = page(3, names: labels)
            var row = original
            for j in row.tiles.indices {
                row.tiles[j].rect = CGRect(x: -1136 + 192 * j, y: -24, width: 160, height: 90)
            }
            var rows = [row]
            let windows = WindowCatalog(lookup: [11: .empty])
            resolver.resolveRows(&rows, pending: fields, windows: windows, titles: true)
            resolver.resolveWindowMenus(&rows, pending: fields, windows: windows,
                counts: { counts }, titles: { _, sought in labels.filter(sought.contains) })
            let plans = Survey(rows).badges(on: screens,
                settings: Appearance())
            XCTAssertEqual(plans.map(\.display), [3, 3])
            XCTAssertEqual(plans.map(\.apps), [[terminal], [terminal]])
            XCTAssertTrue(plans.allSatisfy { $0.title == nil && left.frame.contains($0.placement.frame) })
        }
    }
}
