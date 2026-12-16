import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Caregiver settings for look, voice, message bar, and board import.
struct BoardSettingsSheet: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var store: CardStore
    var grid: GridLayout
    var sync: SyncCoordinator?
    var profiles: ProfileStore?
    @Bindable var mode: CaregiverMode
    var onDismiss: () -> Void
    var onImport: () -> Void

    @State private var draft: ProfileSettings
    @State private var profileName: String
    @State private var confirmClear = false
    @State private var confirmClearHistory = false
    @State private var backupDocument: BackupFileDocument?
    @State private var showingBackupExporter = false
    @State private var showingBackupImporter = false
    @State private var pendingRestore: Data?
    @State private var backupMessage: String?
    @State private var voiceChoices: [VoiceChoice] = []
    @State private var tryVoice = AVSpeechSynthesizer()
    @State private var kidKeyboard: Bool
    @State private var kidPhrases: Bool
    @State private var kidHistorySearch: Bool
    @State private var kidHome: Bool
    @State private var kidSettingsAccess: Bool
    @State private var autoLockMinutes: Int
    @State private var pinPurpose: CaregiverPINChallenge?
    @State private var showingHelp = false
    @State private var showingScanSetup = false

    init(
        store: CardStore,
        grid: GridLayout,
        sync: SyncCoordinator? = nil,
        profiles: ProfileStore? = nil,
        mode: CaregiverMode = CaregiverMode(),
        onDismiss: @escaping () -> Void,
        onImport: @escaping () -> Void,
    ) {
        self.store = store
        self.grid = grid
        self.sync = sync
        self.profiles = profiles
        self.mode = mode
        self.onDismiss = onDismiss
        self.onImport = onImport
        _draft = State(initialValue: Self.initialDraft(store: store, grid: grid))
        _profileName = State(initialValue: Self.initialProfileName(store: store, profiles: profiles))
        _kidKeyboard = State(initialValue: mode.kidShowsKeyboard)
        _kidPhrases = State(initialValue: mode.kidShowsPhrases)
        _kidHistorySearch = State(initialValue: mode.kidShowsHistorySearch)
        _kidHome = State(initialValue: mode.kidShowsHome)
        _kidSettingsAccess = State(initialValue: mode.kidShowsSettingsAccess)
        _autoLockMinutes = State(initialValue: mode.autoLockMinutes)
    }

    /// Settings the sheet shows. A default board edits the live grid. An import edits the viewport.
    static func initialDraft(store: CardStore, grid: GridLayout) -> ProfileSettings {
        var draft = store.settings
        if !store.hasImportedBoard {
            draft.viewportRows = grid.rowCount
            draft.viewportCols = grid.columnCount
        }
        return draft
    }

    /// Blank when the active profile still uses its identity string, so the placeholder shows that string.
    static func initialProfileName(store: CardStore, profiles: ProfileStore?) -> String {
        guard let profiles else { return "" }
        let shown = profiles.displayName(for: store.activeProfile)
        return shown == store.activeProfile.rawValue ? "" : shown
    }

    static func visibleRowRange(hasImportedBoard: Bool) -> ClosedRange<Int> {
        hasImportedBoard ? 2...12 : GridLayout.allowedRowRange
    }

    static func apply(
        _ draft: ProfileSettings,
        store: CardStore,
        grid: GridLayout,
        profiles: ProfileStore?,
        displayName: String
    ) {
        let previous = store.settings
        var draft = draft
        draft.backgroundHex = BoardBackgroundPalette.resolved(draft.backgroundHex, fallback: previous.backgroundHex)
        store.updateSettings(draft)
        if !store.hasImportedBoard {
            grid.setColumnCount(draft.viewportCols)
            grid.setRowCount(draft.viewportRows)
            if draft.starterBoard != nil,
               previous.starterBoard != draft.starterBoard || previous.notReadyStyle != draft.notReadyStyle {
                store.applyStarterBoard(draft.resolvedStarterBoard, style: draft.resolvedNotReadyStyle)
            }
        }
        profiles?.setDisplayName(displayName, for: store.activeProfile)
    }

    private var ignoreRepeatBinding: Binding<Double> {
        Binding(
            get: { draft.ignoreRepeatSeconds ?? 0 },
            set: { draft.ignoreRepeatSeconds = $0 == 0 ? nil : $0 }
        )
    }

    /// The saved voice, or the best installed one when the saved voice isn't on this device.
    private var voiceIdBinding: Binding<String> {
        Binding(
            get: { VoiceChoice.selection(saved: VoiceChoice.resolvedId(saved: draft.voice.voiceId, in: voiceChoices), in: voiceChoices) },
            set: { id in
                draft.voice.voiceId = id
                if KokoroSupport.isKokoroVoiceId(id) {
                    draft.voice.engine = KokoroSupport.engineId
                    draft.voice.buttonsUseDeviceVoice = true
                } else {
                    draft.voice.engine = "system"
                }
            }
        )
    }

    private var deviceVoiceBinding: Binding<Bool> {
        Binding(
            get: { draft.voice.speaksButtonsWithDevice },
            set: { draft.voice.buttonsUseDeviceVoice = $0 }
        )
    }

    private var holdToSelectBinding: Binding<Double> {
        Binding(
            get: { draft.holdToSelectSeconds ?? 0 },
            set: { draft.holdToSelectSeconds = $0 == 0 ? nil : $0 }
        )
    }

    private var selectOnReleaseBinding: Binding<Bool> {
        Binding(
            get: { draft.selectOnRelease ?? false },
            set: { draft.selectOnRelease = $0 ? true : nil }
        )
    }

    private var keepHistoryBinding: Binding<Bool> {
        Binding(
            get: { draft.keepMessageHistory ?? true },
            set: { draft.keepMessageHistory = $0 ? nil : false
                if !$0 { draft.syncMessageHistory = nil }
            }
        )
    }

    private var syncHistoryBinding: Binding<Bool> {
        Binding(
            get: { draft.syncMessageHistory ?? false },
            set: { draft.syncMessageHistory = $0 ? true : nil }
        )
    }

    private var childSearchBinding: Binding<Bool> {
        Binding(
            get: { draft.childCanSearchEnabled },
            set: { draft.childCanSearch = $0 ? true : nil }
        )
    }

    private var wordPositionBinding: Binding<Bool> {
        Binding(
            get: { draft.resolvedButtonWordAbove },
            set: { draft.buttonWordAbove = $0 }
        )
    }

    private var textSizeBinding: Binding<ButtonTextSize> {
        Binding(
            get: { draft.resolvedButtonTextSize },
            set: { draft.buttonTextSize = $0 == .medium ? nil : $0 }
        )
    }

    private var fontBinding: Binding<ButtonFontChoice> {
        Binding(
            get: { draft.resolvedButtonFont },
            set: { draft.buttonFont = $0 == .rounded ? nil : $0 }
        )
    }

    private var pageButtonsBinding: Binding<Bool> {
        Binding(
            get: { draft.showsPageButtons },
            set: { draft.showPageButtons = $0 }
        )
    }

    private var scrollByPageBinding: Binding<Bool> {
        Binding(
            get: { draft.scrollsByPage },
            set: { draft.scrollByPage = $0 }
        )
    }

    private var speakLettersBinding: Binding<Bool> {
        Binding(get: { draft.speaksTypedLetters }, set: { draft.speakTypedLetters = $0 })
    }

    private var speakWordsBinding: Binding<Bool> {
        Binding(get: { draft.speaksTypedWords }, set: { draft.speakTypedWords = $0 })
    }

    private var speakSentencesBinding: Binding<Bool> {
        Binding(get: { draft.speaksTypedSentences }, set: { draft.speakTypedSentences = $0 })
    }

    private var speakPunctuationBinding: Binding<Bool> {
        Binding(get: { draft.speaksTypedPunctuation }, set: { draft.speakTypedPunctuation = $0 })
    }

    private var bigKeysBinding: Binding<Bool> {
        Binding(get: { draft.usesBigKeyboardKeys }, set: { draft.bigKeyboardKeys = $0 })
    }

    private var messageVolumeBinding: Binding<Bool> {
        Binding(get: { draft.showsMessageVolume }, set: { draft.showMessageVolume = $0 })
    }

    private var previewFormsBinding: Binding<Bool> {
        Binding(
            get: { draft.previewsWordForms },
            set: { draft.previewWordForms = $0 ? true : nil }
        )
    }

    private var showNounFormsBinding: Binding<Bool> {
        Binding(get: { draft.showNounForms ?? true }, set: { draft.showNounForms = $0 ? nil : false })
    }

    private var showVerbFormsBinding: Binding<Bool> {
        Binding(get: { draft.showVerbForms ?? true }, set: { draft.showVerbForms = $0 ? nil : false })
    }

    private var showPronounFormsBinding: Binding<Bool> {
        Binding(get: { draft.showPronounForms ?? true }, set: { draft.showPronounForms = $0 ? nil : false })
    }

    private var showAdjectiveFormsBinding: Binding<Bool> {
        Binding(get: { draft.showAdjectiveForms ?? true }, set: { draft.showAdjectiveForms = $0 ? nil : false })
    }

    private var verbLevelBinding: Binding<WordForms.VerbLevel> {
        Binding(
            get: { draft.resolvedVerbFormLevel },
            set: { draft.verbFormLevel = $0 == .more ? nil : $0 }
        )
    }

    private var extraGestureBinding: Binding<ExtraActionGesture> {
        Binding(
            get: { draft.resolvedExtraAction },
            set: { draft.extraActionGesture = $0 == .hold ? nil : $0 }
        )
    }


    @ViewBuilder private var settingsKidMode: some View {
        Section("Kid mode shows") {
            Text("When a child is using the board, choose which extra buttons they see. Everything off leaves only the board and the message bar.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Keyboard", isOn: $kidKeyboard)
                .accessibilityIdentifier("settingsKidKeyboard")
            Toggle("Phrases", isOn: $kidPhrases)
                .accessibilityIdentifier("settingsKidPhrases")
            Toggle("History and Search", isOn: $kidHistorySearch)
                .accessibilityIdentifier("settingsKidHistorySearch")
            Toggle("Home button", isOn: $kidHome)
                .accessibilityIdentifier("settingsKidHome")
            Toggle("Settings access", isOn: $kidSettingsAccess)
                .accessibilityIdentifier("settingsKidSettingsAccess")
            Text("Settings access is the Edit button a grown-up holds. The title can still be held if this is off.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        Section("Caregiver PIN") {
            if mode.hasPIN {
                Button("Change PIN") { pinPurpose = .change }
                    .accessibilityIdentifier("settingsChangePIN")
                Button("Remove PIN", role: .destructive) { pinPurpose = .remove }
                    .accessibilityIdentifier("settingsRemovePIN")
                Text("A 4-digit PIN is asked when opening caregiver tools.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Button("Add a PIN") { pinPurpose = .create }
                    .accessibilityIdentifier("settingsAddPIN")
                Text("Optional. A 4-digit PIN stops a child who finds the hold-to-edit button.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Picker("Return to kid mode", selection: $autoLockMinutes) {
                Text("Off").tag(0)
                Text("After 1 minute").tag(1)
                Text("After 2 minutes").tag(2)
                Text("After 5 minutes").tag(5)
                Text("After 10 minutes").tag(10)
                Text("After 15 minutes").tag(15)
            }
            Text("After this long with no touches, the board goes back to kid mode.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("settingsAutoLock")
        }
    }

    /// One row that opens the steps on their own page. The steps used to be six rows inline; that made the
    /// Settings form long enough that scrolling it on iPad tripped a UIKit focus assertion and crashed the app.
    @ViewBuilder private var settingsGuidedAccess: some View {
        Section(GuidedAccessGuidance.title) {
            NavigationLink {
                GuidedAccessGuidanceView()
            } label: {
                Text(GuidedAccessGuidance.linkTitle)
            }
            .accessibilityIdentifier("settingsGuidedAccess")
            Text(GuidedAccessGuidance.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var settingsProfileBoard: some View {
                Section("Profile") {
                    HStack {
                        Text("Name")
                        Spacer()
                        TextField(store.activeProfile.rawValue, text: $profileName)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("settingsProfileName")
                    }
                    Text("Shown on the profile switcher. Stays on this device. Leave blank for \(store.activeProfile.rawValue).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Board") {
                    ColorHexField(title: "Background", hex: $draft.backgroundHex)
                    Picker("Color mode", selection: $draft.colorMode) {
                        Text("As written").tag("custom")
                        Text("Border only").tag("border")
                        Text("Fill").tag("fill")
                    }
                    Stepper(
                        "Visible rows: \(draft.viewportRows)",
                        value: $draft.viewportRows,
                        in: Self.visibleRowRange(hasImportedBoard: store.hasImportedBoard)
                    )
                    Stepper(
                        "Visible columns: \(draft.viewportCols)",
                        value: $draft.viewportCols,
                        in: GridLayout.allowedColumnRange
                    )
                    if !store.hasImportedBoard {
                        Toggle("Color by word type", isOn: Binding(
                            get: { draft.colorScheme == ProfileSettings.fitzgeraldScheme },
                            set: { draft.colorScheme = $0 ? ProfileSettings.fitzgeraldScheme : "custom" }
                        ))
                        .accessibilityIdentifier("settingsWordTypeColors")
                        if draft.colorScheme == ProfileSettings.fitzgeraldScheme {
                            WordTypeColorRows(colors: $draft.colors)
                        }
                    }
                    if !store.hasImportedBoard {
                        Picker("Home screen", selection: Binding(
                            get: { store.homeLayout },
                            set: { store.setHomeLayout($0) }
                        )) {
                            Text("My board").tag(HomeLayout.myBoard)
                            Text("Core words").tag(HomeLayout.coreWords)
                        }
                        .accessibilityIdentifier("settingsHomeLayout")
                    }
                    Toggle("Show core words", isOn: $draft.showCoreRow)
                    Toggle("Show recents", isOn: $draft.showRecents)
                    if !store.hasImportedBoard {
                        Picker("Start with", selection: Binding(
                            get: { draft.resolvedStarterBoard },
                            set: { draft.starterBoard = $0 }
                        )) {
                            Text("A few words").tag(StarterBoard.aFewWords)
                            Text("Core words").tag(StarterBoard.coreWords)
                            Text("Core words and folders").tag(StarterBoard.coreAndFolders)
                        }
                        .accessibilityIdentifier("settingsStarterBoard")
                        Text(draft.resolvedStarterBoard.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Picker("Words not ready yet", selection: Binding(
                            get: { draft.resolvedNotReadyStyle },
                            set: { draft.notReadyStyle = $0 }
                        )) {
                            Text("Empty spots").tag(NotReadyStyle.hidden)
                            Text("Coming soon (dimmed)").tag(NotReadyStyle.comingSoon)
                        }
                        .accessibilityIdentifier("settingsNotReadyStyle")
                        Text("Empty spots leave a gap. Coming soon keeps the button, dimmed, so the child can see it is on the way.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if store.canShowMoreWords {
                            Button("Show a few more words") {
                                if store.showAFewMoreWords() {
                                    draft.starterBoard = store.settings.starterBoard
                                }
                            }
                            .accessibilityIdentifier("settingsShowMoreWords")
                        }
                    }
                }
                Section("Message bar") {
                    Picker("Style", selection: $draft.messageBar.style) {
                        Text("Standard").tag("standard")
                        Text("Solid blue").tag("compactBlue")
                    }
                    Toggle(MessageBarSettings.speakOnTapTitle, isOn: $draft.messageBar.speakOnTap)
                    Toggle(MessageBarSettings.speakOnBarTapTitle, isOn: $draft.messageBar.speakOnBarTap)
                    Toggle(MessageBarSettings.clearAfterSpeakTitle, isOn: $draft.messageBar.clearAfterSpeak)
                    Toggle("Picture under the label", isOn: $draft.messageBar.textAboveImage)
                    Toggle("Delete-last button", isOn: $draft.messageBar.showDeleteLast)
                }
    }

    @ViewBuilder private var settingsButtons: some View {
                Section("Buttons") {
                    HStack(spacing: 10) {
                        ForEach(ButtonContentMode.allCases) { mode in
                            Button {
                                draft.buttonContent = mode == .pictureAndWord ? nil : mode
                            } label: {
                                ButtonDisplaySample(
                                    word: "go",
                                    display: draft.resolvedButtonDisplay.with(content: mode),
                                    selected: draft.resolvedButtonContent == mode,
                                    identifier: "settingsButtonContent-\(mode.rawValue)"
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("settingsButtonContent-\(mode.rawValue)")
                            .accessibilityLabel(mode.title)
                        }
                    }
                    .accessibilityIdentifier("buttonDisplayPreview")
                    Picker("Word position", selection: wordPositionBinding) {
                        Text("Below the picture").tag(false)
                        Text("Above the picture").tag(true)
                    }
                    .accessibilityIdentifier("settingsWordPosition")
                    Picker("Text size", selection: textSizeBinding) {
                        ForEach(ButtonTextSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    .accessibilityIdentifier("settingsButtonTextSize")
                    Picker("Font", selection: fontBinding) {
                        ForEach(ButtonFontChoice.allCases) { font in
                            Text(font.title).tag(font)
                        }
                    }
                    .accessibilityIdentifier("settingsButtonFont")
                    Text("Text size and font also apply to the message bar. A single button can override this in Edit.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
    }

    @ViewBuilder private var settingsPages: some View {
        Section("Pages") {
            Toggle("Page buttons", isOn: pageButtonsBinding)
                .accessibilityIdentifier("settingsPageButtons")
            Text("Previous and Next sit in the same two corners, with the page number in the middle. Off by default.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Scroll by page", isOn: scrollByPageBinding)
                .accessibilityIdentifier("settingsScrollByPage")
            Text("A swipe moves one whole page, so a row is never cut off. Leave this on unless a child needs free scrolling.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var settingsTyping: some View {
        Section("Typing") {
            Text("Speak as I type")
                .font(.headline)
                .accessibilityIdentifier("settingsTypingHeader")
            Toggle("Each letter", isOn: speakLettersBinding)
                .accessibilityIdentifier("settingsSpeakLetters")
            Text("Says c, then a, then t.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Each word", isOn: speakWordsBinding)
                .accessibilityIdentifier("settingsSpeakWords")
            Text("Says cat when you type a space.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Each sentence", isOn: speakSentencesBinding)
                .accessibilityIdentifier("settingsSpeakSentences")
            Text("Says “The cat sat.” when you type a period. On by default.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Punctuation", isOn: speakPunctuationBinding)
                .accessibilityIdentifier("settingsSpeakPunctuation")
            Text("Says “period” or “question mark” when you type it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("Big keys", isOn: bigKeysBinding)
                .accessibilityIdentifier("settingsBigKeys")
            Text("Large letter tiles, easy to press. On by default.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var scanSettingsBinding: Binding<SwitchScanSettings> {
        Binding(
            get: { draft.switchScan ?? .default },
            set: { draft.switchScan = $0 }
        )
    }

    private var scanModeBinding: Binding<SwitchScanMode> {
        Binding(
            get: { draft.switchScan?.mode ?? .off },
            set: { value in
                var next = draft.switchScan ?? .default
                next.mode = value
                draft.switchScan = next
            }
        )
    }

    private var scanSpeedBinding: Binding<SwitchScanSpeed> {
        Binding(
            get: { draft.switchScan?.speed ?? .medium },
            set: { value in
                var next = draft.switchScan ?? .default
                next.speed = value
                draft.switchScan = next
            }
        )
    }

    private var scanPauseBinding: Binding<Bool> {
        Binding(
            get: { draft.switchScan?.pauseOnFirst ?? true },
            set: { value in
                var next = draft.switchScan ?? .default
                next.pauseOnFirst = value
                draft.switchScan = next
            }
        )
    }

    private var scanSpeakBinding: Binding<Bool> {
        Binding(
            get: { draft.switchScan?.speakName ?? false },
            set: { value in
                var next = draft.switchScan ?? .default
                next.speakName = value
                draft.switchScan = next
            }
        )
    }

    @ViewBuilder private var settingsSwitches: some View {
        Section("Switches") {
            Picker("Scan", selection: scanModeBinding) {
                ForEach(SwitchScanMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .accessibilityIdentifier("settingsSwitchScan")
            Text("A thick yellow border moves across Speak, Back, Home, and the board. Off until you turn it on. Works in kid mode.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if (draft.switchScan?.mode ?? .off) != .off {
                Picker("Speed", selection: scanSpeedBinding) {
                    ForEach(SwitchScanSpeed.allCases, id: \.self) { speed in
                        Text(speed.title).tag(speed)
                    }
                }
                .accessibilityIdentifier("settingsScanSpeed")
                Toggle("Pause on the first item", isOn: scanPauseBinding)
                    .accessibilityIdentifier("settingsScanPauseFirst")
                Toggle("Speak the name", isOn: scanSpeakBinding)
                    .accessibilityIdentifier("settingsScanSpeakName")
            }
            Button("Set up switches") { showingScanSetup = true }
                .accessibilityIdentifier("settingsScanSetup")
        }
    }

    @ViewBuilder private var settingsTouchAndWords: some View {
                Section("Touch") {
                    Picker("Ignore repeated taps", selection: ignoreRepeatBinding) {
                        ForEach(ProfileSettings.ignoreRepeatChoices, id: \.self) { wait in
                            Text(wait == 0 ? "Off" : "\(wait.formatted()) s").tag(wait)
                        }
                    }
                    .accessibilityIdentifier("settingsIgnoreRepeat")
                    Text("After a button is chosen, more taps are ignored for this long. Helps with shaky or bouncy taps.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Picker("Hold to select", selection: holdToSelectBinding) {
                        ForEach(ProfileSettings.holdToSelectChoices, id: \.self) { wait in
                            Text(wait == 0 ? "Off" : "\(wait.formatted()) s").tag(wait)
                        }
                    }
                    .accessibilityIdentifier("settingsHoldToSelect")
                    Text("The button is chosen only after a finger stays on it. A fill shows the wait.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settingsHoldToSelectHelp")
                    Toggle("Select when I lift my finger", isOn: selectOnReleaseBinding)
                        .accessibilityIdentifier("settingsSelectOnRelease")
                    Text("Choose the button where the finger lifts, so a child can slide to the right one.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settingsSelectOnReleaseHelp")
                    Picker("Word forms", selection: extraGestureBinding) {
                        Text("Hold").tag(ExtraActionGesture.hold)
                        Text("Double-tap").tag(ExtraActionGesture.doubleTap)
                    }
                    .accessibilityIdentifier("settingsExtraGesture")
                    Text("How to open plurals and tenses. Use Double-tap if holding is hard.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TouchTryIt(logic: TouchSelectLogic(settings: draft))
                }
                Section("Word forms") {
                    Toggle("Preview (hear first)", isOn: previewFormsBinding)
                        .accessibilityIdentifier("settingsWordFormPreview")
                    Text("Tap a form to hear it. Use this adds the last one you heard.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Nouns", isOn: showNounFormsBinding)
                        .accessibilityIdentifier("settingsShowNounForms")
                    Toggle("Verbs", isOn: showVerbFormsBinding)
                        .accessibilityIdentifier("settingsShowVerbForms")
                    Toggle("Pronouns", isOn: showPronounFormsBinding)
                        .accessibilityIdentifier("settingsShowPronounForms")
                    Toggle("Describing words", isOn: showAdjectiveFormsBinding)
                        .accessibilityIdentifier("settingsShowAdjectiveForms")
                    Picker("Verbs show", selection: verbLevelBinding) {
                        ForEach(WordForms.VerbLevel.allCases, id: \.self) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .accessibilityIdentifier("settingsVerbFormLevel")
                    Text("Now is go, goes, going. Each step adds the next time: did, will, then gone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Search") {
                    Toggle("Child can search", isOn: childSearchBinding)
                        .accessibilityIdentifier("settingsChildCanSearch")
                    Text("The Find a word box is always there in caregiver mode. Turn this on so a child can look a word up too.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
    }

    @ViewBuilder private var settingsVoiceAndData: some View {
                Section("Folders") {
                    Toggle("Return home after a selection", isOn: $draft.returnHomeAfterSelection)
                    Toggle("Folder buttons add their word", isOn: addFolderBinding)
                }
                Section("Voice") {
                    Picker("Buttons speak with", selection: deviceVoiceBinding) {
                        Text("Recorded voice (Eve)").tag(false)
                        Text("A voice on this device").tag(true)
                    }
                    .accessibilityIdentifier("settingsButtonVoice")
                    Picker("Device voice", selection: voiceIdBinding) {
                        ForEach(voiceChoices) { choice in
                            Text(choice.label).tag(choice.id)
                        }
                    }
                    .accessibilityIdentifier("settingsVoicePicker")
                    KokoroSettingsRows(onInstalled: {
                        voiceChoices = VoiceChoice.pickerChoices(apple: VoiceChoice.installed, availability: KokoroSupport.currentAvailability)
                    })
                    Stepper(
                        "Rate \(draft.voice.rate, specifier: "%.2f")×",
                        value: $draft.voice.rate,
                        in: BoardImportVoice.rateRange,
                        step: BoardImportVoice.step
                    )
                    Stepper(
                        "Pitch \(draft.voice.pitch, specifier: "%.2f")×",
                        value: $draft.voice.pitch,
                        in: BoardImportVoice.pitchRange,
                        step: BoardImportVoice.step
                    )
                    Button {
                        tryVoice.stopSpeaking(at: .immediate)
                        KokoroTry.shared.play(VoiceChoice.sample, voice: draft.voice) {
                            tryVoice.speak(SpeechPlayer.makeUtterance(VoiceChoice.sample, settings: draft.voice))
                        }
                    } label: {
                        Label("Try it: “\(VoiceChoice.sample)”", systemImage: "speaker.wave.2.fill")
                    }
                    .accessibilityIdentifier("settingsVoiceTry")
                    Text(draft.voice.speaksButtonsWithDevice
                         ? "Every button, typed word and phrase uses the device voice, so a whole message sounds like one sentence."
                         : "Buttons play their recorded voice. Typed words and phrases use the device voice, rate and pitch.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Enhanced and Premium voices sound most natural. Add more in Settings › Accessibility › Spoken Content › Voices.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Softer or louder") {
                    Toggle("Show Soft, Normal, and Loud", isOn: messageVolumeBinding)
                        .accessibilityIdentifier("settingsMessageVolume")
                    Text("They appear next to Speak. The level is for the next message, then goes back to Normal. Loud is capped so it stays safe for hearing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .onAppear {
                    if voiceChoices.isEmpty { voiceChoices = VoiceChoice.pickerChoices(apple: VoiceChoice.installed, availability: KokoroSupport.currentAvailability) }
                }
                if let sync {
                    SyncSettingsSection(
                        sync: sync,
                        profileName: profiles?.displayName(for: store.activeProfile) ?? store.activeProfile.displayName
                    )
                }
                Section("History") {
                    Toggle("Keep a history of spoken messages", isOn: keepHistoryBinding)
                        .accessibilityIdentifier("settingsKeepHistory")
                    Toggle("Include history when this iPad syncs", isOn: syncHistoryBinding)
                        .disabled(!(draft.keepMessageHistory ?? true))
                        .accessibilityIdentifier("settingsSyncHistory")
                    Button("Clear history", role: .destructive) { confirmClearHistory = true }
                        .disabled(store.messageHistory.isEmpty)
                        .accessibilityIdentifier("settingsClearHistory")
                    Text("History stays on this iPad, and in a backup you save. Turn on sync only if you want the same list on the family's other devices.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Backup") {
                    Button("Save a backup of everything…") {
                        do {
                            backupDocument = BackupFileDocument(data: try store.makeBackupData())
                            showingBackupExporter = true
                        } catch {
                            backupMessage = error.localizedDescription
                        }
                    }
                    .accessibilityIdentifier("settingsBackupSave")
                    Button("Restore from a backup…") { showingBackupImporter = true }
                        .accessibilityIdentifier("settingsBackupRestore")
                    Text("One file with both profiles' boards, edits, on-device photos, and settings. Save it to Files or iCloud Drive; restoring replaces what is on this device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Import") {
                    Button("Import a board file…", action: onImport)
                        .accessibilityIdentifier("importBoard")
                    if store.hasImportedBoard {
                        Button("Remove imported board", role: .destructive) {
                            confirmClear = true
                        }
                        .accessibilityIdentifier("clearImportedBoard")
                    }
                    Text("Open a board file, or a folder someone shared with you. Adding a shared folder leaves the rest of this board as it is. A board-file import is all-or-nothing: any error leaves the current board unchanged.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Help") {
                    Button("Help and getting started") { showingHelp = true }
                        .accessibilityIdentifier("settingsHelp")
                    Text("Short pictured steps for hiding a word, changing a picture, taking a photo, backing up, and pairing a second device. Works offline.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                settingsKidMode
                settingsGuidedAccess
                settingsButtons
                settingsProfileBoard
                settingsPages
                settingsTyping
                settingsTouchAndWords
                settingsSwitches
                settingsVoiceAndData
            }
            // Scrolling this long form on iPad made UIKit look for a default focus item and abort on a
            // focus-guide assertion (parentEnvironment != nil). The form is touch-driven, so it opts out of focus.
            .focusable(false)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetFollowsBoard(store.settings.backgroundHex)
            .sheet(item: $pinPurpose) { purpose in
                CaregiverPINPad(mode: mode, purpose: purpose) { _ in
                    pinPurpose = nil
                }
            }
            .sheet(isPresented: $showingHelp) {
                CaregiverHelpSheet(onClose: { showingHelp = false }, boardBackgroundHex: store.settings.backgroundHex)
            }
            .sheet(isPresented: $showingScanSetup) {
                SwitchScanSetupSheet(settings: scanSettingsBinding, onClose: { showingScanSetup = false })
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                        .accessibilityIdentifier("settingsCancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Self.apply(
                            draft,
                            store: store,
                            grid: grid,
                            profiles: profiles,
                            displayName: profileName
                        )
                        mode.kidShowsKeyboard = kidKeyboard
                        mode.kidShowsPhrases = kidPhrases
                        mode.kidShowsHistorySearch = kidHistorySearch
                        mode.kidShowsHome = kidHome
                        mode.kidShowsSettingsAccess = kidSettingsAccess
                        mode.autoLockMinutes = autoLockMinutes
                        onDismiss()
                    }
                    .accessibilityIdentifier("settingsSave")
                }
            }
            .fileExporter(
                isPresented: $showingBackupExporter,
                document: backupDocument,
                contentType: .json,
                defaultFilename: VocabularyBackupIO.fileName()
            ) { result in
                if case .failure(let error) = result { backupMessage = error.localizedDescription }
            }
            .fileImporter(isPresented: $showingBackupImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        _ = try VocabularyBackupIO.decode(data)
                        pendingRestore = data
                    } catch {
                        backupMessage = error.localizedDescription
                    }
                case .failure(let error):
                    backupMessage = error.localizedDescription
                }
            }
            .alert("Replace this device's boards with the backup?", isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            )) {
                Button("Restore", role: .destructive) {
                    if let data = pendingRestore {
                        do {
                            try store.restoreBackup(data)
                            grid.applyProfile(store.activeProfile)
                            pendingRestore = nil
                            onDismiss()
                        } catch {
                            pendingRestore = nil
                            backupMessage = error.localizedDescription
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pendingRestore = nil }
            } message: {
                Text("Both profiles' buttons, edits, photos, and settings are replaced with the ones in the file.")
            }
            .alert("Backup", isPresented: Binding(
                get: { backupMessage != nil },
                set: { if !$0 { backupMessage = nil } }
            )) {
                Button("OK", role: .cancel) { backupMessage = nil }
            } message: {
                Text(backupMessage ?? "")
            }
            .alert("Clear all history?", isPresented: $confirmClearHistory) {
                Button("Clear", role: .destructive) { store.clearMessageHistory() }
                    .accessibilityIdentifier("settingsClearHistoryConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the list of spoken messages on this profile. Phrases and buttons already saved stay.")
            }
            .alert("Remove the imported board?", isPresented: $confirmClear) {
                Button("Remove", role: .destructive) {
                    store.clearImportedBoard()
                    grid.resetToSizeClassDefaults(isCompact: horizontalSizeClass == .compact)
                    confirmClear = false
                    onDismiss()
                }
                Button("Cancel", role: .cancel) { confirmClear = false }
            } message: {
                Text("The default board comes back. Pictures copied onto this device stay in the cache until you delete the app.")
            }
        }
    }

    private var addFolderBinding: Binding<Bool> {
        Binding(
            get: { draft.addFolderWordToBar ?? false },
            set: { draft.addFolderWordToBar = $0 }
        )
    }
}

/// Board background choices a caregiver can tap instead of typing a color code.
/// Dark first (the default canvas), then light, low-glare colors.
enum BoardBackgroundPalette {
    struct Swatch: Hashable {
        let hex: String
        let name: String
    }

    static let swatches: [Swatch] = [
        Swatch(hex: "000000", name: "Black"),
        Swatch(hex: "2B2B2B", name: "Charcoal"),
        Swatch(hex: "FFFFFF", name: "White"),
        Swatch(hex: "F2F2F2", name: "Light gray"),
        Swatch(hex: "FCFCF7", name: "Cream"),
        Swatch(hex: "E8F1FB", name: "Light blue"),
        Swatch(hex: "FFF6D6", name: "Light yellow"),
    ]

    /// Six uppercase hex digits without "#", or nil when the text is not a color.
    static func normalized(_ raw: String) -> String? {
        guard let value = ProfileSettings.stripHash(raw),
              value.count == 6,
              value.allSatisfy(\.isHexDigit) else { return nil }
        return value
    }

    /// The color to save: a typed or picked color, or the previous one when the text is not a color.
    static func resolved(_ raw: String, fallback: String) -> String {
        normalized(raw) ?? fallback
    }
}

/// A caregiver's own colors for each word type, kept in `ProfileSettings.colors` under the
/// word type's name. A word type without an entry uses its standard color.
enum WordTypeColors {
    /// The color a word type shows: the caregiver's pick, or the standard one.
    static func hex(for wordClass: WordClass, in colors: [String: String]) -> String {
        BoardBackgroundPalette.normalized(colors[wordClass.rawValue] ?? "") ?? wordClass.defaultHex
    }

    /// Colors with one word type changed. Picking the standard color drops the entry;
    /// text that is not a color leaves everything as it was.
    static func setting(_ raw: String, for wordClass: WordClass, in colors: [String: String]) -> [String: String] {
        guard let hex = BoardBackgroundPalette.normalized(raw) else { return colors }
        var colors = colors
        if hex == wordClass.defaultHex {
            colors.removeValue(forKey: wordClass.rawValue)
        } else {
            colors[wordClass.rawValue] = hex
        }
        return colors
    }

    static func hasCustomColors(_ colors: [String: String]) -> Bool {
        WordClass.allCases.contains { colors[$0.rawValue] != nil }
    }

    /// Back to the standard word type colors. Other entries are left alone.
    static func standard(_ colors: [String: String]) -> [String: String] {
        colors.filter { key, _ in WordClass(rawValue: key) == nil }
    }
}

/// Settings › Board: one color well per word type, shown while "Color by word type" is on.
private struct WordTypeColorRows: View {
    @Binding var colors: [String: String]

    var body: some View {
        DisclosureGroup("Word type colors") {
            ForEach(WordClass.allCases, id: \.self) { wordClass in
                ColorPicker(
                    wordClass.title,
                    selection: Binding(
                        get: { Color(hex: WordTypeColors.hex(for: wordClass, in: colors)) ?? .white },
                        set: { colors = WordTypeColors.setting($0.hexString, for: wordClass, in: colors) }
                    ),
                    supportsOpacity: false
                )
                .accessibilityIdentifier("settingsWordTypeColor-\(wordClass.rawValue)")
            }
            if WordTypeColors.hasCustomColors(colors) {
                Button("Use standard colors") {
                    colors = WordTypeColors.standard(colors)
                }
                .accessibilityIdentifier("settingsWordTypeColorsReset")
            }
        }
    }
}

private struct ColorHexField: View {
    let title: String
    @Binding var hex: String

    private var pickerColor: Binding<Color> {
        Binding(
            get: { Color(hex: hex) ?? .black },
            set: { hex = $0.hexString }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                ColorPicker("More colors", selection: pickerColor, supportsOpacity: false)
                    .labelsHidden()
                    .accessibilityIdentifier("settingsBackgroundPicker")
                TextField("000000", text: $hex)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    .accessibilityIdentifier("settingsBackground")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(BoardBackgroundPalette.swatches, id: \.self) { swatch in
                        let selected = BoardBackgroundPalette.normalized(hex) == swatch.hex
                        Button {
                            hex = swatch.hex
                        } label: {
                            Circle()
                                .fill(Color(hex: swatch.hex) ?? .gray)
                                .frame(width: 30, height: 30)
                                .overlay(
                                    Circle().stroke(Color.accentColor.opacity(selected ? 1 : 0), lineWidth: 3)
                                        .padding(-4)
                                )
                                .overlay(Circle().stroke(Color.secondary.opacity(0.5), lineWidth: 1))
                                .padding(4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Background \(swatch.name)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("settingsBackground-\(swatch.hex)")
                    }
                }
            }
        }
    }
}

/// How a caregiver keeps the child in the app on iPad and iPhone (#170). An app cannot start Guided Access
/// itself, so Settings explain the steps and there is no Start button.
enum GuidedAccessGuidance {
    static let title = "Keep the board on screen"
    static let intro = "iPad can keep Hope's Voice on screen so the child stays in the app. This uses Guided Access, built into iOS. It does not install a special kiosk or change other apps."
    static let steps: [String] = [
        "Open iPad Settings, then Accessibility, then Guided Access.",
        "Turn on Guided Access and set a passcode. You can also allow Face ID or Touch ID to end it.",
        "Return to Hope's Voice and triple-click the side button (or the Home button). Tap Start.",
        "To end it, triple-click again, enter the passcode, and tap End.",
    ]
    static let note = "Hope's Voice cannot turn Guided Access on for you, so there is no Start button here."
    static let linkTitle = "How to keep the board on screen"
    static let summary = "Uses Guided Access, built into iOS."
}

/// The Guided Access steps, opened from Settings.
struct GuidedAccessGuidanceView: View {
    var body: some View {
        Form {
            Section {
                Text(GuidedAccessGuidance.intro)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Steps") {
                ForEach(Array(GuidedAccessGuidance.steps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step)")
                        .accessibilityIdentifier("settingsGuidedAccessStep\(index + 1)")
                }
            }
            Section {
                Text(GuidedAccessGuidance.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(GuidedAccessGuidance.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
