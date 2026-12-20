import XCTest
@testable import TetherCore

final class RecentGroupsTests: XCTestCase {
    private func call(_ id: Int64, _ num: String, date: Int64, type: Int = 1, dur: Int = 30, sub: Int? = 3, name: String? = nil) -> CallEntry {
        CallEntry(id: id, num: num, name: name, date: date, dur: dur, type: type, sub: sub)
    }

    func testOrdersNewestFirstAndGroupsConsecutiveSameKind() {
        let entries = [
            call(1, "+15550101", date: 100, type: 1),
            call(2, "+15550101", date: 200, type: 2),   // outgoing + incoming: both non-missed -> grouped
            call(3, "+15550101", date: 300, type: 3),   // missed: different kind -> separate
            call(4, "+15550101", date: 400, type: 3),   // missed consecutive -> grouped with 3
            call(5, "+15550102", date: 250, type: 1),   // sits between 200 and 300
        ]
        let groups = RecentGroups.group(entries)
        XCTAssertEqual(groups.map(\.id), [4, 5, 2])
        XCTAssertEqual(groups[0].ids, [4, 3])
        XCTAssertTrue(groups[0].isMissed)
        XCTAssertEqual(groups[1].ids, [5])
        XCTAssertEqual(groups[2].ids, [2, 1])
        XCTAssertFalse(groups[2].isMissed)
        XCTAssertTrue(groups[2].isOutgoing)
    }

    func testUnknownNumbersAndDifferentFormatsGroup() {
        let entries = [
            call(1, "+98 912 345 6789", date: 100, type: 2),
            call(2, "09123456789", date: 200, type: 1),
            call(3, "+10000000001", date: 300, type: 2),
            call(4, "+10000000002", date: 400, type: 2),
        ]
        let groups = RecentGroups.group(entries)
        XCTAssertEqual(groups.count, 3)
        XCTAssertEqual(groups[0].ids, [4])
        XCTAssertEqual(groups[1].ids, [3])
        XCTAssertEqual(groups[2].ids, [2, 1])
    }

    func testHiddenNumbersNeverGroup() {
        let entries = [
            call(1, "", date: 100, type: 3),
            call(2, "", date: 200, type: 3),
            call(3, "-1", date: 300, type: 3),
            call(4, "-1", date: 400, type: 3),
            call(5, "   ", date: 500, type: 1),
            call(6, "Private", date: 600, type: 1),
        ]
        let groups = RecentGroups.group(entries)
        XCTAssertEqual(groups.count, 6)
        XCTAssertTrue(groups.allSatisfy { $0.count == 1 })
    }

    func testDifferentSimsStaySeparate() {
        let entries = [
            call(1, "+15550101", date: 100, type: 1, sub: 3),
            call(2, "+15550101", date: 200, type: 1, sub: 3),
            call(3, "+15550101", date: 300, type: 1, sub: 2),
            call(4, "+15550101", date: 400, type: 1, sub: nil),
        ]
        let groups = RecentGroups.group(entries)
        XCTAssertEqual(groups.count, 3)
        XCTAssertEqual(groups[0].ids, [4])
        XCTAssertEqual(groups[1].ids, [3])
        XCTAssertEqual(groups[2].ids, [2, 1])
    }

    func testMissedOnlyFilterAndLimits() {
        let entries = [
            call(1, "+15550101", date: 100, type: 3),
            call(2, "+15550102", date: 200, type: 1),   // non-missed between two missed calls from same number
            call(3, "+15550101", date: 300, type: 5),   // rejected counts as missed kind
            call(4, "+15550103", date: 400, type: 3),
        ]
        let missed = RecentGroups.group(entries, missedOnly: true)
        XCTAssertEqual(missed.count, 2)
        XCTAssertEqual(missed[0].ids, [4])
        XCTAssertEqual(missed[1].ids, [3, 1])

        // Limit caps number of groups while keeping the last group intact
        let many = (1...20).map { i in call(Int64(i), "+1555010\(i / 2)", date: Int64(i * 10), type: 1) }
        let limited = RecentGroups.group(many, limit: 3)
        XCTAssertEqual(limited.count, 3)
        XCTAssertEqual(RecentGroups.group(many, limit: 0), [])
    }

    func testUssdCodeDistinctFromDigits() {
        let entries = [
            call(1, "*140#", date: 100, type: 2),
            call(2, "140", date: 200, type: 2),
            call(3, "*140#", date: 300, type: 2),
        ]
        let groups = RecentGroups.group(entries)
        XCTAssertEqual(groups.count, 3)
    }
}
