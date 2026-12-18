import XCTest

@testable import SpaceBadges

final class AppearanceTests: XCTestCase {
    let f = Fixture()
    func testSettingsRoundTripResetAndMalformedData() throws {
        let suite = "local.spacebadges.tests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        XCTAssertFalse(Appearance.load(from: store).titles)
        let custom = Appearance(content: .name, size: .large, background: .solid, titles: true)
        custom.save(to: store)
        XCTAssertEqual(Appearance.load(from: store), custom)
        Appearance().save(to: store)
        XCTAssertNil(store.object(forKey: Appearance.key))
        store.set(Data([0xff]), forKey: Appearance.key)
        XCTAssertEqual(Appearance.load(from: store), Appearance())
    }

    func testEveryStyleForFullScreenAndSplit() throws {
        let tile = CGRect(x: -600, y: 1500, width: 190, height: 125)
        for split in [false, true] {
            for mode in Appearance.Content.allCases {
                var sizes = [CGFloat]()
                for size in Appearance.Size.allCases {
                    for bg in Appearance.Background.allCases {
                        let style = Appearance(content: mode, size: size, background: bg, titles: true)
                        let layout = try XCTUnwrap(
                            Placement.make(in: tile, neighbors: [], split: split, settings: style, title: true))
                        XCTAssertEqual(layout.hasIcon, mode != .name)
                        XCTAssertEqual(layout.hasText, mode != .icon)
                        XCTAssertEqual(layout.hasTitle, !split && mode != .icon)
                        XCTAssertTrue(tile.insetBy(dx: 5, dy: 5).contains(layout.frame))
                        XCTAssertFalse(
                            layout.frame.intersects(
                                CGRect(x: tile.minX, y: tile.maxY - 20, width: 20, height: 20)))
                        if bg == .standard { sizes.append(layout.hasIcon ? layout.iconSide : size.font) }
                    }
                }
                XCTAssertTrue(sizes[0] < sizes[1] && sizes[1] < sizes[2])
            }
        }
        XCTAssertNil(
            Placement.make(
                in: CGRect(x: 0, y: 0, width: 55, height: 62), neighbors: [],
                settings: Appearance(content: .name)))
    }

    func testOptInUniqueTitleOnlyOnDuplicatesAndNeverInReport() throws {
        let app = f.apps[0].app
        let resolver = Resolver(apps: f.apps, labels: Labels())
        let text = "CONFIDENTIAL\n" + String(repeating: "a", count: 50)
        let window = FullScreenWindow(owner: app, title: text)
        let field = TileAttributes(title: text)
        XCTAssertNil(resolver.resolveWithWindows(field, windows: [window]).windowTitle)
        XCTAssertNil(resolver.resolveWithWindows(field, windows: [window, window], titles: true).windowTitle)
        let match = resolver.resolveWithWindows(field, windows: [window], titles: true)
        var sample = f.row()
        sample.tiles[1].match = match
        let style = Appearance(titles: true)
        XCTAssertNil(Badge.plan(sample, on: f.screen, settings: style).first?.title)
        sample.tiles[2].match = Match(.exactName, app)
        XCTAssertNil(Badge.plan(sample, on: f.screen).first?.title)
        let plans = Badge.plan(sample, on: f.screen, settings: style)
        let title = try XCTUnwrap(plans.first?.title)
        XCTAssertTrue(title.hasPrefix("CONFIDENTIAL "))
        XCTAssertTrue(title.hasSuffix("…"))
        XCTAssertEqual(title.count, 36)
        XCTAssertNil(plans[1].title)
        var d = Diagnostic(mode: .all, start: 0)
        d.record(sample, at: 1, offTiles: true, plans: plans, shown: [1], pool: 1, query: 0.01, command: 0.01)
        XCTAssertFalse(
            String(decoding: try JSONEncoder().encode(d.report(now: 2)), as: UTF8.self).contains("CONFIDENTIAL")
        )
    }
    func testNumberedGroupsRequireCompleteEvidence() {
        let owner = f.apps[0].app
        let r = Resolver(apps: f.apps, labels: Labels(fullscreen: ["全画面%@"]))
        let frames = [
            FullScreenWindow(owner: owner, title: "first"), FullScreenWindow(owner: owner, title: "second"),
        ]
        let a = TileKey(display: 11, tile: 1)
        let b = TileKey(display: 12, tile: 1)
        var fields = [
            a: TileAttributes(title: "Sora 2", detail: "全画面Sora 2"),
            b: TileAttributes(title: "Sora 1", detail: "全画面Sora 1"),
        ]
        let result = r.numberedGroups(fields, windows: frames)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[a]?.app, owner)
        XCTAssertNil(result[b]?.windowTitle)
        XCTAssertTrue(r.numberedGroups(fields, windows: [frames[0]]).isEmpty)
        for invalid in [
            TileAttributes(title: "Sora 1"), TileAttributes(title: "Sora 1", detail: "全画面Sora 1", related: [2]),
            fields[a]!, TileAttributes(title: "Sora と Mori", detail: "全画面Sora 1"),
        ] {
            fields[b] = invalid
            XCTAssertTrue(r.numberedGroups(fields, windows: frames).isEmpty)
        }
    }
}
