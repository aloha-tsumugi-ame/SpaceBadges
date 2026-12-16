import XCTest

@testable import SpaceBadges

final class SplitViewTests: XCTestCase {
    let fixture = Fixture()
    var resolver: Resolver {
        Resolver(
            apps: fixture.apps,
            labels: Labels(
                fullscreen: ["フルスクリーン%@を選択", "exit to full screen %@"],
                desktop: ["%@を選択", "exit to %@"], split: ["%@と%@", "%@ & %@", "«%2$@ / %1$@»"]))
    }

    func testSplitNamesAndOrder() {
        for attr in [
            TileAttributes(title: "SoraとMori"),
            TileAttributes(title: "Sora と Mori", detail: "フルスクリーンSoraとMoriを選択"),
            TileAttributes(detail: "exit to full screen Sora & Mori"),
            TileAttributes(title: "«Mori / Sora»"),
            TileAttributes(title: "Sora & Mori", related: [2, 1], multiple: true),
            TileAttributes(related: [1, 2], multiple: true, orderedWindows: true),
        ] {
            let match = resolver.resolve(attr)
            XCTAssertEqual(match.reason, .splitPair)
            XCTAssertEqual(match.apps.map(\.name), ["Sora", "Mori"])
            XCTAssertNil(match.app)
        }
        XCTAssertEqual(resolver.resolve(TileAttributes(title: "MoriとSora")).apps.map(\.name), ["Mori", "Sora"])
        XCTAssertEqual(resolver.resolve(TileAttributes(title: "SoraとSora")).apps.map(\.name), ["Sora", "Sora"])
    }

    func testNeverShowsOneSideOrConflictingApps() {
        for attr in [
            TileAttributes(title: "Sora & missing"), TileAttributes(title: "Sora", multiple: true),
            TileAttributes(title: "SoraとMori", detail: "Sora"),
            TileAttributes(title: "SoraとMori", detail: "MoriとSora"),
            TileAttributes(title: "SoraとMori", detail: "exit to Desktop 1"),
            TileAttributes(title: "SoraとMori", related: [3, 1]),
            TileAttributes(title: "SoraとMori", related: [2, 1], orderedWindows: true),
            TileAttributes(title: "SoraとMori", related: [1, 2, 3]),
            TileAttributes(title: "SoraとMori", add: true),
            TileAttributes(title: "SoraとMori", tooManyWindows: true),
            TileAttributes(related: [1, 2], multiple: true),
            TileAttributes(identifier: "test.2", related: [1, 2], multiple: true, orderedWindows: true),
        ] {
            XCTAssertTrue(resolver.resolve(attr).apps.isEmpty)
        }
        let extra = Candidate(pid: 222, app: AppIdentity(bundle: "extra", name: "Mori"))
        let duplicate = Resolver(apps: fixture.apps + [extra], labels: resolver.labels)
        XCTAssertEqual(duplicate.resolve(TileAttributes(title: "Sora & Mori")).reason, .ambiguous)
    }

    func testSeparatorInApplicationName() {
        let duo = Candidate(pid: 333, app: AppIdentity(bundle: "duo", name: "Ink & Paper"))
        let r = Resolver(apps: fixture.apps + [duo], labels: resolver.labels)
        XCTAssertEqual(r.resolve(TileAttributes(title: "Ink & Paper")).apps, [duo.app])
        XCTAssertEqual(
            r.resolve(TileAttributes(title: "Ink & Paper & Mori")).apps.map(\.name), ["Ink & Paper", "Mori"])
    }

    func testOneTileAndTwoAnonymousIdentities() throws {
        let match = resolver.resolve(TileAttributes(title: "SoraとMori"))
        var sample = fixture.row()
        sample.tiles = [Tile(id: 1, rect: sample.tiles[1].rect, match: match)]
        let plans = Badge.plan(sample, on: fixture.screen)
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans.first?.apps.count, 2)
        XCTAssertEqual(Diagnostic.distinct(sample), 2)
        XCTAssertEqual(sample.unknown, 0)
        var d = Diagnostic(mode: .all, start: 1)
        d.record(sample, at: 2, offTiles: true, plans: plans, shown: [1], pool: 1, query: 0.01, command: 0.001)
        let event = try XCTUnwrap(d.events.first)
        XCTAssertEqual(event.rows.first?.apps, [1, 2])
        XCTAssertEqual(event.matched, 1)
        XCTAssertEqual(event.displayed, 1)
        let json = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
        for sensitive in ["Sora", "Mori", "test.0", "test.1"] { XCTAssertFalse(json.contains(sensitive)) }
    }

    func testSplitLayoutFitsBothOrNeither() throws {
        for (width, height, text) in [(160, 90, true), (149, 89, true), (104, 67, false), (95, 60, false)] {
            let tile = CGRect(x: 0, y: 0, width: width, height: height)
            let plan = try XCTUnwrap(Placement.make(in: tile, neighbors: [], split: true))
            XCTAssertEqual(plan.hasText, text)
            XCTAssertTrue(tile.insetBy(dx: 5, dy: 5).contains(plan.frame))
            XCTAssertFalse(plan.frame.intersects(CGRect(x: 0, y: tile.maxY - 20, width: 20, height: 20)))
            XCTAssertGreaterThan(plan.frame.width / 2, plan.iconSide)
            XCTAssertNil(Placement.make(in: tile, neighbors: [plan.frame], split: true))
        }
        XCTAssertNil(Placement.make(in: CGRect(x: 0, y: 0, width: 52, height: 45), neighbors: [], split: true))
    }
}
