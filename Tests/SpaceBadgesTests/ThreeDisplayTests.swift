import ApplicationServices
import XCTest

@testable import SpaceBadges

final class ThreeDisplayTests: XCTestCase {
    private let internalFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private var screens: [Screen] {
        [
            Screen(id: 1001, primary: internalFrame, only: false, scale: 2),
            Screen(
                id: 1002, primary: internalFrame, only: false,
                frame: CGRect(x: -1920, y: -98, width: 1920, height: 1080)),
            Screen(
                id: 1003, primary: internalFrame, only: false, scale: 2,
                frame: CGRect(x: 1512, y: 240, width: 1920, height: 1080)),
        ]
    }
    private let terminal = AppIdentity(bundle: "com.apple.Terminal", name: "ターミナル")
    private let teams = AppIdentity(bundle: "com.microsoft.teams2", name: "Microsoft Teams (work or school)")
    private var resolver: Resolver {
        Resolver(
            apps: [
                Candidate(pid: 11, app: terminal), Candidate(pid: 12, app: teams),
                Candidate(
                    pid: 13, app: AppIdentity(bundle: "fixture.stars", name: "星"),
                    bundleURL: URL(fileURLWithPath: "/test/Stars.app")),
            ], labels: Labels(fullscreen: ["全画面「%@」"], desktop: ["机%@"]))
    }

    private func button(_ index: Int, on display: Screen, error: AXError = .attributeUnsupported) -> [AnyObject]
    {
        let name = ["Terminal", "Teams", "Stars"][index]
        var point = CGPoint(x: display.axFrame.minX + 90 + CGFloat(index) * 192, y: display.axFrame.minY + 30)
        var size = CGSize(width: 155, height: 90)
        var status = error
        let fields: [String: AnyObject] = [
            kAXRoleAttribute: kAXButtonRole as NSString,
            kAXPositionAttribute: AXValueCreate(.cgPoint, &point)!,
            kAXSizeAttribute: AXValueCreate(.cgSize, &size)!,
            kAXTitleAttribute: name as NSString,
            kAXDescriptionAttribute: "全画面「\(name)」" as NSString,
            kAXWindowAttribute: AXValueCreate(.axError, &status)!,
        ]
        return TileSnapshot.keys.map { fields[$0] ?? NSNull() }
    }

    private func read(_ screen: Screen, failed: Set<Int> = []) -> Sample {
        // Opaque tokens only. No AX request, application launch or permission needed.
        let token = AXUIElementCreateApplication(getpid())
        var i = 0
        let probe = AXProbe(diagnostics: false, displays: 3)
        let row = probe.inspectRow(
            Array(repeating: token, count: 3), screen: screen, bounds: nil,
            resolver: resolver,
            capture: { _ in
                defer { i += 1 }
                return TileSnapshot(
                    batch: self.button(
                        i, on: screen,
                        error: failed.contains(i) ? .cannotComplete : .noValue))
            }, center: { _, _ in false })
        return row.sample
    }

    func testBulkReadDistinguishesMissingAttributesFromTimeout() {
        let screen = screens[0]
        XCTAssertNotNil(TileSnapshot(batch: button(0, on: screen)))
        XCTAssertNil(TileSnapshot(batch: button(0, on: screen, error: .cannotComplete)))
        XCTAssertNil(TileSnapshot(batch: Array(button(0, on: screen).dropFirst())))
        let row = read(screen, failed: [1])
        XCTAssertEqual(row.finding, .expanded)
        XCTAssertEqual(row.unknown, 1)
        XCTAssertEqual(row.matched.map(\.id), [1, 3])
        XCTAssertEqual(read(screen, failed: [0, 1, 2]).finding, .timeout)
    }

    func testThreeDisplaysKeepHealthyTilesAndPanelsThroughIntermittentLoss() throws {
        let monitors = screens
        let full = monitors.map { read($0) }
        let all = Survey(full).badges(on: monitors, settings: Appearance())
        XCTAssertEqual(all.count, 9)
        var slots = PanelSlots()
        slots.assign(Set(all.map(\.key)))
        let original = slots.active
        for pass in 0..<90 {
            let previous = slots.active
            let badScreen = pass % 3
            let badTile = (pass / 3) % 3
            let entireRow = pass % 10 == 0
            var rows = full
            rows[badScreen] = read(monitors[badScreen], failed: entireRow ? [0, 1, 2] : [badTile])
            if pass.isMultiple(of: 2) { rows.reverse() }
            let plans = Survey(rows).badges(on: monitors, settings: Appearance())
            XCTAssertEqual(plans.count, entireRow ? 6 : 8)
            slots.assign(Set(plans.map(\.key)))
            for badge in plans {
                let screen = try XCTUnwrap(monitors.first { $0.id == badge.display })
                XCTAssertTrue(screen.frame.contains(badge.placement.frame))
                XCTAssertEqual(badge.apps, [resolver.apps[badge.tile - 1].app])
                if screen.id != monitors[badScreen].id {
                    XCTAssertEqual(slots.active[badge.key], previous[badge.key])
                }
            }
            slots.assign(Set(all.map(\.key)))
            XCTAssertEqual(slots.count, 9)
            XCTAssertEqual(slots.active.count, 9)
            XCTAssertEqual(Set(slots.active.values).count, 9)
            // A recovered screen may reuse its own slots in any order.
            for display in monitors {
                let old = Set(original.filter { $0.key.display == display.id }.values)
                XCTAssertEqual(Set(slots.active.filter { $0.key.display == display.id }.values), old)
            }
        }
        slots.assign([])
        XCTAssertTrue(slots.active.isEmpty)
    }

    func testSlowFirstAndSecondStripsLeaveTimeForThird() {
        let end = AXProbe.budget(diagnostics: false, displays: 3)
        let first = AXProbe.stripDeadline(now: 0.02, end: end, remaining: 3)
        let second = AXProbe.stripDeadline(now: first, end: end, remaining: 2)
        let third = AXProbe.stripDeadline(now: second, end: end, remaining: 1)
        XCTAssertEqual(first - 0.02, 0.08, accuracy: 0.001)
        XCTAssertEqual(second - first, third - second, accuracy: 0.001)
        XCTAssertEqual(third, end, accuracy: 0.001)
        XCTAssertGreaterThan(AXProbe.stripDeadline(now: 0.04, end: end, remaining: 2) - 0.04, 0.08)
    }

    func testExactAliasesAndConflictsAcrossDisplays() {
        let r = resolver
        XCTAssertEqual(r.resolve(TileAttributes(title: "Terminal", detail: "全画面「ターミナル」")).app, terminal)
        XCTAssertEqual(r.resolve(TileAttributes(title: "Teams", detail: "全画面「Microsoft Teams」")).app, teams)
        XCTAssertEqual(
            r.resolve(TileAttributes(title: "Teams & Terminal", detail: "全画面「Microsoft Teamsとターミナル」")).apps,
            [teams, terminal])
        XCTAssertNil(r.resolve(TileAttributes(title: "Teams", related: [11])).app)
        XCTAssertNil(r.resolve(TileAttributes(title: "Teams", detail: "全画面「Terminal」")).app)
        for label in ["Terminal Helper", "Teams meeting", "xTerminal", "Team", "Teams & Missing"] {
            XCTAssertTrue(r.resolve(TileAttributes(title: label)).apps.isEmpty)
        }
        let window = FullScreenWindow(owner: terminal, title: "Project X")
        XCTAssertEqual(
            r.resolveWithWindows(
                TileAttributes(title: "Terminal — Project X"),
                windows: [window], complete: false
            ).app, terminal)
        let classic = Candidate(pid: 15, app: AppIdentity(bundle: "com.microsoft.teams", name: "Classic"))
        let collision = Resolver(apps: r.apps + [classic], labels: r.labels)
        XCTAssertEqual(collision.resolve(TileAttributes(title: "Teams")).reason, .ambiguous)
        XCTAssertTrue(collision.resolve(TileAttributes(title: "Terminal & Teams")).apps.isEmpty)
        let helper = Candidate(pid: 15, app: AppIdentity(bundle: "com.microsoft.teams.helper", name: "Helper"))
        XCTAssertNil(Resolver(apps: [helper], labels: r.labels).resolve(TileAttributes(title: "Teams")).app)
    }

    func testAnonymousMenuSummarySeparatesThreeScreens() {
        let monitors = screens
        let rows = monitors.map { read($0) }
        var report = Diagnostic(mode: .all, start: 0)
        for pass in 0..<2 {
            let survey =
                pass == 0
                ? Survey(rows)
                : Survey([
                    read(monitors[2], failed: [0, 1, 2]), read(monitors[1], failed: [0]), rows[0],
                ])
            let plans = survey.badges(on: monitors, settings: Appearance())
            report.record(
                survey, at: Double(pass + 1), offTiles: true, plans: plans,
                shown: Set(plans.map(\.key)), pool: 9, query: 0.04, command: 0.002)
        }
        let lines = report.report(now: 3).displaySummary
        XCTAssertEqual(lines.first, "同時に展開を検出　最大 3画面")
        XCTAssertEqual(lines.filter { $0.hasPrefix("画面") }.count, 3)
        XCTAssertTrue(lines.contains { $0.hasPrefix("画面2") && $0.hasSuffix("取得中断 1回") })
        XCTAssertTrue(lines.contains { $0.hasPrefix("画面3") && $0.hasSuffix("取得中断 1回") })
        XCTAssertTrue(lines.contains { $0.contains("未判定 最大1枚") })
        XCTAssertFalse(lines.joined().contains("Teams"))
        XCTAssertFalse(lines.joined().contains("1001"))
    }

    func testOnlyChangesToTheActualScreenLayoutInvalidateReads() {
        var reordered = [screens[0], screens[2], screens[1]]
        XCTAssertTrue(Screen.sameConfiguration(screens, reordered))
        reordered[2].scale = 2
        XCTAssertFalse(Screen.sameConfiguration(screens, reordered))
        XCTAssertFalse(Screen.sameConfiguration(screens, Array(screens.prefix(2))))
    }

    func testRepeatedLocalizedApplicationOnSeparateDisplaysNeedsWholeSet() {
        let keys = screens.map { TileKey(display: $0.id, tile: 1) }
        let windows = (1...3).map { FullScreenWindow(owner: terminal, title: "Tab \($0)") }
        var fields: [TileKey: TileAttributes] = [:]
        for (i, key) in keys.enumerated() {
            fields[key] = TileAttributes(title: "ターミナル", detail: "全画面「Terminal \(i + 1)」")
        }
        let matched = resolver.numberedGroups(fields, windows: windows)
        XCTAssertEqual(matched.count, 3)
        XCTAssertTrue(matched.values.allSatisfy { $0.app == terminal && $0.windowTitle == nil })
        fields[keys[2]] = nil
        XCTAssertTrue(resolver.numberedGroups(fields, windows: windows).isEmpty)
    }
}

extension ThreeDisplayTests {
    func testRecoverOnlyPersistentlyMissingPanelsOnOneDisplay() {
        var recovery = PanelRecovery()
        let keys = Set(screens.map { TileKey(display: $0.id, tile: 1) })
        let right = TileKey(display: screens[2].id, tile: 1)
        let others = keys.subtracting([right])
        XCTAssertNil(recovery.check(keys, now: 0) { XCTFail("Opening"); return [] })
        XCTAssertNil(recovery.check(keys, now: 0.2) { XCTFail("Opening"); return [] })
        XCTAssertEqual(recovery.check(keys, now: 0.4) { others }?.retry, [])
        XCTAssertNil(recovery.check(keys, now: 0.8) { nil })
        XCTAssertEqual(recovery.check(keys, now: 1.2) { others }?.retry, [])
        let check = recovery.check(keys, now: 1.6) { others }
        XCTAssertEqual(check?.retry, [right])
        XCTAssertEqual(recovery.check(keys, now: 2) { others }?.retry, [])
        XCTAssertEqual(recovery.check(others, now: 2.4) { others }?.missing, [])
        XCTAssertNil(recovery.check([], now: 2.8) { XCTFail("Closed"); return [] })

        var log = Diagnostic(mode: .all, start: 0)
        log.record(Survey(screens.map { read($0) }), at: 1.6, offTiles: true, plans: [], shown: keys,
            pool: 3, query: 0, command: 0, panelCheck: check)
        let report = log.report(now: 2)
        XCTAssertEqual(report.samples.first?.displays.map(\.missingPanels), [0, 0, 1])
        XCTAssertEqual(report.samples.first?.displays.map(\.recreatedPanels), [0, 0, 1])
    }
}
