import Foundation

/// One spoken message: the words in order, with the time they were said.
struct MessageHistoryItem: Codable, Equatable, Identifiable, Sendable {
    struct Part: Codable, Equatable, Sendable {
        var slug: String
        var text: String
    }

    var id: UUID
    var spokenAt: Date
    var parts: [Part]

    var displayText: String {
        parts.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    init(id: UUID = UUID(), spokenAt: Date = Date(), parts: [Part]) {
        self.id = id
        self.spokenAt = spokenAt
        self.parts = parts
    }
}

enum MessageHistory {
    /// Cap so a cheap tablet does not keep years of rows.
    static let cap = 200

    enum Group: String, Equatable, Hashable {
        case today
        case yesterday
        case earlier

        var title: String {
            switch self {
            case .today: return "Today"
            case .yesterday: return "Yesterday"
            case .earlier: return "Earlier"
            }
        }
    }

    static func sanitized(_ items: [MessageHistoryItem]) -> [MessageHistoryItem] {
        var seen = Set<UUID>()
        var result: [MessageHistoryItem] = []
        for item in items.sorted(by: { $0.spokenAt > $1.spokenAt }) {
            guard !item.parts.isEmpty, seen.insert(item.id).inserted else { continue }
            result.append(item)
            if result.count == cap { break }
        }
        return result
    }

    static func group(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> Group {
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        return .earlier
    }

    static func grouped(
        _ items: [MessageHistoryItem],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [(group: Group, items: [MessageHistoryItem])] {
        var buckets: [Group: [MessageHistoryItem]] = [:]
        for item in sanitized(items) {
            buckets[group(for: item.spokenAt, now: now, calendar: calendar), default: []].append(item)
        }
        return [Group.today, .yesterday, .earlier].compactMap { group in
            guard let rows = buckets[group], !rows.isEmpty else { return nil }
            return (group, rows)
        }
    }

    /// Union by id, honouring deletes. `nil` means this side is not syncing history.
    static func merge(
        base: [MessageHistoryItem]?,
        local: [MessageHistoryItem]?,
        remote: [MessageHistoryItem]?
    ) -> [MessageHistoryItem]? {
        if local == nil && remote == nil { return base }
        if local == nil { return remote.map(sanitized) ?? base.map(sanitized) }
        if remote == nil { return sanitized(local ?? []) }
        let baseItems = base ?? []
        let localItems = local ?? []
        let remoteItems = remote ?? []
        var byID: [UUID: MessageHistoryItem] = [:]
        for item in baseItems + remoteItems + localItems {
            byID[item.id] = item
        }
        let baseSet = Set(baseItems.map(\.id))
        let localSet = Set(localItems.map(\.id))
        let remoteSet = Set(remoteItems.map(\.id))
        var keep: [MessageHistoryItem] = []
        for id in baseSet.union(localSet).union(remoteSet) {
            let present = (localSet.contains(id) != baseSet.contains(id)) ? localSet.contains(id) : remoteSet.contains(id)
            if present, let item = byID[id] { keep.append(item) }
        }
        return sanitized(keep)
    }
}
