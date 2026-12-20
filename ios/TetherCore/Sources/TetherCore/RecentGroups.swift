import Foundation

/// A consecutive run of calls with the same number, SIM and kind (missed or not), newest first.
public struct RecentGroup: Equatable, Hashable, Sendable, Identifiable {
    public let latest: CallEntry
    public let entries: [CallEntry]

    public init(latest: CallEntry, rest: [CallEntry] = []) {
        self.latest = latest
        self.entries = [latest] + rest
    }

    public var id: Int64 { latest.id }
    public var count: Int { entries.count }
    public var num: String { latest.num }
    public var name: String? { entries.compactMap(\.name).first(where: { !$0.isEmpty }) }
    public var date: Int64 { latest.date }
    public var sub: Int? { latest.sub }
    public var isMissed: Bool { RecentGroups.isMissed(latest.type) }
    public var isOutgoing: Bool { latest.type == 2 }
    public var ids: [Int64] { entries.map(\.id) }
}

/// Groups consecutive call-log entries the way iOS Phone does: same number, same SIM, and same kind (missed or not).
/// Hidden / private numbers never group with each other.
public enum RecentGroups {
    /// Missed (3) and declined / rejected (5) count as the missed kind.
    public static func isMissed(_ type: Int) -> Bool { type == 3 || type == 5 }

    /// Normalised key for grouping two calls as the same number, or `nil` for hidden / unknown caller IDs.
    public static func groupingKey(for number: String) -> String? {
        let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Android CallLog stores hidden / private / payphone presentation as negative integers ("-1", "-2", "-3").
        if trimmed.hasPrefix("-"), trimmed.dropFirst().allSatisfy(\.isNumber) { return nil }
        if trimmed.contains("*") || trimmed.contains("#") { return trimmed }
        let key = PhoneNumber.matchKey(trimmed)
        return key.isEmpty ? nil : key
    }

    /// Groups `entries` newest first, optionally keeping only missed calls, up to `limit` groups.
    public static func group(_ entries: [CallEntry], missedOnly: Bool = false, limit: Int = 500) -> [RecentGroup] {
        guard limit > 0 else { return [] }
        let filtered = missedOnly ? entries.filter { isMissed($0.type) } : entries
        let sorted = filtered.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id > rhs.id
        }
        var groups: [RecentGroup] = []
        groups.reserveCapacity(min(sorted.count, limit))

        var currentLatest: CallEntry?
        var currentRest: [CallEntry] = []
        var currentKey: String?
        var currentMissed = false
        var currentSub: Int?

        for entry in sorted {
            let key = groupingKey(for: entry.num)
            let missed = isMissed(entry.type)
            if let _ = currentLatest,
               let k = key, let ck = currentKey, k == ck,
               missed == currentMissed,
               entry.sub == currentSub {
                currentRest.append(entry)
            } else {
                if let latest = currentLatest {
                    groups.append(RecentGroup(latest: latest, rest: currentRest))
                    if groups.count >= limit {
                        currentLatest = nil
                        break
                    }
                }
                currentLatest = entry
                currentRest = []
                currentKey = key
                currentMissed = missed
                currentSub = entry.sub
            }
        }
        if let latest = currentLatest, groups.count < limit {
            groups.append(RecentGroup(latest: latest, rest: currentRest))
        }
        return groups
    }
}
