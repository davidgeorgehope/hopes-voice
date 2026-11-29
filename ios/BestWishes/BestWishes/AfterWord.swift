import Foundation

/// Where to go after a word is chosen. `nil` in a draft means "use the Settings default".
struct AfterWord: Equatable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case stay
        case home
        case back
        case folder
    }

    var kind: Kind
    var folderID: String? = nil

    static let stay = AfterWord(kind: .stay)
    static let home = AfterWord(kind: .home)
    static let back = AfterWord(kind: .back)

    static func folder(_ id: String) -> AfterWord {
        AfterWord(kind: .folder, folderID: id)
    }
}

/// Per-button follow-up. `onHold` is off unless the caregiver sets it.
struct ButtonFollowUp: Equatable, Codable, Hashable, Sendable {
    var after: AfterWord?
    var onHold: AfterWord?

    var isEmpty: Bool { after == nil && onHold == nil }
}

/// Picker tags for the editor dropdown, including "use the Settings default".
enum AfterWordChoice: Hashable, Sendable {
    case useDefault
    case stay
    case home
    case back
    case folder(String)

    init(_ value: AfterWord?) {
        guard let value else {
            self = .useDefault
            return
        }
        switch value.kind {
        case .stay: self = .stay
        case .home: self = .home
        case .back: self = .back
        case .folder: self = .folder(value.folderID ?? "")
        }
    }

    var afterWord: AfterWord? {
        switch self {
        case .useDefault: return nil
        case .stay: return .stay
        case .home: return .home
        case .back: return .back
        case .folder(let id): return id.isEmpty ? nil : .folder(id)
        }
    }
}
