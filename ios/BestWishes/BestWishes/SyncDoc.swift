import Foundation

/// One profile's syncable state: the imported board (optional), the caregiver overlays, and
/// content hashes of caregiver photos. Wire format `bestwishes.sync/v1` (see docs/SYNC.md).
nonisolated struct SyncDoc: Codable, Equatable, Sendable {
    static let format = "bestwishes.sync/v1"

    var format: String = SyncDoc.format
    var board: JSONValue?
    var overlays = Overlays()
    /// Cache slug → sha256 of the caregiver photo (PNG bytes).
    var images: [String: String] = [:]
    /// Spoken messages, only when this profile has turned on history sync. Nil means
    /// this side is not sending or replacing history.
    var history: [MessageHistoryItem]? = nil

    enum CodingKeys: String, CodingKey {
        case format, board, overlays, images, history
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? SyncDoc.format
        board = try c.decodeIfPresent(JSONValue.self, forKey: .board)
        overlays = try c.decodeIfPresent(Overlays.self, forKey: .overlays) ?? Overlays()
        images = try c.decodeIfPresent([String: String].self, forKey: .images) ?? [:]
        history = try c.decodeIfPresent([MessageHistoryItem].self, forKey: .history)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(format, forKey: .format)
        try c.encode(board, forKey: .board)
        try c.encode(overlays, forKey: .overlays)
        try c.encode(images, forKey: .images)
        try c.encodeIfPresent(history, forKey: .history)
    }

    struct Overlays: Codable, Equatable, Sendable {
        var hidden: [String] = []
        var comingSoon: [String] = []
        var order: [String: [String]] = [:]
        var labels: [String: String] = [:]
        var positions: [String: [String: GridCoord]] = [:]
        var speak: [String: String] = [:]
        var styles: [String: CellStyle] = [:]
        var followUps: [String: ButtonFollowUp] = [:]
        /// slug → sha256 of the on-device recording (voice.m4a). Missing on old docs.
        var recordings: [String: String] = [:]

        enum CodingKeys: String, CodingKey {
            case hidden, comingSoon, order, labels, positions, speak, styles, followUps, recordings
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
            comingSoon = try c.decodeIfPresent([String].self, forKey: .comingSoon) ?? []
            order = try c.decodeIfPresent([String: [String]].self, forKey: .order) ?? [:]
            labels = try c.decodeIfPresent([String: String].self, forKey: .labels) ?? [:]
            positions = try c.decodeIfPresent([String: [String: GridCoord]].self, forKey: .positions) ?? [:]
            speak = try c.decodeIfPresent([String: String].self, forKey: .speak) ?? [:]
            styles = try c.decodeIfPresent([String: CellStyle].self, forKey: .styles) ?? [:]
            followUps = try c.decodeIfPresent([String: ButtonFollowUp].self, forKey: .followUps) ?? [:]
            recordings = try c.decodeIfPresent([String: String].self, forKey: .recordings) ?? [:]
        }
    }

    static let empty = SyncDoc()

    static func == (lhs: SyncDoc, rhs: SyncDoc) -> Bool {
        lhs.overlays == rhs.overlays && lhs.images == rhs.images
            && lhs.board.map(normalised) == rhs.board.map(normalised)
            && lhs.history == rhs.history
    }

    /// Integer-valued doubles equal ints, so a round trip through the server never looks like an edit.
    static func normalised(_ value: JSONValue) -> JSONValue {
        switch value {
        case .double(let d) where d.rounded() == d && abs(d) < 1e15: return .int(Int(d))
        case .array(let items): return .array(items.map(normalised))
        case .object(let items): return .object(items.mapValues(normalised))
        default: return value
        }
    }

    // MARK: Three-way merge

    /// Merge two devices' edits relative to a common ancestor. Anything only one side changed
    /// is kept; when both changed the same entry, `local` wins. Nothing is ever dropped silently
    /// except by an explicit local delete.
    static func merge(base: SyncDoc, local: SyncDoc, remote: SyncDoc) -> SyncDoc {
        var out = SyncDoc()
        // The board is replaced as a whole: remote wins unless this device also changed it.
        if local.board != nil, local.board.map(normalised) != base.board.map(normalised) {
            out.board = local.board
        } else {
            out.board = remote.board ?? local.board
        }
        out.overlays.hidden = mergeSet(base.overlays.hidden, local.overlays.hidden, remote.overlays.hidden)
        out.overlays.comingSoon = mergeSet(base.overlays.comingSoon, local.overlays.comingSoon, remote.overlays.comingSoon)
        out.overlays.order = mergeMap(base.overlays.order, local.overlays.order, remote.overlays.order)
        out.overlays.labels = mergeMap(base.overlays.labels, local.overlays.labels, remote.overlays.labels)
        out.overlays.speak = mergeMap(base.overlays.speak, local.overlays.speak, remote.overlays.speak)
        out.overlays.styles = mergeMap(base.overlays.styles, local.overlays.styles, remote.overlays.styles)
        out.overlays.followUps = mergeMap(base.overlays.followUps, local.overlays.followUps, remote.overlays.followUps)
        out.overlays.recordings = mergeMap(base.overlays.recordings, local.overlays.recordings, remote.overlays.recordings)
        out.images = mergeMap(base.images, local.images, remote.images)
        var positions: [String: [String: GridCoord]] = [:]
        let keys = Set(base.overlays.positions.keys).union(local.overlays.positions.keys).union(remote.overlays.positions.keys)
        for key in keys {
            let merged = mergeMap(
                base.overlays.positions[key] ?? [:],
                local.overlays.positions[key] ?? [:],
                remote.overlays.positions[key] ?? [:]
            )
            if !merged.isEmpty { positions[key] = merged }
        }
        out.overlays.positions = positions
        out.history = MessageHistory.merge(base: base.history, local: local.history, remote: remote.history)
        return out
    }

    static func mergeMap<V: Equatable>(_ base: [String: V], _ local: [String: V], _ remote: [String: V]) -> [String: V] {
        var out: [String: V] = [:]
        for key in Set(base.keys).union(local.keys).union(remote.keys) {
            let value = local[key] != base[key] ? local[key] : remote[key]
            if let value { out[key] = value }
        }
        return out
    }

    static func mergeSet(_ base: [String], _ local: [String], _ remote: [String]) -> [String] {
        let b = Set(base), l = Set(local), r = Set(remote)
        var out: [String] = []
        for item in b.union(l).union(r) {
            let present = (l.contains(item) != b.contains(item)) ? l.contains(item) : r.contains(item)
            if present { out.append(item) }
        }
        return out.sorted()
    }
}
