import ApplicationServices
import XCTest

@testable import SpaceBadges

final class DisplayTitleGroupTests: XCTestCase {
    let terminal = AppIdentity(bundle: "com.apple.Terminal", name: "ターミナル")
    let control = AppIdentity(bundle: "fixture.control", name: "Sora")
    let names = ["First — zsh — 80×24", "Second — make — 80×24", "Third — zsh — 100×36"]
    var resolver: Resolver {
        Resolver(
            apps: [Candidate(pid: 11, app: terminal), Candidate(pid: 12, app: control)],
            labels: Labels(fullscreen: ["フルスクリーン%@を選択", "exit to full screen %@"], desktop: ["机%@"]))
    }
    var screens: [Screen] {
        let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
        return [
            Screen(id: 1, primary: primary, only: false, scale: 2),
            Screen(
                id: 2, primary: primary, only: false, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080)),
            Screen(
                id: 3, primary: primary, only: false, frame: CGRect(x: 300, y: 982, width: 1600, height: 900)),
        ]
    }
    func attr(_ title: String) -> TileAttributes {
        TileAttributes(title: title, detail: "フルスクリーン\(title)を選択")
    }
    func pending(_ count: Int = 2) -> [TileKey: TileAttributes] {
        Dictionary(uniqueKeysWithValues: (0..<count).map { (TileKey(display: 1, tile: $0), attr(names[$0])) })
    }
    func windows(_ count: Int = 2) -> [FullScreenWindow] {
        names.prefix(count).map { FullScreenWindow(owner: terminal, title: $0, display: 1) }
    }

    // Use opaque process handles only. Provide all AX responses locally, including
    // the unrelated process timeout that made the old catalog unusable.
    func collect(_ fields: [TileKey: TileAttributes], frames: [CGRect], skipTitle: Bool = false)
        -> WindowCatalog
    {
        let r = resolver
        var next = 0
        var frame = 0
        return FullScreenWindows(deadline: ProcessInfo.processInfo.systemUptime + 1).collect(
            r.apps, screens: screens, repeatedLabels: r.repeatedLabels(fields)
        ) { element, key, _ in
            var pid: pid_t = 0
            guard AXUIElementGetPid(element, &pid) == .success, pid == 11 else { return (.cannotComplete, nil) }
            switch key {
            case kAXWindowsAttribute:
                return (.success, Array(repeating: element, count: frames.count) as CFArray)
            case "AXFullScreen": return (.success, kCFBooleanTrue)
            case kAXTitleAttribute:
                defer { next += 1 }
                if skipTitle && next == frames.count - 1 { return (.noValue, nil) }
                return (.success, self.names[next] as NSString)
            case kAXPositionAttribute:
                var point = frames[frame].origin
                return (.success, AXValueCreate(.cgPoint, &point))
            case kAXSizeAttribute:
                var size = frames[frame].size
                frame += 1
                return (.success, AXValueCreate(.cgSize, &size))
            default: return (.attributeUnsupported, nil)
            }
        }
    }

    func testSameDisplayTwoOrThreeTitlesWithSlowUnrelatedOwner() throws {
        for count in [2, 3] {
            for target in screens {
                let r = resolver
                let fields = Dictionary(
                    uniqueKeysWithValues: (0..<count).map {
                        (TileKey(display: target.id, tile: $0), attr(names[$0]))
                    })
                let catalog = collect(fields, frames: Array(repeating: target.axFrame, count: count))
                XCTAssertFalse(catalog.complete)
                XCTAssertEqual(catalog.windows.map(\.display), Array(repeating: target.id, count: count))
                var rows = screens.map { screen -> Sample in
                    let labels =
                        (screen.id == target.id ? Array(names.prefix(count).reversed()) : []) + [control.name]
                    let tiles = labels.enumerated().map { index, name in
                        Tile(
                            id: screen.id == target.id && index < count ? count - 1 - index : index,
                            rect: CGRect(
                                x: screen.axFrame.minX + 70 + CGFloat(index) * 170, y: screen.axFrame.minY + 30,
                                width: 150, height: 90), match: r.resolve(attr(name)))
                    }
                    return Sample.classify(tiles, screen: screen, display: screen.id, frame: nil)
                }
                r.resolveRows(&rows, pending: fields, windows: catalog, titles: true)
                let survey = Survey(rows, roles: ["incompleteWindowLookup": 1])
                let plans = survey.badges(on: screens, settings: Appearance(titles: true))
                let badges = plans.filter { $0.apps == [terminal] }
                XCTAssertEqual(badges.count, count)
                XCTAssertEqual(plans.count, count + 3)
                XCTAssertTrue(badges.allSatisfy { $0.display == target.id && $0.title == nil })
                XCTAssertEqual(survey.unknown, 0)
                var log = Diagnostic(mode: .all, start: 0)
                log.record(
                    survey, at: 1, offTiles: true, plans: plans, shown: Set(plans.map(\.key)),
                    pool: plans.count, query: 0.01, command: 0.003)
                let report = log.report(now: 2)
                XCTAssertTrue(report.displaySummary.contains { $0.contains("ウインドウ名で照合") })
                let text = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
                XCTAssertFalse(text.contains("zsh"))
                XCTAssertFalse(text.contains(terminal.bundle))
            }
        }
    }

    func testNoEvidenceBorrowedAcrossScreensOrMissingWindows() {
        let r = resolver
        let fields = pending()
        let a = screens[0].axFrame
        let b = screens[1].axFrame
        for catalog in [
            collect(fields, frames: [a, b]), collect(fields, frames: [b, b]),
            collect(fields, frames: [a, a, a]), collect(fields, frames: [a, a, a], skipTitle: true),
            collect(fields, frames: [a, .zero]),
            collect(fields, frames: [a, a.insetBy(dx: a.width / 4, dy: 0)]),
        ] {
            XCTAssertTrue(r.displayTitleGroups(fields, windows: catalog.windows).isEmpty)
        }
        let split = [
            TileKey(display: 1, tile: 0): attr(names[0]), TileKey(display: 2, tile: 0): attr(names[1]),
        ]
        XCTAssertTrue(r.repeatedLabels(split).isEmpty)
        XCTAssertTrue(r.displayTitleGroups(split, windows: windows()).isEmpty)
        let single = [TileKey(display: 1, tile: 0): attr(names[0])]
        XCTAssertTrue(r.displayTitleGroups(single, windows: windows()).isEmpty)
        XCTAssertNil(Screen.fullScreenOwner(of: a, among: screens + [screens[0]]))
    }

    func testOnePerDisplayUsesTheAppNameAndDoesNotNeedWindowAccess() {
        let r = resolver
        let rows = screens.prefix(2).map { screen in
            let text = screen.id == 1 ? "ターミナル" : "Terminal"
            let rect = CGRect(x: screen.axFrame.minX + 70, y: screen.axFrame.minY + 30, width: 150, height: 90)
            let tile = Tile(id: 1, rect: rect, match: r.resolve(attr(text)))
            return Sample.classify([tile], screen: screen, display: screen.id, frame: nil)
        }
        let badges = Survey(rows).badges(on: screens, settings: Appearance())
        XCTAssertEqual(badges.map(\.display), [1, 2])
        XCTAssertEqual(badges.map(\.apps), [[terminal], [terminal]])
    }

    func testTwoOnOneDisplayAndOneElsewhereKeepIndependentEvidence() {
        let r = resolver
        let fields = pending()
        let catalog = collect(fields, frames: [screens[0].axFrame, screens[0].axFrame, screens[2].axFrame])
        let verified = r.displayTitleGroups(fields, windows: catalog.windows)
        XCTAssertEqual(Set(verified.keys), Set(fields.keys))
        XCTAssertTrue(verified.values.allSatisfy { $0.reason == .displayTitleGroup && $0.app == terminal })
        XCTAssertEqual(r.resolve(attr("ターミナル")).app, terminal)
    }

    func testTitleConflictsFailClosed() {
        let fields = pending()
        let r = resolver
        let first = TileKey(display: 1, tile: 0)
        for bad in [
            TileAttributes(title: names[0]), attr(names[1]), attr(names[0] + "x"),
            TileAttributes(title: "Sora", detail: attr(names[0]).detail),
            TileAttributes(title: names[0], detail: attr(names[0]).detail, identifier: control.bundle),
            TileAttributes(title: names[0], detail: attr(names[0]).detail, related: [12]),
            TileAttributes(title: names[0], detail: attr(names[0]).detail, multiple: true),
            TileAttributes(title: names[0], detail: attr(names[0]).detail, add: true),
        ] {
            var changed = fields
            changed[first] = bad
            XCTAssertTrue(r.displayTitleGroups(changed, windows: windows()).isEmpty)
        }
        let duplicate = FullScreenWindow(owner: control, title: names[0], display: 1)
        XCTAssertTrue(r.displayTitleGroups(fields, windows: windows() + [duplicate]).isEmpty)
        var ambiguous = fields
        ambiguous[TileKey(display: 1, tile: 2)] = attr(names[0])
        XCTAssertTrue(r.displayTitleGroups(ambiguous, windows: windows()).isEmpty)
    }
}
