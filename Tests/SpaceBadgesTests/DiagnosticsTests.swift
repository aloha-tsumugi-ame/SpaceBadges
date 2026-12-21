import XCTest

@testable import SpaceBadges

final class DiagnosticsTests: XCTestCase {
    func testAnonymousReportAndTimeout() throws {
        let f = Fixture()
        var sample = f.row()
        sample.tiles[1].match = Match(.exactName, AppIdentity(bundle: "private.bundle", name: "SecretWindow"))
        sample.tiles[3].match = Match(.split)
        let plans = Badge.plan(sample, on: f.screen)
        let hover = f.screen.convert(try XCTUnwrap(sample.tiles[1].rect))
        XCTAssertFalse(
            Diagnostic.offTiles(sample, pointer: CGPoint(x: hover.midX, y: hover.midY), screen: f.screen))
        XCTAssertTrue(Diagnostic.offTiles(sample, pointer: .zero, screen: f.screen))
        var diagnostic = Diagnostic(mode: .all, start: 1)
        diagnostic.record(
            sample, at: 2, offTiles: true, plans: plans, shown: [1], pool: 1, query: 0.04, command: 0.02)
        diagnostic.record(
            Sample(finding: .idle), at: 3, offTiles: true, plans: [], shown: [], pool: 1, query: 0.01,
            command: 0.002)
        diagnostic.record(
            sample, at: 31, offTiles: true, plans: plans, shown: [1], pool: 1, query: 0.04, command: 0.07)
        let report = diagnostic.report(now: 32)
        XCTAssertEqual(report.samples.count, 2)
        XCTAssertEqual(report.durationMS, 30000)
        XCTAssertEqual(report.showMedianMS, 20)
        XCTAssertEqual(report.hideMedianMS, 2)
        XCTAssertEqual(report.peakNoHoverApps, 10)
        XCTAssertEqual(report.samples[0].unknown, 1)
        XCTAssertEqual(report.samples[0].rows[2].suppression, .noIcon)
        let text = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        for word in ["SecretWindow", "private.bundle", "test.1", "Mori"] { XCTAssertFalse(text.contains(word)) }
    }

    func testDistinctUsesApplicationNotWindowCount() {
        let f = Fixture()
        var sample = f.row()
        for index in 1...11 { sample.tiles[index].match = Match(.exactName, f.apps[0].app) }
        XCTAssertEqual(Diagnostic.distinct(sample), 1)
        XCTAssertEqual(sample.matched.count, 11)
        sample.tiles[2].rect = nil
        XCTAssertFalse(Diagnostic.offTiles(sample, pointer: .zero, screen: f.screen))
    }

    func testLocalizedPatternMustMatchWholeField() {
        let labels = Labels(fullscreen: ["フルスクリーン%1$@を選択"])
        let resolver = Resolver(apps: Fixture().apps, labels: labels)
        let value = "フルスクリーンSoraを選択"
        XCTAssertEqual(resolver.resolve(TileAttributes(detail: value)).reason, .localizedFullscreen)
        for invalid in ["X" + value, value + "A", "Sora — title", "Sora & missing"] {
            XCTAssertEqual(resolver.resolve(TileAttributes(detail: invalid)).reason, .noMatch)
        }
    }
}

extension DiagnosticsTests {
    func testUnwritableReportFolderUsesPrivateFallback() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let blocked = root.appendingPathComponent("file")
        try Data().write(to: blocked)
        let fallback = root.appendingPathComponent("support")
        let report = Diagnostic(mode: .all, start: 0).report(now: 30)
        let saved = try Diagnostic.save(report, to: blocked, fallback: fallback)
        XCTAssertEqual(saved, fallback)
        let url = saved.appendingPathComponent("diagnosis-all.json")
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(Diagnostic.Report.self, from: data)
        XCTAssertEqual(decoded.durationMS, 30000)
        let primary = root.appendingPathComponent("primary")
        let normal = try Diagnostic.save(report, to: primary, fallback: fallback)
        XCTAssertEqual(normal, primary)
    }
}
