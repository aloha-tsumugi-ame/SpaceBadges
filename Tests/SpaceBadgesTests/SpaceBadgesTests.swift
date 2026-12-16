import XCTest

@testable import SpaceBadges

final class SpaceBadgesTests: XCTestCase {
    let f = Fixture()

    func testT01Lifecycle() {
        var state = Engine()
        state.configure(enabled: true, trusted: true, awake: true, reset: true)
        for stage in [Finding.idle, .collapsed] {
            XCTAssertTrue(state.consume(Sample(finding: stage), generation: state.generation))
            XCTAssertTrue(state.visible.isEmpty)
        }
        let expanded = f.row()
        let initial = state.generation
        XCTAssertTrue(state.consume(expanded, generation: initial))
        XCTAssertEqual(state.visible.count, 11)
        let active = state.generation
        XCTAssertNotEqual(initial, active)
        XCTAssertTrue(state.consume(Sample(finding: .idle), generation: active))
        XCTAssertFalse(state.consume(expanded, generation: active))
        XCTAssertTrue(state.visible.isEmpty)
        for end in [Finding.timeout, .noList, .collapsed, .denied] {
            state.consume(expanded, generation: state.generation)
            let stale = state.generation
            state.consume(Sample(finding: end), generation: stale)
            XCTAssertFalse(state.consume(expanded, generation: stale))
            XCTAssertTrue(state.visible.isEmpty)
        }
        XCTAssertEqual(state.phase, .denied)
        for (enabled, awake) in [(false, true), (true, false)] {
            state.configure(enabled: true, trusted: true, awake: true)
            state.consume(expanded, generation: state.generation)
            let stale = state.generation
            state.configure(enabled: enabled, trusted: true, awake: awake)
            XCTAssertTrue(state.visible.isEmpty)
            state.configure(enabled: true, trusted: true, awake: true)
            XCTAssertFalse(state.consume(expanded, generation: stale))
        }
    }

    func testT02TwelveSpaces() throws {
        let sample = f.row()
        XCTAssertEqual(sample.tiles.count, 13)
        XCTAssertGreaterThan(
            try XCTUnwrap(sample.tiles[1].rect).width, try XCTUnwrap(sample.tiles[2].rect).width)
        let badges = Badge.plan(sample, on: f.screen)
        XCTAssertEqual(badges.compactMap { $0.apps.first?.name }, f.names)
        XCTAssertEqual(badges.map(\.tile), Array(1...11))
        for b in badges {
            let tile = f.screen.convert(try XCTUnwrap(sample.tiles[b.tile].rect))
            let p = b.placement
            XCTAssertTrue(p.hasText)
            XCTAssertTrue((24...32).contains(p.iconSide))
            XCTAssertTrue(tile.insetBy(dx: b.tile == 6 ? 6 : 5, dy: 5).contains(p.frame))
            XCTAssertFalse(p.frame.intersects(CGRect(x: tile.minX, y: tile.maxY - 20, width: 20, height: 20)))
            XCTAssertGreaterThanOrEqual(p.frame.minY - tile.minY, 15)
            for other in sample.tiles where other.id != b.tile {
                XCTAssertFalse(f.screen.convert(try XCTUnwrap(other.rect)).intersects(p.frame))
            }
        }
        XCTAssertNil(Placement.make(in: CGRect(x: 0, y: 0, width: 40, height: 25), neighbors: []))
        XCTAssertFalse(
            try XCTUnwrap(Placement.make(in: CGRect(x: 0, y: 0, width: 80, height: 60), neighbors: [])).hasText)
        var overlap = sample
        overlap.tiles[2].rect = overlap.tiles[1].rect
        XCTAssertEqual(Badge.plan(overlap, on: f.screen).count, 9)
    }

    func testT03ConservativeMatching() {
        let apps = f.apps + [Candidate(pid: 101, app: AppIdentity(bundle: "test.same", name: "Sora"))]
        let labels = Labels(
            fullscreen: ["フルスクリーン%@を選択", "exit to full screen %@"],
            desktop: ["%@を選択", "exit to %@", "デスクトップ%@"])
        let resolver = Resolver(apps: apps, labels: labels)
        for attr in [
            TileAttributes(), TileAttributes(title: "Sora"), TileAttributes(title: "Mori — memo"),
            TileAttributes(title: "Mori & Unknown"), TileAttributes(title: "Mori", multiple: true),
            TileAttributes(title: "Mori", related: [2, 2]), TileAttributes(title: "Mori", detail: "Taki"),
            TileAttributes(title: "Mori", related: [3]), TileAttributes(title: "Mori", identifier: "test.2"),
            TileAttributes(title: "Mori", detail: "exit to Desktop 5"),
            TileAttributes(title: "Mori", add: true), TileAttributes(title: "デスクトップ1"),
            TileAttributes(title: "フルスクリーンMori & Takiを選択", detail: "Mori"),
        ] {
            XCTAssertTrue(resolver.resolve(attr).apps.isEmpty)
        }
        XCTAssertEqual(resolver.resolve(TileAttributes(related: [2])).reason, .linkedWindow)
        XCTAssertNil(resolver.resolve(TileAttributes(related: [999])).app)
        XCTAssertEqual(resolver.resolve(TileAttributes(title: "test.2")).reason, .exactBundle)
        var sample = f.row()
        sample.tiles[1].match = resolver.resolve(TileAttributes(detail: "フルスクリーンMoriを選択"))
        sample.tiles[2].match = resolver.resolve(
            TileAttributes(title: "Mori", detail: "exit to full screen Mori"))
        sample.tiles[3].match = resolver.resolve(TileAttributes(title: "Sora"))
        XCTAssertEqual(sample.unknown, 1)
        XCTAssertEqual(Badge.plan(sample, on: f.screen).filter { $0.apps.first?.name == "Mori" }.count, 2)
    }

    func testT04CoordinatesAndReorder() throws {
        let display = Screen(id: 1, primary: CGRect(x: 10, y: 20, width: 1920, height: 1080), only: false)
        let left = CGRect(x: -1512, y: 45, width: 120, height: 60)
        let above = CGRect(x: 40, y: -980, width: 100, height: 90)
        XCTAssertEqual(display.convert(left), CGRect(x: -1502, y: 995, width: 120, height: 60))
        XCTAssertEqual(display.convert(above), CGRect(x: 50, y: 1990, width: 100, height: 90))
        for scale: CGFloat in [1, 2] {
            var scaled = display
            scaled.scale = scale
            XCTAssertEqual(scaled.layoutBounds(above).width, 100)
            let fractional = above.offsetBy(dx: 0.25, dy: 0.25)
            let aligned = scaled.layoutBounds(fractional)
            XCTAssertTrue(scaled.convert(fractional).contains(aligned))
            XCTAssertEqual(aligned.width, scale == 1 ? 99 : 99.5)
            XCTAssertEqual(aligned.minX, scale == 1 ? 51 : 50.5)
        }
        XCTAssertTrue(Badge.plan(f.row(), on: display).isEmpty)
        for id in [UInt32?.none, 2] {
            XCTAssertEqual(
                Sample.classify(f.row().tiles, screen: display, display: id, frame: nil).finding, .otherDisplay)
        }
        var sample = f.row()
        let first = Badge.plan(sample, on: f.screen)[0]
        let previous = sample.tiles[1].rect
        sample.tiles[1].rect = sample.tiles[4].rect
        sample.tiles[4].rect = previous
        sample.tiles.reverse()
        let moved = try XCTUnwrap(Badge.plan(sample, on: f.screen).first { $0.apps == first.apps })
        XCTAssertEqual(moved.placement.frame.midX, try XCTUnwrap(f.row().tiles[4].rect).midX, accuracy: 7)
        XCTAssertLessThan(moved.placement.frame.width, first.placement.frame.width)
        for rect in [
            left, above, CGRect(x: 10, y: 500, width: 160, height: 100),
            CGRect(x: 30, y: 3, width: 144, height: 20),
        ] {
            let row = [Tile(id: 1, rect: rect, match: Match(.exactName, first.apps.first))]
            let bad = Sample.classify(row, screen: display, display: 1, frame: nil)
            XCTAssertTrue(Badge.plan(bad, on: display).isEmpty)
        }
    }
}
