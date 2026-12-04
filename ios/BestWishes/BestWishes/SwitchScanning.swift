import Foundation
import SwiftUI
import UIKit

/// How the highlight moves. Off until a caregiver turns it on.
enum SwitchScanMode: String, Codable, CaseIterable, Sendable {
    case off
    case auto
    case step

    var title: String {
        switch self {
        case .off: return "Off"
        case .auto: return "Moves by itself"
        case .step: return "I press to move"
        }
    }
}

enum SwitchScanSpeed: String, Codable, CaseIterable, Sendable {
    case slow
    case medium
    case fast

    var title: String {
        switch self {
        case .slow: return "Slow"
        case .medium: return "Medium"
        case .fast: return "Fast"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .slow: return 2.5
        case .medium: return 1.5
        case .fast: return 0.8
        }
    }

    var firstPauseSeconds: TimeInterval { seconds * 1.5 }
}

struct SwitchScanSettings: Equatable, Codable, Sendable {
    var mode: SwitchScanMode = .off
    var speed: SwitchScanSpeed = .medium
    var pauseOnFirst: Bool = true
    var speakName: Bool = false
    /// Named keys: "space", "return", "tab", "right", or a single character.
    var selectKey: String = "space"
    var nextKey: String = "return"

    static let `default` = SwitchScanSettings()
}

enum SwitchScanGroup: String, Equatable, Sendable {
    case bar
    case folders
    case core
    case recents
    case board
}

struct SwitchScanTarget: Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var group: SwitchScanGroup
}

/// In-app scanning for one or two switches (or keyboard keys).
@MainActor
@Observable
final class SwitchScanner {
    var settings: SwitchScanSettings = .default
    var targets: [SwitchScanTarget] = []
    var currentID: String?
    var showingSetup = false
    var onActivate: ((SwitchScanTarget) -> Void)?
    var onCue: ((String) -> Void)?

    private var index = 0
    private var isFirst = true
    private var advanceTask: Task<Void, Never>?

    var isOn: Bool { settings.mode != .off }

    var current: SwitchScanTarget? {
        guard let currentID else { return nil }
        return targets.first(where: { $0.id == currentID })
    }

    func apply(_ settings: SwitchScanSettings) {
        self.settings = settings
        if isOn {
            if currentID == nil { moveToStart() }
            restartTimer()
        } else {
            stop()
        }
    }

    func setTargets(_ new: [SwitchScanTarget]) {
        let previous = currentID
        targets = new
        if let previous, let i = new.firstIndex(where: { $0.id == previous }) {
            index = i
            currentID = previous
        } else if isOn {
            moveToStart()
        } else {
            currentID = nil
            index = 0
        }
        if isOn { restartTimer() }
    }

    func moveToStart() {
        index = 0
        isFirst = true
        currentID = targets.first?.id
        cueIfNeeded()
        restartTimer()
    }

    func moveNext() {
        guard !targets.isEmpty else { return }
        index = (index + 1) % targets.count
        isFirst = false
        currentID = targets[index].id
        cueIfNeeded()
        restartTimer()
    }

    func select() {
        guard let current else { return }
        onActivate?(current)
    }

    /// Returns true when the key was used as a switch, so the event should not type into a field.
    func handleKey(_ key: String) -> Bool {
        guard isOn else { return false }
        let name = Self.normalizedKey(key)
        if name == Self.normalizedKey(settings.selectKey) {
            select()
            return true
        }
        if settings.mode == .step, name == Self.normalizedKey(settings.nextKey) {
            moveNext()
            return true
        }
        return false
    }

    func stop() {
        advanceTask?.cancel()
        advanceTask = nil
        currentID = nil
        isFirst = true
        index = 0
    }

    func restartTimer() {
        advanceTask?.cancel()
        guard settings.mode == .auto, isOn, !targets.isEmpty, currentID != nil else { return }
        let wait = (isFirst && settings.pauseOnFirst) ? settings.speed.firstPauseSeconds : settings.speed.seconds
        advanceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            moveNext()
        }
    }

    private func cueIfNeeded() {
        guard settings.speakName, let name = current?.name, !name.isEmpty else { return }
        onCue?(name)
    }

    static func normalizedKey(_ raw: String) -> String {
        let lowered = raw.lowercased()
        if lowered.contains("\t") { return "tab" }
        if lowered.contains("\r") || lowered.contains("\n") { return "return" }
        let trimmed = lowered.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "", "space", "spacebar": return "space"
        case "enter", "return": return "return"
        case "tab": return "tab"
        default: return trimmed
        }
    }

    static func keyName(from press: UIKey) -> String? {
        switch press.keyCode {
        case .keyboardSpacebar: return "space"
        case .keyboardReturnOrEnter: return "return"
        case .keyboardTab: return "tab"
        case .keyboardRightArrow: return "right"
        case .keyboardLeftArrow: return "left"
        case .keyboardDownArrow: return "down"
        case .keyboardUpArrow: return "up"
        default:
            let chars = press.charactersIgnoringModifiers
            return chars.isEmpty ? nil : chars
        }
    }
}

private struct ScanHighlightIDKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var scanHighlightID: String? {
        get { self[ScanHighlightIDKey.self] }
        set { self[ScanHighlightIDKey.self] = newValue }
    }
}

struct ScanTargetModifier: ViewModifier {
    let id: String
    @Environment(\.scanHighlightID) private var current

    func body(content: Content) -> some View {
        content.overlay {
            if current == id {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.yellow, lineWidth: 6)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("scanHighlight")
            }
        }
    }
}

extension View {
    func scanTarget(_ id: String) -> some View {
        modifier(ScanTargetModifier(id: id))
    }
}

/// Catches hardware keys and switch-as-keyboard presses while scanning is on.
struct SwitchKeyCatcher: UIViewRepresentable {
    var enabled: Bool
    var onKey: (String) -> Bool

    func makeUIView(context: Context) -> SwitchKeyView {
        let view = SwitchKeyView()
        view.onKey = onKey
        return view
    }

    func updateUIView(_ uiView: SwitchKeyView, context: Context) {
        uiView.onKey = onKey
        if enabled {
            DispatchQueue.main.async { _ = uiView.becomeFirstResponder() }
        } else if uiView.isFirstResponder {
            _ = uiView.resignFirstResponder()
        }
    }
}

final class SwitchKeyView: UIView {
    var onKey: ((String) -> Bool)?
    /// Presses this view swallowed in `pressesBegan`. UIKit requires that a press kept from
    /// `super` at the start is also kept from it when it changes, ends, or is cancelled;
    /// handing UIKit only half of a press can leave a key stuck down or trip the focus engine.
    private var swallowed = Set<ObjectIdentifier>()

    override var canBecomeFirstResponder: Bool { true }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var passOn = Set<UIPress>()
        for press in presses {
            if let key = press.key, let name = SwitchScanner.keyName(from: key), onKey?(name) == true {
                swallowed.insert(ObjectIdentifier(press))
            } else {
                passOn.insert(press)
            }
        }
        if !passOn.isEmpty { super.pressesBegan(passOn, with: event) }
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let passOn = presses.filter { !swallowed.contains(ObjectIdentifier($0)) }
        if !passOn.isEmpty { super.pressesChanged(passOn, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let passOn = finish(presses)
        if !passOn.isEmpty { super.pressesEnded(passOn, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let passOn = finish(presses)
        if !passOn.isEmpty { super.pressesCancelled(passOn, with: event) }
    }

    /// Forgets swallowed presses that are over and returns the ones UIKit should still see.
    private func finish(_ presses: Set<UIPress>) -> Set<UIPress> {
        var passOn = Set<UIPress>()
        for press in presses {
            if swallowed.remove(ObjectIdentifier(press)) == nil { passOn.insert(press) }
        }
        return passOn
    }
}
