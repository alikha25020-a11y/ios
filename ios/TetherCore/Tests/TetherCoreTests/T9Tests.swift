import XCTest
@testable import TetherCore

final class T9Tests: XCTestCase {
    private func contact(_ id: Int64, _ name: String, _ numbers: String..., starred: Bool = false) -> Contact {
        Contact(id: id, name: name, phones: numbers.map { Phone(n: $0) }, starred: starred)
    }

    func testLatinT9MappingAndMatching() {
        XCTAssertEqual(T9.digits(for: "Sara Ahmadi"), "7272246234")
        XCTAssertEqual(T9.digits(for: "Çağrı Şimşek"), "22474746735") // Turkish diacritics + dotless ı

        let contacts = [
            contact(1, "Sara Ahmadi", "+15550101"),
            contact(2, "Daniel Brooks", "+15550102"),
            contact(3, "Nima", "+15550103"),
        ]
        let index = T9Index(contacts: contacts)

        // First name prefix: "7272" = SARA
        XCTAssertEqual(index.search("7272").map(\.contactId), [1])
        // Last name word prefix: "246" = AHM
        XCTAssertEqual(index.search("246").map(\.contactId), [1])
        // "2766" = BROO
        XCTAssertEqual(index.search("2766").map(\.contactId), [2])
        // "6462" = NIMA
        XCTAssertEqual(index.search("6462").map(\.contactId), [3])
    }

    func testPersianKeypadMapping() {
        // 2 ابپتث, 3 جچحخ, 4 دذرزژ, 5 سشصض, 6 طظعغ, 7 فقکگ, 8 لمن, 9 وهی
        XCTAssertEqual(T9.digits(for: "ابپتث"), "22222")
        XCTAssertEqual(T9.digits(for: "جچحخ"), "3333")
        XCTAssertEqual(T9.digits(for: "دذرزژ"), "44444")
        XCTAssertEqual(T9.digits(for: "سشصض"), "5555")
        XCTAssertEqual(T9.digits(for: "طظعغ"), "6666")
        XCTAssertEqual(T9.digits(for: "فقکگ"), "7777")
        XCTAssertEqual(T9.digits(for: "لمن"), "888")
        XCTAssertEqual(T9.digits(for: "وهی"), "999")
        // Arabic variants + Alef with madda + ZWNJ
        XCTAssertEqual(T9.digits(for: "آریا"), "2492")
        XCTAssertEqual(T9.digits(for: "مي‌ثم"), "8928")
        XCTAssertEqual(T9.digits(for: "كریم"), "7498")

        let contacts = [
            contact(1, "سارا احمدی", "09123456789"),
            contact(2, "امیر‌علی رضایی", "+989121112222"),
            contact(3, "پریسا کریمی", "09351112233"),
        ]
        let index = T9Index(contacts: contacts)

        // "سارا" -> 5 2 4 2
        XCTAssertEqual(index.search("5242").map(\.contactId), [1])
        // "احمدی" -> 2 3 8 4 9
        XCTAssertEqual(index.search("23849").map(\.contactId), [1])
        // "علی" after ZWNJ -> 6 8 9
        XCTAssertEqual(index.search("689").map(\.contactId), [2])
        // "کریمی" -> 7 4 9 8 9
        XCTAssertEqual(index.search("74989").map(\.contactId), [3])
    }

    func testNumberMatchingAndNotation() {
        let contacts = [
            contact(1, "Sara", "+98 912 345 6789"),
            contact(2, "Daniel", "+1 (555) 010-0102"),
            contact(3, "Carrier", "*140#"),
        ]
        let index = T9Index(contacts: contacts)

        // National prefix matches international stored number
        XCTAssertEqual(index.search("0912345").map(\.contactId), [1])
        // Substring digits
        XCTAssertEqual(index.search("0102").map(\.contactId), [2])
        // Plus prefix matches numbers only, not T9 names
        XCTAssertTrue(index.search("+7272").isEmpty)
        XCTAssertEqual(index.search("+98912").map(\.contactId), [1])
        // USSD / star code
        XCTAssertEqual(index.search("*140").map(\.contactId), [3])
        // Empty
        XCTAssertTrue(index.search("").isEmpty)
    }

    func testLimitAndRanking() {
        let contacts = [
            contact(1, "Bob", "+15550001"),
            contact(2, "Amy", "+15550002", starred: true),
            contact(3, "Carl", "+15550003"),
            contact(4, "Ben", "+15550004"),
            contact(5, "Exact", "2"),
        ]
        let index = T9Index(contacts: contacts)
        let matches = index.search("2", limit: 3)
        XCTAssertEqual(matches.count, 3)
        XCTAssertEqual(matches[0].contactId, 5, "exact number beats T9 name")
        XCTAssertEqual(matches[1].contactId, 2, "starred contact wins tie-breaker")
    }

    func testLargeContactListCompletesQuickly() {
        let contacts = (0..<5000).map { i in
            Contact(id: Int64(i), name: i == 4321 ? "Zebra Target" : "Person \(i)",
                    phones: [Phone(n: String(format: "+1555%07d", i))])
        }
        let index = T9Index(contacts: contacts)
        let matches = index.search("93272", limit: 3) // ZEBRA
        XCTAssertEqual(matches.map(\.contactId), [4321])
        let byNum = index.search("004321", limit: 3)
        XCTAssertEqual(byNum.map(\.contactId), [4321])
    }
}
