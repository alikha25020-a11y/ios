import Foundation

/// A keypad match for a typed digit sequence: by phone number or by T9 letters (Latin and Persian).
public struct T9Match: Equatable, Hashable, Sendable, Identifiable {
    public let contactId: Int64
    public let name: String
    public let number: String
    public let label: String?
    public let matchedByName: Bool

    public init(contactId: Int64, name: String, number: String, label: String? = nil, matchedByName: Bool) {
        self.contactId = contactId
        self.name = name
        self.number = number
        self.label = label
        self.matchedByName = matchedByName
    }

    public var id: String { "\(contactId)|\(number)" }
}

/// Latin and Persian T9 letter mapping and pure keypad search.
/// Persian keypad layout:
/// 2 ابپتث, 3 جچحخ, 4 دذرزژ, 5 سشصض, 6 طظعغ, 7 فقکگ, 8 لمن, 9 وهی
public enum T9 {
    /// Maps one folded Unicode scalar to its keypad digit (`"0"..."9"`), or `nil` for non-dialable characters.
    public static func digit(for scalar: Unicode.Scalar) -> Character? {
        switch scalar.value {
        // ASCII digits
        case 0x0030...0x0039: return Character(scalar)
        // Persian digits ۰-۹
        case 0x06F0...0x06F9: return Unicode.Scalar(scalar.value - 0x06F0 + 0x0030).map(Character.init)
        // Arabic-Indic digits ٠-٩
        case 0x0660...0x0669: return Unicode.Scalar(scalar.value - 0x0660 + 0x0030).map(Character.init)

        // Latin (lowercase, folded) + Turkish dotless ı
        case 0x0061, 0x0062, 0x0063: return "2"                             // a b c
        case 0x0064, 0x0065, 0x0066: return "3"                             // d e f
        case 0x0067, 0x0068, 0x0069, 0x0131: return "4"                     // g h i ı
        case 0x006A, 0x006B, 0x006C: return "5"                             // j k l
        case 0x006D, 0x006E, 0x006F: return "6"                             // m n o
        case 0x0070, 0x0071, 0x0072, 0x0073: return "7"                     // p q r s
        case 0x0074, 0x0075, 0x0076: return "8"                             // t u v
        case 0x0077, 0x0078, 0x0079, 0x007A: return "9"                     // w x y z

        // Persian + Arabic letter variants
        case 0x0627, 0x0622, 0x0623, 0x0625, 0x0671, 0x0628, 0x067E, 0x062A, 0x062B: return "2" // ا آ أ إ ٱ ب پ ت ث
        case 0x062C, 0x0686, 0x062D, 0x062E: return "3"                                         // ج چ ح خ
        case 0x062F, 0x0630, 0x0631, 0x0632, 0x0698: return "4"                                 // د ذ ر ز ژ
        case 0x0633, 0x0634, 0x0635, 0x0636: return "5"                                         // س ش ص ض
        case 0x0637, 0x0638, 0x0639, 0x063A: return "6"                                         // ط ظ ع غ
        case 0x0641, 0x0642, 0x06A9, 0x0643, 0x06AF: return "7"                                 // ف ق ک ك گ
        case 0x0644, 0x0645, 0x0646: return "8"                                                 // ل م ن
        case 0x0648, 0x0624, 0x0647, 0x0629, 0x06C1, 0x06CC, 0x064A, 0x0649, 0x0626: return "9" // و ؤ ه ة ہ ی ي ى ئ
        default: return nil
        }
    }

    /// Converts a string into its contiguous T9 digit sequence (spaces and ZWNJ skipped).
    public static func digits(for text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        out.reserveCapacity(folded.count)
        for s in folded.unicodeScalars {
            if let d = digit(for: s) { out.append(d) }
        }
        return out
    }

    /// T9 digit sequences for each word in `text` (splitting on spaces / punctuation, plus ZWNJ sub-parts).
    public static func wordDigits(for text: String) -> [String] {
        var words: [String] = []
        let parts = text.split { ch in ch.isWhitespace || ch == "-" || ch == "_" || ch == "/" || ch == "." }
        for part in parts {
            let full = digits(for: String(part))
            if !full.isEmpty { words.append(full) }
            if part.contains("\u{200C}") {
                for sub in part.split(separator: "\u{200C}") {
                    let subDigits = digits(for: String(sub))
                    if !subDigits.isEmpty && subDigits != full { words.append(subDigits) }
                }
            }
        }
        return words
    }

    /// Convenience one-shot search (for small lists or tests); for repeated typing use ``T9Index``.
    public static func search(_ query: String, in contacts: [Contact], limit: Int = 3) -> [T9Match] {
        T9Index(contacts: contacts).search(query, limit: limit)
    }
}

/// Precomputed contact index for fast, off-main-thread keypad matching across thousands of contacts.
public struct T9Index: Sendable {
    private struct PhoneEntry: Sendable {
        let number: String
        let label: String?
        let raw: String
        let digits: String
        let core: String
        let matchKey: String
    }

    private struct ContactEntry: Sendable {
        let id: Int64
        let name: String
        let sortName: String
        let starred: Bool
        let t9Full: String
        let t9Words: [String]
        let phones: [PhoneEntry]
    }

    private let entries: [ContactEntry]

    public var count: Int { entries.count }

    public init(contacts: [Contact] = []) {
        var built: [ContactEntry] = []
        built.reserveCapacity(contacts.count)
        for c in contacts where !c.phones.isEmpty {
            let phones: [PhoneEntry] = c.phones.compactMap { p in
                let raw = p.n.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { return nil }
                let d = PhoneNumber.digits(raw).filter(\.isNumber)
                let label: String? = {
                    if let custom = p.label?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty { return custom }
                    return p.type.isEmpty ? nil : p.type
                }()
                return PhoneEntry(
                    number: p.n,
                    label: label,
                    raw: raw,
                    digits: d,
                    core: SearchText.numberCore(raw),
                    matchKey: PhoneNumber.matchKey(raw)
                )
            }
            guard !phones.isEmpty else { continue }
            built.append(ContactEntry(
                id: c.id,
                name: c.name,
                sortName: c.name.lowercased(),
                starred: c.starred,
                t9Full: T9.digits(for: c.name),
                t9Words: T9.wordDigits(for: c.name),
                phones: phones
            ))
        }
        self.entries = built
    }

    /// Returns up to `limit` best-matching contacts for `query`, ranked by exactness, prefix match, starred, and name.
    public func search(_ query: String, limit: Int = 3) -> [T9Match] {
        guard limit > 0 else { return [] }
        let trimmed = OTPExtractor.normalizeDigits(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let hasStarOrHash = trimmed.contains("*") || trimmed.contains("#")
        let qDigits = trimmed.filter(\.isNumber)
        if !hasStarOrHash && qDigits.isEmpty { return [] }

        let allowName = !hasStarOrHash && !trimmed.hasPrefix("+")
        let qCore = SearchText.numberCore(qDigits)
        let useCore = qCore.count >= 2
        let qMatchKey = qDigits.count >= 7 ? String(qDigits.suffix(9)) : ""

        struct Candidate {
            let rank: Int
            let starred: Bool
            let sortName: String
            let match: T9Match
        }

        func isBetter(_ a: Candidate, than b: Candidate) -> Bool {
            if a.rank != b.rank { return a.rank < b.rank }
            if a.starred != b.starred { return a.starred }
            if a.sortName != b.sortName { return a.sortName < b.sortName }
            return a.match.contactId < b.match.contactId
        }

        var top: [Candidate] = []
        top.reserveCapacity(limit + 1)

        func consider(_ candidate: Candidate) {
            if top.count == limit, let worst = top.last, !isBetter(candidate, than: worst) { return }
            if top.contains(where: { $0.match.id == candidate.match.id }) { return }
            var idx = top.count
            while idx > 0 && isBetter(candidate, than: top[idx - 1]) { idx -= 1 }
            top.insert(candidate, at: idx)
            if top.count > limit { top.removeLast() }
        }

        for entry in entries {
            var bestPhoneRank = Int.max
            var bestPhone: PhoneEntry?

            for p in entry.phones {
                let r: Int
                if hasStarOrHash {
                    if p.raw == trimmed { r = 0 }
                    else if p.raw.hasPrefix(trimmed) { r = 1 }
                    else if p.raw.contains(trimmed) { r = 4 }
                    else { continue }
                } else {
                    if (!qMatchKey.isEmpty && p.matchKey == qMatchKey) || p.digits == qDigits {
                        r = 0
                    } else if p.digits.hasPrefix(qDigits) || (useCore && p.core.hasPrefix(qCore)) {
                        r = 1
                    } else if p.digits.contains(qDigits) || (useCore && p.core.contains(qCore)) {
                        r = 4
                    } else {
                        continue
                    }
                }
                if r < bestPhoneRank {
                    bestPhoneRank = r
                    bestPhone = p
                }
            }

            var nameRank = Int.max
            if allowName {
                if entry.t9Full.hasPrefix(qDigits) {
                    nameRank = 2
                } else if entry.t9Words.contains(where: { $0.hasPrefix(qDigits) }) {
                    nameRank = 3
                }
            }

            if bestPhoneRank <= nameRank, let phone = bestPhone, bestPhoneRank < Int.max {
                consider(Candidate(
                    rank: bestPhoneRank,
                    starred: entry.starred,
                    sortName: entry.sortName,
                    match: T9Match(contactId: entry.id, name: entry.name, number: phone.number, label: phone.label, matchedByName: false)
                ))
            } else if nameRank < Int.max, let first = entry.phones.first {
                consider(Candidate(
                    rank: nameRank,
                    starred: entry.starred,
                    sortName: entry.sortName,
                    match: T9Match(contactId: entry.id, name: entry.name, number: first.number, label: first.label, matchedByName: true)
                ))
            }
        }

        return top.map(\.match)
    }
}
