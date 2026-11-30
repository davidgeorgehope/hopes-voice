import Foundation
import SwiftUI

/// First-run checklist, one-time hints, and short Help for caregivers. Never used in kid mode.
@Observable
final class CaregiverHelp {
    static let gettingStartedURL = URL(string: "https://github.com/davidgeorgehope/hopes-voice/blob/main/docs/getting-started.md")!
    static let supportURL = URL(string: "https://hopesvoice.davidgeorgehope.com/support")!

    private let defaults: UserDefaults
    private let dismissedKey = "help.checklistDismissed"
    private let completedKey = "help.checklistCompleted"
    private let suppressedHintsKey = "help.suppressedHints"

    var checklistDismissed: Bool
    var completedItems: Set<ChecklistItem>
    var suppressedHints: Set<HelpHint>
    var activeHint: HelpHint?
    /// Set when the caregiver asks to open Help from the checklist or Settings.
    var showingHelp = false
    var showingChecklist = false
    /// So "Skip for now" does not reopen the list later in the same session.
    private var offeredThisSession = false

    static var isRunningUITest: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil { return true }
        if env["XCTestBundlePath"] != nil { return true }
        if env["XCInjectBundleInto"] != nil { return true }
        let args = ProcessInfo.processInfo.arguments
        let testHooks = [
            "-ClearImportedBoard", "-OpenFirstRun", "-ResetHelp", "-OpenHelp", "-ShowHint",
            "-OpenSettings", "-OpenPINPad", "-CaregiverMode", "-KidMode", "-EditMode",
            "-SwitchScan", "-OpenScanSetup", "-ScanSelect", "-ScanNext", "-ScanActions"
        ]
        return testHooks.contains(where: args.contains)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        checklistDismissed = defaults.bool(forKey: dismissedKey)
        let raw = defaults.stringArray(forKey: completedKey) ?? []
        completedItems = Set(raw.compactMap(ChecklistItem.init(rawValue:)))
        let hints = defaults.stringArray(forKey: suppressedHintsKey) ?? []
        suppressedHints = Set(hints.compactMap(HelpHint.init(rawValue:)))
    }

    var allItemsComplete: Bool {
        Set(ChecklistItem.allCases).isSubset(of: completedItems)
    }

    func isComplete(_ item: ChecklistItem) -> Bool {
        completedItems.contains(item)
    }

    func toggle(_ item: ChecklistItem) {
        if completedItems.contains(item) {
            completedItems.remove(item)
        } else {
            completedItems.insert(item)
        }
        persistCompleted()
    }

    func mark(_ item: ChecklistItem) {
        guard completedItems.insert(item).inserted else { return }
        persistCompleted()
    }

    /// Close the list for this session only. It can appear the next time caregiver tools open.
    func skipForNow() {
        showingChecklist = false
    }

    /// Never auto-show the checklist again. Help stays in Settings.
    func dismissForGood() {
        checklistDismissed = true
        showingChecklist = false
        defaults.set(true, forKey: dismissedKey)
    }

    func offerChecklistIfNeeded(isCaregiver: Bool, isKidMode: Bool, force: Bool = false) {
        guard isCaregiver, !isKidMode, !checklistDismissed else {
            if !isCaregiver || isKidMode { showingChecklist = false }
            return
        }
        // UI tests share a simulator. Auto-showing would cover existing caregiver tests.
        if !force && Self.isRunningUITest { return }
        guard !offeredThisSession else { return }
        offeredThisSession = true
        showingChecklist = true
    }

    func presentHelp() {
        showingHelp = true
    }

    func suppressHint(_ hint: HelpHint) {
        suppressedHints.insert(hint)
        if activeHint == hint { activeHint = nil }
        defaults.set(suppressedHints.map(\.rawValue).sorted(), forKey: suppressedHintsKey)
    }

    func dismissHint() {
        if let hint = activeHint {
            suppressedHints.insert(hint)
            defaults.set(suppressedHints.map(\.rawValue).sorted(), forKey: suppressedHintsKey)
        }
        activeHint = nil
    }

    /// Show the first hint that has not been dismissed, caregiver mode only.
    func offerNextHint(isCaregiver: Bool, isKidMode: Bool, force: Bool = false) {
        guard isCaregiver, !isKidMode else {
            activeHint = nil
            return
        }
        if !force && Self.isRunningUITest { return }
        if activeHint != nil { return }
        activeHint = HelpHint.allCases.first { !suppressedHints.contains($0) }
    }

    func resetForTests() {
        checklistDismissed = false
        completedItems = []
        suppressedHints = []
        activeHint = nil
        showingHelp = false
        showingChecklist = false
        offeredThisSession = false
        defaults.removeObject(forKey: dismissedKey)
        defaults.removeObject(forKey: completedKey)
        defaults.removeObject(forKey: suppressedHintsKey)
    }

    func applyLaunchArguments(_ args: [String] = ProcessInfo.processInfo.arguments) {
        if args.contains("-ResetHelp") { resetForTests() }
        if args.contains("-OpenFirstRun") {
            checklistDismissed = false
            offeredThisSession = true
            showingChecklist = true
        }
        if args.contains("-OpenHelp") { showingHelp = true }
        if let idx = args.firstIndex(of: "-ShowHint"), args.indices.contains(idx + 1),
           let hint = HelpHint(rawValue: args[idx + 1]) {
            activeHint = hint
        }
    }

    private func persistCompleted() {
        defaults.set(completedItems.map(\.rawValue).sorted(), forKey: completedKey)
    }
}

enum ChecklistItem: String, CaseIterable, Identifiable, Sendable {
    case addPicture
    case addWord
    case savePhrase
    case tryWordForms
    case turnOnSync

    var id: String { rawValue }

    var title: String {
        switch self {
        case .addPicture: return "Add a picture"
        case .addWord: return "Add a word"
        case .savePhrase: return "Save a phrase"
        case .tryWordForms: return "Try word forms"
        case .turnOnSync: return "Turn on sync"
        }
    }

    var detail: String {
        switch self {
        case .addPicture: return "Open a word and choose or take a picture."
        case .addWord: return "Use Add button and type the word."
        case .savePhrase: return "Build a sentence, then save it in Phrases."
        case .tryWordForms: return "Hold a word to hear other forms, then Use this."
        case .turnOnSync: return "Optional. Settings can pair a second device."
        }
    }
}

enum HelpHint: String, CaseIterable, Identifiable, Sendable {
    case wordForms
    case hideWord
    case shareFolder

    var id: String { rawValue }

    var text: String {
        switch self {
        case .wordForms: return "Hold a word to see other forms, like want / wanted / will want."
        case .hideWord: return "You can hide a word from the board without deleting it."
        case .shareFolder: return "In Edit, open a folder to share it as a file."
        }
    }
}

/// One short, pictured Help topic. The public getting-started guide uses the same steps.
struct HelpTopic: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var symbol: String
    var steps: [String]
    var caption: String
}

enum HelpTopics {
    static let all: [HelpTopic] = [
        HelpTopic(
            id: "unlock",
            title: "Unlock caregiver tools",
            symbol: "lock.open.fill",
            steps: [
                "Open the app. The child's board is ready to use right away.",
                "Hold the title at the top of the screen until caregiver tools appear.",
                "Tap Lock or Done editing to go back to a simple board."
            ],
            caption: "Kid mode never shows Help or the first-run list."
        ),
        HelpTopic(
            id: "hide",
            title: "Hide a word",
            symbol: "eye.slash.fill",
            steps: [
                "Unlock caregiver tools and tap Edit.",
                "Hold the word you want to hide, or open the editor.",
                "Choose Hide. You can bring it back later from Hidden."
            ],
            caption: "Hide leaves the word off this board. It does not delete it."
        ),
        HelpTopic(
            id: "picture",
            title: "Change a picture",
            symbol: "photo.fill",
            steps: [
                "Unlock caregiver tools and tap the word.",
                "Open the editor and choose a new picture.",
                "Save. The child will see the new picture."
            ],
            caption: "You can use a picture made by the app or one you pick."
        ),
        HelpTopic(
            id: "photo",
            title: "Take a photo",
            symbol: "camera.fill",
            steps: [
                "Unlock caregiver tools and open the word's editor.",
                "Take a photo or choose one from the library.",
                "Save. That photo stays on this device as a family photo."
            ],
            caption: "Family photos are not sent on with a shared folder unless you choose to include them."
        ),
        HelpTopic(
            id: "backup",
            title: "Back up this board",
            symbol: "externaldrive.fill",
            steps: [
                "Unlock caregiver tools and open Settings.",
                "Choose Save a backup.",
                "Keep the file in Files or iCloud Drive so you can restore it later."
            ],
            caption: "A backup is one file with the boards, edits, and on-device photos."
        ),
        HelpTopic(
            id: "sync",
            title: "Set up a second device",
            symbol: "ipad.and.iphone",
            steps: [
                "On the first device, open Settings and turn on sync, then follow the pairing steps.",
                "On the second device, open Settings and join with the code or link from the first device.",
                "After they pair, edits can travel between the two. A backup file also works if you would rather not use sync."
            ],
            caption: "Sync is optional."
        )
    ]
}
