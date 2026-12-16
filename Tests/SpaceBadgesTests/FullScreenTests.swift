import XCTest

@testable import SpaceBadges

final class FullScreenTests: XCTestCase {
    let a = AppIdentity(bundle: "fixture.a", name: "Badge A")
    let b = AppIdentity(bundle: "fixture.b", name: "Badge B")
    var resolver: Resolver {
        Resolver(
            apps: [Candidate(pid: 1, app: a), Candidate(pid: 2, app: b)],
            labels: Labels(fullscreen: ["フルスクリーン%@を解除"], desktop: ["終了して%@に戻る"]))
    }

    func testTwoFullScreenTitlesAndExactEnvelope() {
        let windows = [FullScreenWindow(owner: a, title: "作業1"), FullScreenWindow(owner: a, title: "作業2")]
        for text in ["作業1", "フルスクリーン作業2を解除", "Badge A — 作業2", "作業1 - Badge A"] {
            let match = resolver.resolveWithWindows(TileAttributes(title: text), windows: windows)
            XCTAssertEqual(match.reason, .fullWindowTitle)
            XCTAssertEqual(match.app, a)
        }
        let both = TileAttributes(title: "Badge A", detail: "フルスクリーン作業2を解除")
        XCTAssertEqual(resolver.resolveWithWindows(both, windows: windows).app, a)
    }

    func testRejectAmbiguousPartialSplitAndContradictoryTitles() {
        let windows = [
            FullScreenWindow(owner: a, title: "同じ名前"), FullScreenWindow(owner: b, title: "同じ名前"),
            FullScreenWindow(owner: a, title: "作業1"), FullScreenWindow(owner: b, title: "Badge AとBadge B"),
        ]
        for attr in [
            TileAttributes(title: "同じ名前"), TileAttributes(title: "作業"),
            TileAttributes(title: "Badge AとBadge B", multiple: true, tooManyWindows: true),
            TileAttributes(title: "作業1", detail: "終了してデスクトップに戻る"),
            TileAttributes(title: "作業1", related: [2]), TileAttributes(title: "作業1", identifier: "fixture.b"),
            TileAttributes(title: "作業1", multiple: true), TileAttributes(title: "作業1", add: true),
            TileAttributes(title: "作業1", detail: "Badge B"),
        ] {
            XCTAssertTrue(resolver.resolveWithWindows(attr, windows: windows).apps.isEmpty)
        }
    }

    func testPartialCatalogRequiresIndependentOwnerEvidence() {
        let window = FullScreenWindow(owner: a, title: "作業1")
        for attr in [
            TileAttributes(title: "Badge A — 作業1"),
            TileAttributes(title: "作業1", detail: "フルスクリーンBadge Aを解除"),
            TileAttributes(title: "作業1", related: [1]),
        ] {
            XCTAssertEqual(resolver.resolveWithWindows(attr, windows: [window], complete: false).apps, [a])
        }
        for attr in [
            TileAttributes(title: "作業1"),
            TileAttributes(title: "Badge A — 作業"),
            TileAttributes(title: "Badge A — 作業1", related: [2]),
            TileAttributes(title: "Badge A — 作業1", multiple: true),
            TileAttributes(title: "作業1", identifier: "fixture.b"),
        ] {
            XCTAssertTrue(resolver.resolveWithWindows(attr, windows: [window], complete: false).apps.isEmpty)
        }
        let duplicate = FullScreenWindow(owner: b, title: "Badge A — 作業1")
        XCTAssertTrue(
            resolver.resolveWithWindows(
                TileAttributes(title: "Badge A — 作業1"), windows: [window, duplicate], complete: false
            ).apps.isEmpty)
        let c = Candidate(pid: 3, app: AppIdentity(bundle: "fixture.c", name: a.name))
        let ambiguous = Resolver(apps: resolver.apps + [c], labels: resolver.labels)
        XCTAssertTrue(
            ambiguous.resolveWithWindows(
                TileAttributes(title: "Badge A — 作業1"), windows: [window], complete: false
            ).apps.isEmpty)
    }
}
