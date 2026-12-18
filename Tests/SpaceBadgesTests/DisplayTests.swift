import XCTest

@testable import SpaceBadges

final class DisplayTests: XCTestCase {
    let origin = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let f = Fixture()
    var screens: [Screen] {
        [
            origin, CGRect(x: -1440, y: 120, width: 1440, height: 900),
            CGRect(x: 300, y: 1080, width: 1280, height: 900),
            CGRect(x: 1920, y: -120, width: 1200, height: 1200),
            CGRect(x: 0, y: -900, width: 1440, height: 900),
        ].enumerated().map { i, frame in
            Screen(
                id: UInt32(786000 + i), primary: origin, only: false, scale: i % 2 == 0 ? 1 : 2, frame: frame)
        }
    }
    func row(_ screen: Screen, _ app: Int) -> Sample {
        let frame = CGRect(
            x: screen.axFrame.minX, y: screen.axFrame.minY, width: screen.frame.width, height: 146)
        let rect = CGRect(x: frame.minX + 100.25, y: frame.minY + 28, width: 160, height: 90)
        return Sample.classify(
            [Tile(id: 1, rect: rect, match: Match(.exactName, f.apps[app].app))],
            screen: screen, display: screen.id, frame: frame)
    }

    func testGlobalOriginAndScaleInAllDirections() throws {
        let displays = screens
        let rows = displays.enumerated().map { row($1, $0) }
        let result = Survey(rows)
        let badges = result.badges(on: displays.reversed(), settings: Appearance())
        XCTAssertEqual(result.matched.count, 5)
        XCTAssertEqual(Set(badges.map(\.key)).count, 5)
        XCTAssertEqual(result.distinct, 5)
        XCTAssertTrue(result.offTiles(.zero, screens: displays))
        for (i, screen) in displays.enumerated() {
            let r = try XCTUnwrap(rows[i].tiles.first?.rect)
            let badge = try XCTUnwrap(badges.first { $0.display == screen.id })
            XCTAssertEqual(badge.apps, [f.apps[i].app])
            XCTAssertTrue(screen.frame.contains(badge.placement.frame))
            XCTAssertEqual(screen.convert(r).minX, screen.frame.minX + 100.25)
            XCTAssertEqual(screen.convert(r).maxY, screen.frame.maxY - 28)
            XCTAssertEqual(screen.layoutBounds(r).width, screen.scale == 2 ? 159.5 : 159)
            XCTAssertFalse(
                result.offTiles(
                    CGPoint(x: badge.placement.frame.midX, y: badge.placement.frame.midY), screens: displays))
            XCTAssertEqual(Screen.owner(of: rows[i].listFrame, display: nil, among: displays), screen)
            XCTAssertNil(Screen.owner(of: rows[i].listFrame, display: 999999, among: displays))
            for other in displays where other != screen {
                XCTAssertFalse(other.inStrip(r))
                XCTAssertTrue(Badge.plan(rows[i], on: other).isEmpty)
            }
        }
    }

    func testMissingIdentityAndMirrorsAreConservative() {
        let mirror = Screen(id: 42, primary: origin, only: false)
        let list = row(screens[0], 1).listFrame
        XCTAssertNil(Screen.owner(of: nil, display: nil, among: screens))
        XCTAssertNil(Screen.owner(of: list, display: nil, among: screens + [mirror]))
        XCTAssertEqual(Screen.owner(of: list, display: 42, among: screens + [mirror]), mirror)
        XCTAssertNil(
            Screen.owner(of: CGRect(x: 1, y: 420, width: 1920, height: 80), display: nil, among: screens))
        let foreign = Sample.classify(
            row(screens[1], 0).tiles, screen: screens[0], display: screens[0].id, frame: list)
        XCTAssertNotEqual(foreign.finding, .expanded)
    }

    func testIndependentFoldTimeoutReorderAndHotplug() {
        let a = row(screens[0], 1)
        let b = row(screens[2], 2)
        var engine = Engine()
        engine.configure(enabled: true, trusted: true, awake: true)
        for _ in 1...10 {
            let both = Survey([a, b])
            XCTAssertTrue(engine.consume(both, generation: engine.generation))
            XCTAssertEqual(engine.visible.count, 2)
            for finding in [Finding.idle, .collapsed, .timeout, .noList] {
                let changed = Survey([Sample(finding: finding, display: a.display), b])
                XCTAssertTrue(engine.consume(changed, generation: engine.generation))
                XCTAssertEqual(engine.visible.count, 1)
                XCTAssertEqual(changed.badges(on: screens, settings: Appearance()).map(\.display), [b.display])
            }
            let token = engine.generation
            engine.configure(enabled: true, trusted: true, awake: true, reset: true)
            XCTAssertFalse(engine.consume(both, generation: token))
            XCTAssertTrue(engine.visible.isEmpty)
            XCTAssertEqual(both.badges(on: [screens[0]], settings: Appearance()).count, 1)
            XCTAssertTrue(
                Survey([a, Sample(finding: .denied)]).badges(on: screens, settings: Appearance()).isEmpty)
        }
    }

    func testOneSuppressionCannotHideBehindAnotherDisplay() throws {
        let a = row(screens[0], 1)
        var b = row(screens[1], 0)
        b.tiles[0].match = Match(AppPair(left: f.apps[0].app, right: f.apps[2].app))
        let survey = Survey([a, b])
        let plans = survey.badges(on: screens, settings: Appearance())
        XCTAssertEqual(plans.count, 2)
        XCTAssertEqual(plans[1].apps.count, 2)
        var log = Diagnostic(mode: .all, start: 0)
        log.record(
            survey, at: 1, offTiles: true, plans: plans, shown: [plans[0].key], pool: 1, query: 0.05,
            command: 0.001)
        log.record(
            Survey([b, a]), at: 2, offTiles: true, plans: plans, shown: [plans[1].key], pool: 1, query: 0.05,
            command: 0.001)
        XCTAssertEqual(log.events[0].displays.map(\.displayed), [1, 0])
        XCTAssertEqual(log.events[0].rows.map(\.suppression), [nil, .noIcon])
        XCTAssertEqual(log.events[1].rows.map(\.screen), [2, 1])
        XCTAssertEqual(log.events[1].rows.map(\.suppression), [nil, .noIcon])
        let text = String(decoding: try JSONEncoder().encode(log.report(now: 3)), as: UTF8.self)
        XCTAssertFalse(text.contains("786000"))
        XCTAssertFalse(text.contains("786001"))
    }
}

extension DisplayTests {
    func testDuplicateTitlesAcrossDisplaysDisappearWhenOneFolds() throws {
        var a = row(screens[0], 0)
        var b = row(screens[1], 0)
        a.tiles[0].match.windowTitle = "First"
        b.tiles[0].match.windowTitle = "Second"
        let survey = Survey([b, a])
        let titles = Appearance(titles: true)
        XCTAssertEqual(survey.badges(on: screens, settings: titles).compactMap(\.title), ["Second", "First"])
        XCTAssertTrue(survey.badges(on: screens, settings: Appearance()).compactMap(\.title).isEmpty)
        XCTAssertTrue(
            survey.badges(on: screens, settings: Appearance(content: .icon, titles: true)).compactMap(\.title)
                .isEmpty)
        b.finding = .collapsed
        let only = Survey([a, b]).badges(on: screens, settings: titles)
        XCTAssertEqual(only.count, 1)
        XCTAssertNil(only.first?.title)
    }

    func testPartialLookupWithExactFixtureTitlesAndConflicts() {
        let app = AppIdentity(bundle: "test.badge", name: "Badge A")
        let resolver = Resolver(
            apps: [Candidate(pid: 1, app: app)], labels: Labels(fullscreen: ["フルスクリーン%@を選択"]))
        let windows = ["Badge A ・ 1", "Badge A ・ 2"].map { FullScreenWindow(owner: app, title: $0) }
        for w in windows {
            let tile = TileAttributes(title: w.title, detail: "フルスクリーン\(w.title)を選択")
            let match = resolver.resolveWithWindows(tile, windows: windows, complete: false, titles: true)
            XCTAssertEqual(match.app, app)
            XCTAssertEqual(match.windowTitle, w.title)
            var conflict = tile
            conflict.linkedTitle = "A different full-screen window"
            XCTAssertNil(
                resolver.resolveWithWindows(conflict, windows: windows, complete: false, titles: true)
                    .windowTitle)
        }
        for label in ["Badge A ・ 3", "Badge A ・", "フルスクリーンBadge A ・ 2を選択x"] {
            XCTAssertTrue(
                resolver.resolveWithWindows(TileAttributes(title: label), windows: windows, complete: false)
                    .apps.isEmpty)
        }
    }

    func testGeometrySafetyAcrossSettingsAndSmallTiles() {
        for width in stride(from: 50, through: 212, by: 9) {
            for height in stride(from: 40, through: 120, by: 7) {
                let rect = CGRect(x: -510, y: -1080, width: width, height: height)
                let control = CGRect(x: rect.minX, y: rect.maxY - 20, width: 20, height: 20)
                for size in Appearance.Size.allCases {
                    for content in Appearance.Content.allCases {
                        let settings = Appearance(content: content, size: size, titles: true)
                        for split in [true, false] {
                            guard
                                let p = Placement.make(
                                    in: rect, neighbors: [], split: split, settings: settings, title: true)
                            else { continue }
                            XCTAssertTrue(rect.insetBy(dx: 5, dy: 5).contains(p.frame))
                            XCTAssertFalse(p.frame.intersects(control))
                            XCTAssertGreaterThanOrEqual(p.frame.minY, rect.minY + 15)
                            XCTAssertGreaterThanOrEqual(p.frame.width, p.iconSide * (split ? 2 : 1))
                            XCTAssertTrue(p.hasIcon || p.hasText)
                            XCTAssertFalse(split && p.hasTitle)
                            XCTAssertFalse(p.hasTitle && !p.hasText)
                        }
                    }
                }
            }
        }
    }
}
