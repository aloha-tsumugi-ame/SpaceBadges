import XCTest

@testable import SpaceBadges

final class AccessHistoryTests: XCTestCase {
    func testDenialNeverReplacesTheLastAcceptedRequirement() {
        let old = Data([1])
        let new = Data([2])
        var history = AccessHistory(current: new, previous: old)
        var writes = [Data]()
        history.observe(trusted: false) { writes.append($0) }
        XCTAssertTrue(history.changed)
        XCTAssertEqual(history.previous, old)
        XCTAssertTrue(writes.isEmpty)
        history.observe(trusted: true) { writes.append($0) }
        XCTAssertFalse(history.changed)
        history.observe(trusted: true) { writes.append($0) }
        history.observe(trusted: false) { writes.append($0) }
        XCTAssertEqual(writes, [new])
        XCTAssertEqual(history.previous, new)
    }

    func testMissingOrSameRequirementDoesNotDiagnoseAChange() {
        let signature = Data([1])
        for current in [nil, signature] {
            for previous in [nil, signature] {
                var history = AccessHistory(current: current, previous: previous)
                XCTAssertFalse(history.changed)
                history.observe(trusted: false) { _ in XCTFail("unexpected write") }
                var writes = [Data]()
                history.observe(trusted: true) { writes.append($0) }
                XCTAssertEqual(writes, current != nil && previous == nil ? [signature] : [])
                XCTAssertFalse(history.changed)
            }
        }
    }
}
