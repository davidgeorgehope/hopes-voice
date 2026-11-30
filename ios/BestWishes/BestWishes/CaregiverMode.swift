import Foundation
import Observation

/// Kid vs caregiver chrome. Missing UserDefaults key is kid mode.
@Observable
final class CaregiverMode {
    static let defaultsKey = "bestwishes.caregiverUnlocked"
    static let keyboardKey = "bestwishes.kidShowsKeyboard"
    static let phrasesKey = "bestwishes.kidShowsPhrases"
    static let historySearchKey = "bestwishes.kidShowsHistorySearch"
    static let homeKey = "bestwishes.kidShowsHome"
    static let settingsAccessKey = "bestwishes.kidShowsSettingsAccess"
    static let autoLockKey = "bestwishes.autoLockSeconds"
    static let failedAttemptsKey = "bestwishes.pinFailedAttempts"
    /// Long-press duration on the title that unlocks caregiver tools.
    static let unlockHoldDuration: TimeInterval = 1.5
    /// Hold on the toolbar "Hold to edit" button, shown as a 3-2-1 countdown.
    static let editButtonHoldDuration: TimeInterval = 3
    static let autoLockMinuteChoices = [0, 1, 2, 5, 10, 15]

    private(set) var isCaregiver: Bool
    /// Explicit Edit state. Only meaningful while caregiver is unlocked.
    private(set) var isEditing: Bool = false
    /// A PIN pad should be showing for this reason. Nil means no pad.
    private(set) var pinChallenge: CaregiverPINChallenge?
    /// Last PIN check, for the pad to show "Try again" or "Use Forgot PIN".
    private(set) var lastPINResult: CaregiverPINResult?
    /// True after a grown-up proved they own the device and the PIN was cleared.
    private(set) var forgotPINSucceeded = false

    /// Kid-mode extras. Defaults match today's board: Keyboard, Phrases, Home, and the
    /// hold-to-edit button are on; History and Search stay off until a caregiver turns them on.
    var kidShowsKeyboard: Bool { didSet { defaults.set(kidShowsKeyboard, forKey: Self.keyboardKey) } }
    var kidShowsPhrases: Bool { didSet { defaults.set(kidShowsPhrases, forKey: Self.phrasesKey) } }
    var kidShowsHistorySearch: Bool { didSet { defaults.set(kidShowsHistorySearch, forKey: Self.historySearchKey) } }
    var kidShowsHome: Bool { didSet { defaults.set(kidShowsHome, forKey: Self.homeKey) } }
    var kidShowsSettingsAccess: Bool { didSet { defaults.set(kidShowsSettingsAccess, forKey: Self.settingsAccessKey) } }
    /// 0 is off. Other values are a number of seconds with no touches.
    var autoLockInterval: TimeInterval {
        didSet { defaults.set(autoLockInterval, forKey: Self.autoLockKey) }
    }

    private let defaults: UserDefaults
    private let pinStore: PINStoring
    private var deviceOwner: DeviceOwnerUnlocking
    private let clock: () -> Date
    private var lastInteraction: Date
    private var pendingEnterEdit = false
    private var pinRecord: CaregiverPIN.Record?

    /// Add field, Add button, and other edit chrome. Hidden in kid mode.
    var showsAddChrome: Bool { isCaregiver }

    /// Edit / Done / Hidden list entry. Hidden in kid mode.
    var showsEditButton: Bool { isCaregiver }

    /// Per-card Hide controls. Requires caregiver plus explicit Edit.
    var showsEditChrome: Bool { isCaregiver && isEditing }

    /// Hidden-card list. Caregiver only; kid mode never shows it.
    var showsHiddenList: Bool { isCaregiver }

    /// Child 1 / Child 2 switcher. Caregiver only; kid mode never shows it.
    var showsProfileSwitcher: Bool { isCaregiver }

    /// Board search field. Caregiver, or kid mode when History and Search is on.
    var showsSearchChrome: Bool { isCaregiver || kidShowsHistorySearch }

    /// Voice-add mic. Caregiver only; kid mode never shows it and never listens.
    var showsVoiceChrome: Bool { isCaregiver }

    var showsKeyboard: Bool { isCaregiver || kidShowsKeyboard }
    var showsPhrases: Bool { isCaregiver || kidShowsPhrases }
    var showsHistory: Bool { isCaregiver || kidShowsHistorySearch }
    var showsHomeButton: Bool { isCaregiver || kidShowsHome }
    /// Gear in the top bar. Always caregiver-only; a PIN is asked before opening if one is set.
    var showsSettingsButton: Bool { isCaregiver }
    /// Hold-to-edit control in kid mode, or Edit/Done once unlocked.
    var showsEditLock: Bool { isCaregiver || kidShowsSettingsAccess }

    var hasPIN: Bool { pinRecord != nil }
    var failedAttempts: Int { defaults.integer(forKey: Self.failedAttemptsKey) }
    var isPINLockedOut: Bool { hasPIN && failedAttempts >= CaregiverPIN.maxAttempts }
    var remainingPINAttempts: Int { max(0, CaregiverPIN.maxAttempts - failedAttempts) }
    var autoLockMinutes: Int {
        get {
            guard autoLockInterval > 0 else { return 0 }
            return Int((autoLockInterval / 60).rounded())
        }
        set { autoLockInterval = TimeInterval(max(0, newValue) * 60) }
    }

    init(
        defaults: UserDefaults = .standard,
        pinStore: PINStoring? = nil,
        ownerUnlock: DeviceOwnerUnlocking? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        // Hosted CI simulators can refuse Keychain writes. Tests use an in-memory store
        // so -SetCaregiverPIN actually sticks and a wrong PIN can be explained.
        self.pinStore = pinStore ?? (Self.isTestLaunch ? MemoryPINStore() : KeychainPINStore())
        self.clock = now
        self.lastInteraction = now()
        self.isCaregiver = defaults.bool(forKey: Self.defaultsKey)
        self.kidShowsKeyboard = Self.bool(defaults, Self.keyboardKey, default: true)
        self.kidShowsPhrases = Self.bool(defaults, Self.phrasesKey, default: true)
        self.kidShowsHistorySearch = Self.bool(defaults, Self.historySearchKey, default: false)
        self.kidShowsHome = Self.bool(defaults, Self.homeKey, default: true)
        self.kidShowsSettingsAccess = Self.bool(defaults, Self.settingsAccessKey, default: true)
        if defaults.object(forKey: Self.autoLockKey) == nil {
            self.autoLockInterval = 0
        } else {
            self.autoLockInterval = max(0, defaults.double(forKey: Self.autoLockKey))
        }
        if let ownerUnlock {
            self.deviceOwner = ownerUnlock
        } else if ProcessInfo.processInfo.arguments.contains("-ForgotPINSucceeds") {
            self.deviceOwner = StubDeviceOwnerUnlock(succeeds: true)
        } else {
            self.deviceOwner = LiveDeviceOwnerUnlock()
        }
        self.pinRecord = Self.loadRecord(from: self.pinStore)
    }

    private static func bool(_ defaults: UserDefaults, _ key: String, default fallback: Bool) -> Bool {
        if defaults.object(forKey: key) == nil { return fallback }
        return defaults.bool(forKey: key)
    }

    private static func loadRecord(from store: PINStoring) -> CaregiverPIN.Record? {
        let loaded = try? store.read()
        guard let data = loaded else { return nil }
        return try? JSONDecoder().decode(CaregiverPIN.Record.self, from: data)
    }

    /// Unlock caregiver tools without entering Edit. Used by the `-CaregiverMode` launch arg.
    func unlock() {
        isCaregiver = true
        defaults.set(true, forKey: Self.defaultsKey)
        pinChallenge = nil
        lastPINResult = nil
        pendingEnterEdit = false
        noteInteraction()
    }

    /// Main path: unlock caregiver tools and go straight into Edit.
    /// Used by the toolbar hold-to-edit control and the title long-press.
    func unlockAndEdit() {
        unlock()
        enterEdit()
    }

    /// Same path the Lock control uses. Kid mode always leaves Edit.
    func lock() {
        isCaregiver = false
        isEditing = false
        defaults.set(false, forKey: Self.defaultsKey)
        pinChallenge = nil
        lastPINResult = nil
        pendingEnterEdit = false
    }

    /// Same path the Edit control uses.
    func enterEdit() {
        guard isCaregiver else { return }
        isEditing = true
        noteInteraction()
    }

    /// Same path the Done control uses.
    func exitEdit() {
        isEditing = false
        noteInteraction()
    }

    func noteInteraction(at date: Date? = nil) {
        lastInteraction = date ?? clock()
    }

    func shouldAutoLock(at date: Date? = nil) -> Bool {
        guard isCaregiver, autoLockInterval > 0 else { return false }
        let now = date ?? clock()
        return now.timeIntervalSince(lastInteraction) >= autoLockInterval
    }

    /// Hold-to-edit and Settings call this. A PIN, if set, is asked first.
    func requestUnlock(enterEdit: Bool = true) -> CaregiverUnlockResult {
        noteInteraction()
        if isCaregiver {
            if enterEdit { self.enterEdit() }
            return .unlocked
        }
        if hasPIN {
            pendingEnterEdit = enterEdit
            lastPINResult = isPINLockedOut ? .lockedOut : nil
            forgotPINSucceeded = false
            pinChallenge = .unlock
            return .needsPIN
        }
        if enterEdit { unlockAndEdit() } else { unlock() }
        return .unlocked
    }

    func beginPINChallenge(_ challenge: CaregiverPINChallenge) {
        lastPINResult = (challenge != .create && isPINLockedOut) ? .lockedOut : nil
        forgotPINSucceeded = false
        pinChallenge = challenge
    }

    func cancelPIN() {
        pinChallenge = nil
        lastPINResult = nil
        pendingEnterEdit = false
        forgotPINSucceeded = false
    }

    @discardableResult
    func submitPIN(_ pin: String, for challenge: CaregiverPINChallenge? = nil) -> CaregiverPINResult {
        let challenge = challenge ?? pinChallenge ?? .unlock
        guard CaregiverPIN.isValid(pin) else {
            let result: CaregiverPINResult = isPINLockedOut ? .lockedOut : .wrong(remaining: remainingPINAttempts)
            lastPINResult = result
            return result
        }
        switch challenge {
        case .unlock, .change, .remove:
            let result = verifyPIN(pin)
            lastPINResult = result
            if result == .ok {
                switch challenge {
                case .unlock:
                    if pendingEnterEdit { unlockAndEdit() } else { unlock() }
                case .remove:
                    clearPIN()
                    pinChallenge = nil
                case .change:
                    // Current PIN is confirmed; the pad asks for the new one next.
                    break
                case .create:
                    break
                }
            }
            return result
        case .create:
            let result = setPIN(pin)
            lastPINResult = result
            if result == .ok { pinChallenge = nil }
            return result
        }
    }

    func setPIN(_ pin: String) -> CaregiverPINResult {
        guard CaregiverPIN.isValid(pin) else { return .wrong(remaining: remainingPINAttempts) }
        let record = CaregiverPIN.Record.make(pin: pin)
        do {
            let data = try JSONEncoder().encode(record)
            try pinStore.write(data)
            pinRecord = record
            defaults.set(0, forKey: Self.failedAttemptsKey)
            return .ok
        } catch {
            return .wrong(remaining: remainingPINAttempts)
        }
    }

    func clearPIN() {
        try? pinStore.delete()
        pinRecord = nil
        defaults.set(0, forKey: Self.failedAttemptsKey)
        lastPINResult = nil
    }

    func verifyPIN(_ pin: String) -> CaregiverPINResult {
        guard let record = pinRecord else { return .ok }
        if failedAttempts >= CaregiverPIN.maxAttempts { return .lockedOut }
        if record.matches(pin) {
            defaults.set(0, forKey: Self.failedAttemptsKey)
            return .ok
        }
        let attempts = failedAttempts + 1
        defaults.set(attempts, forKey: Self.failedAttemptsKey)
        if attempts >= CaregiverPIN.maxAttempts { return .lockedOut }
        return .wrong(remaining: CaregiverPIN.maxAttempts - attempts)
    }

    /// Device-owner unlock (passcode or Face ID) clears the PIN so a grown-up is not locked out.
    @MainActor
    func forgotPIN() async -> Bool {
        let reason = "Reset the caregiver PIN for Hope's Voice"
        let challenge = pinChallenge
        let owner = deviceOwner
        let ok = await owner.unlock(reason: reason)
        if ok {
            clearPIN()
            // Hold-to-edit is the usual path here, so go straight into Edit.
            if challenge == .unlock || challenge == nil {
                unlockAndEdit()
            } else {
                pinChallenge = nil
            }
            forgotPINSucceeded = true
        }
        return ok
    }

    /// Launch-arg hooks call the same unlock/lock/edit as the UI.
    func applyLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        // Test launches start with a clean PIN so a leftover Keychain entry cannot
        // pop a pad in an unrelated test.
        let testLaunch = Self.isTestLaunch(arguments)
        if testLaunch {
            clearPIN()
            defaults.set(0, forKey: Self.failedAttemptsKey)
            // Restore today's defaults first so one test cannot leak switches into the next.
            kidShowsKeyboard = true
            kidShowsPhrases = true
            kidShowsHistorySearch = false
            kidShowsHome = true
            kidShowsSettingsAccess = true
            autoLockInterval = 0
        }
        if arguments.contains("-ForgotPINSucceeds") {
            deviceOwner = StubDeviceOwnerUnlock(succeeds: true)
        }
        if arguments.contains("-ForgotPINFails") {
            deviceOwner = StubDeviceOwnerUnlock(succeeds: false)
        }
        if let pin = Self.value(after: "-SetCaregiverPIN", in: arguments), CaregiverPIN.isValid(pin) {
            _ = setPIN(pin)
        }
        if let flag = Self.boolValue(after: "-KidShowsKeyboard", in: arguments) {
            kidShowsKeyboard = flag
        }
        if let flag = Self.boolValue(after: "-KidShowsPhrases", in: arguments) {
            kidShowsPhrases = flag
        }
        if let flag = Self.boolValue(after: "-KidShowsHistorySearch", in: arguments) {
            kidShowsHistorySearch = flag
        }
        if let flag = Self.boolValue(after: "-KidShowsHome", in: arguments) {
            kidShowsHome = flag
        }
        if let flag = Self.boolValue(after: "-KidShowsSettingsAccess", in: arguments) {
            kidShowsSettingsAccess = flag
        }
        if let raw = Self.value(after: "-AutoLockSeconds", in: arguments), let seconds = TimeInterval(raw) {
            autoLockInterval = max(0, seconds)
        }
        if let raw = Self.value(after: "-AutoLockMinutes", in: arguments), let minutes = Int(raw) {
            autoLockMinutes = minutes
        }
        if arguments.contains("-CaregiverMode") {
            unlock()
        }
        if arguments.contains("-EditMode") {
            unlock()
            enterEdit()
        }
        if arguments.contains("-KidMode") {
            lock()
        }
        // After KidMode lock, which would otherwise clear the challenge.
        if arguments.contains("-OpenPINPad") {
            pinChallenge = .unlock
            pendingEnterEdit = true
        }
    }

    private static let testLaunchFlags = [
        "-ClearCaregiverPIN",
        "-ClearImportedBoard",
        "-KidMode",
        "-CaregiverMode",
        "-EditMode",
        "-UIEmptyBoard",
        "-SetCaregiverPIN",
        "-OpenPINPad",
    ]

    static var isTestLaunch: Bool { isTestLaunch(ProcessInfo.processInfo.arguments) }

    static func isTestLaunch(_ arguments: [String]) -> Bool {
        arguments.contains(where: { testLaunchFlags.contains($0) })
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let idx = arguments.firstIndex(of: flag), arguments.indices.contains(idx + 1) else {
            return nil
        }
        return arguments[idx + 1]
    }

    private static func boolValue(after flag: String, in arguments: [String]) -> Bool? {
        guard let raw = value(after: flag, in: arguments) else { return nil }
        switch raw.lowercased() {
        case "1", "true", "on", "yes": return true
        case "0", "false", "off", "no": return false
        default: return nil
        }
    }
}
