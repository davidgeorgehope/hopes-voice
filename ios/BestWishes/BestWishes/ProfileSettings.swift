import Foundation

/// How a caregiver opens word forms (plurals, tenses) on a button or message-bar chip.
enum ExtraActionGesture: String, Codable, CaseIterable, Sendable {
    case hold
    case doubleTap
}

/// Per-profile look and behavior. Loaded from an import or the caregiver Settings sheet.
struct ProfileSettings: Equatable, Codable, Sendable {
    var homeBoard: String
    /// Visible rows in one page. A taller board pages (or scrolls) in this step.
    var viewportRows: Int
    var viewportCols: Int
    var voice: BoardImportVoice
    var messageBar: MessageBarSettings
    var returnHomeAfterSelection: Bool
    var addFolderWordToBar: Bool?
    var colorScheme: String
    var colors: [String: String]
    /// Board background, `#RRGGBB`.
    var backgroundHex: String
    /// `border`, `fill`, or `custom` (use each cell's written bg and border).
    var colorMode: String
    var showCoreRow: Bool
    var showRecents: Bool
    /// 1 = the built-in board keeps core words and recents off so the grid fills
    /// the screen. Missing or 0 means a file from before that default.
    var chromeLayoutVersion: Int? = nil
    /// After a button is chosen, more taps are ignored for this many seconds (tremor,
    /// bouncy taps). Nil or 0 is off.
    var ignoreRepeatSeconds: Double? = nil
    /// A button is chosen only after the finger stays on it this long. Nil or 0 is off.
    var holdToSelectSeconds: Double? = nil
    /// Choose the button where the finger lifts, so a child can slide to the right one.
    /// Nil is off, to keep older settings files readable.
    var selectOnRelease: Bool? = nil
    /// How to open word forms. Nil means hold, the current default.
    var extraActionGesture: ExtraActionGesture? = nil
    /// Starting size of the core-word home. Nil means "Core words and folders"
    /// (today's full board), and nothing is applied until a caregiver picks one.
    var starterBoard: StarterBoard? = nil
    /// How words not in the starting board look. Nil means Coming soon.
    var notReadyStyle: NotReadyStyle? = nil
    /// How many leading core-word-home seats are shown. Nil follows `starterBoard`.
    /// Needed because "Show a few more words" can land between named levels (12 → 24 → 36).
    var starterShownCount: Int? = nil
    /// Keep a list of spoken messages. Nil means on.
    var keepMessageHistory: Bool? = nil
    /// Include that list in private board sync. Nil means off; history stays on this device
    /// (and in a backup) until a caregiver turns this on.
    var syncMessageHistory: Bool? = nil
    /// Speak a word form before adding it. Nil means off.
    var previewWordForms: Bool? = nil
    var showNounForms: Bool? = nil
    var showVerbForms: Bool? = nil
    var showPronounForms: Bool? = nil
    var showAdjectiveForms: Bool? = nil
    var verbFormLevel: WordForms.VerbLevel? = nil
    /// Kid mode can use the Find a word box. Nil means off.
    var childCanSearch: Bool? = nil
    /// What board buttons show. Nil means picture and word.
    var buttonContent: ButtonContentMode? = nil
    /// Word at the top of the button. Nil follows the message-bar "Picture under the label" switch.
    var buttonWordAbove: Bool? = nil
    /// Size of the word on buttons and the message bar. Nil means medium.
    var buttonTextSize: ButtonTextSize? = nil
    /// Typeface for those words. Nil means rounded, today's look.
    var buttonFont: ButtonFontChoice? = nil
    /// Show Previous / Next page buttons. Nil means off.
    var showPageButtons: Bool? = nil
    /// Swipe moves one whole page. Nil means on, matching today's snap-to-page board.
    var scrollByPage: Bool? = nil
    /// Speak each letter as it is typed. Nil means off.
    var speakTypedLetters: Bool? = nil
    /// Speak each word when a space or punctuation finishes it. Nil means off.
    var speakTypedWords: Bool? = nil
    /// Speak the sentence when a period, question mark, or exclamation is typed. Nil means on.
    var speakTypedSentences: Bool? = nil
    /// Speak the name of punctuation as it is typed. Nil means off.
    var speakTypedPunctuation: Bool? = nil
    /// Larger keyboard letter tiles. Nil means on, matching today's keyboard.
    var bigKeyboardKeys: Bool? = nil
    /// Soft / Normal / Loud next to Speak, for the next message only. Nil means off.
    var showMessageVolume: Bool? = nil
    /// In-app switch scanning. Nil means off, with medium speed and a pause on the first item.
    var switchScan: SwitchScanSettings? = nil

    static let ignoreRepeatChoices: [Double] = [0, 0.5, 1, 1.5, 2]
    static let holdToSelectChoices: [Double] = [0, 0.2, 0.5, 1, 2, 3]

    var resolvedHoldToSelectSeconds: Double { holdToSelectSeconds ?? 0 }
    var selectsOnRelease: Bool { selectOnRelease ?? false }
    var resolvedExtraAction: ExtraActionGesture { extraActionGesture ?? .hold }
    var resolvedStarterBoard: StarterBoard { starterBoard ?? .coreAndFolders }
    var resolvedNotReadyStyle: NotReadyStyle { notReadyStyle ?? .comingSoon }
    var keepsMessageHistory: Bool { keepMessageHistory ?? true }
    var syncsMessageHistory: Bool { syncMessageHistory ?? false }
    var previewsWordForms: Bool { previewWordForms ?? false }
    var wordFormKinds: WordForms.Kinds {
        WordForms.Kinds(
            nouns: showNounForms ?? true,
            verbs: showVerbForms ?? true,
            pronouns: showPronounForms ?? true,
            adjectives: showAdjectiveForms ?? true
        )
    }
    var resolvedVerbFormLevel: WordForms.VerbLevel { verbFormLevel ?? .more }
    var childCanSearchEnabled: Bool { childCanSearch ?? false }
    var resolvedButtonContent: ButtonContentMode { buttonContent ?? .pictureAndWord }
    var resolvedButtonWordAbove: Bool { buttonWordAbove ?? messageBar.textAboveImage }
    var resolvedButtonTextSize: ButtonTextSize { buttonTextSize ?? .medium }
    var resolvedButtonFont: ButtonFontChoice { buttonFont ?? .rounded }
    var resolvedButtonDisplay: ButtonDisplay {
        ButtonDisplay(
            content: resolvedButtonContent,
            wordAbovePicture: resolvedButtonWordAbove,
            textSize: resolvedButtonTextSize,
            font: resolvedButtonFont
        )
    }
    var showsPageButtons: Bool { showPageButtons ?? false }
    var scrollsByPage: Bool { scrollByPage ?? true }
    var boardPaging: BoardPaging {
        BoardPaging(showButtons: showsPageButtons, scrollByPage: scrollsByPage)
    }
    var speaksTypedLetters: Bool { speakTypedLetters ?? false }
    var speaksTypedWords: Bool { speakTypedWords ?? false }
    var speaksTypedSentences: Bool { speakTypedSentences ?? true }
    var speaksTypedPunctuation: Bool { speakTypedPunctuation ?? false }
    var usesBigKeyboardKeys: Bool { bigKeyboardKeys ?? true }
    var showsMessageVolume: Bool { showMessageVolume ?? false }
    var resolvedSwitchScan: SwitchScanSettings { switchScan ?? .default }
    var typingSpeak: TypingSpeak.Settings {
        TypingSpeak.Settings(
            letters: speaksTypedLetters,
            words: speaksTypedWords,
            sentences: speaksTypedSentences,
            punctuation: speaksTypedPunctuation,
            bigKeys: usesBigKeyboardKeys
        )
    }
    /// When true, the board uses the custom touch path instead of a plain tap.
    var usesCustomTouch: Bool {
        resolvedHoldToSelectSeconds > 0 || selectsOnRelease || resolvedExtraAction == .doubleTap
    }

    static let fitzgeraldScheme = "fitzgerald"

    /// Cream canvas used before the built-in board adopted the thin-bar dark layout.
    static let legacyBoardBackgroundHex = "E8DBC2"
    static let unifiedBoardBackgroundHex = "000000"
    /// 2 = built-in board uses the thin message bar, dark canvas, and bordered cards.
    static let currentChromeLayoutVersion = 2

    static let `default` = ProfileSettings(
        homeBoard: "home",
        viewportRows: 4,
        viewportCols: 6,
        voice: .default,
        messageBar: .compactBlue,
        returnHomeAfterSelection: false,
        addFolderWordToBar: nil,
        colorScheme: fitzgeraldScheme,
        colors: [:],
        backgroundHex: unifiedBoardBackgroundHex,
        colorMode: "border",
        showCoreRow: false,
        showRecents: false,
        chromeLayoutVersion: currentChromeLayoutVersion
    )

    static func fromImport(_ profile: BoardImportProfile) -> ProfileSettings {
        var style = profile.messageBar.style ?? "standard"
        if profile.messageBar.style == nil, Self.looksLikeCompactBlueBar(profile) {
            style = "compactBlue"
        }
        var bar = MessageBarSettings(
            speakOnTap: profile.messageBar.speakOnTap,
            speakOnBarTap: profile.messageBar.speakOnBarTap,
            clearAfterSpeak: profile.messageBar.clearAfterSpeak,
            style: style,
            backgroundHex: Self.stripHash(profile.messageBar.background),
            textAboveImage: profile.messageBar.textAboveImage ?? (style == "compactBlue"),
            showDeleteLast: profile.messageBar.deleteLast ?? true
        )
        if bar.style == "compactBlue" {
            if bar.backgroundHex == nil { bar.backgroundHex = "0000CB" }
            if profile.messageBar.textAboveImage == nil { bar.textAboveImage = true }
        }
        let background = Self.stripHash(profile.background)
            ?? (profile.extra["backgroundColor"].flatMap(Self.colorNameToHex) ?? "E8DBC2")
        let colorMode = profile.colorMode
            ?? (boolFromExtra(profile.extra["colorCodeBackground"]) == false && boolFromExtra(profile.extra["colorCodeBorder"]) == true
                ? "border"
                : "custom")
        let showChrome = profile.coreRow.isEmpty == false
        return ProfileSettings(
            homeBoard: profile.homeBoard,
            viewportRows: max(profile.grid.rows, 1),
            viewportCols: max(profile.grid.cols, 1),
            voice: Self.resolvedVoice(profile.voice),
            messageBar: bar,
            returnHomeAfterSelection: profile.folderBehavior.returnHomeAfterSelection,
            addFolderWordToBar: profile.folderBehavior.addFolderWordToBar,
            colorScheme: profile.colorScheme,
            colors: profile.colors,
            backgroundHex: background,
            colorMode: colorMode,
            showCoreRow: showChrome,
            // Most AAC boards have no Recents row, so an imported board starts without one.
            // A caregiver can turn it on in Edit → Settings → Show recents.
            showRecents: false,
            chromeLayoutVersion: currentChromeLayoutVersion
        )
    }

    /// Files saved before core words and recents were turned off on the built-in
    /// board still have those rows on. Flip them off once, then remember the new default.
    func migratingChromeDefaults() -> ProfileSettings {
        guard (chromeLayoutVersion ?? 0) < 1 else { return self }
        var next = self
        next.showCoreRow = false
        next.showRecents = false
        next.chromeLayoutVersion = 1
        return next
    }

    /// Built-in profiles that still have the cream message bar and cream canvas
    /// adopt the thin-bar, dark-canvas, bordered-card layout once. A caregiver
    /// who already picked a different bar, background, or color mode keeps it.
    func migratingUnifiedLayout() -> ProfileSettings {
        var next = migratingChromeDefaults()
        guard (next.chromeLayoutVersion ?? 0) < Self.currentChromeLayoutVersion else { return next }
        if next.backgroundHex.uppercased() == Self.legacyBoardBackgroundHex {
            next.backgroundHex = Self.unifiedBoardBackgroundHex
        }
        if next.colorMode == "custom" {
            next.colorMode = "border"
        }
        if next.messageBar.hasFactoryStandardLook {
            let speakOnTap = next.messageBar.speakOnTap
            let speakOnBarTap = next.messageBar.speakOnBarTap
            let showDeleteLast = next.messageBar.showDeleteLast
            next.messageBar = .compactBlue
            next.messageBar.speakOnTap = speakOnTap
            next.messageBar.speakOnBarTap = speakOnBarTap
            next.messageBar.showDeleteLast = showDeleteLast
        }
        next.chromeLayoutVersion = Self.currentChromeLayoutVersion
        return next
    }

    /// Stand-in for proprietary voices (for example Acapela) that we cannot ship.
    /// Rate and pitch are clamped and snapped to the Settings steps, as on Android.
    static func resolvedVoice(_ voice: BoardImportVoice) -> BoardImportVoice {
        var resolved = voice.clamped()
        if resolved.engine == "system", !resolved.voiceId.hasPrefix("com.apple.") {
            resolved.voiceId = "com.apple.voice.compact.en-US.Samantha"
        }
        return resolved
    }

    /// Infer the compact blue bar when the file describes it but omits `style`.
    static func looksLikeCompactBlueBar(_ profile: BoardImportProfile) -> Bool {
        if let background = stripHash(profile.messageBar.background), background == "0000CB" {
            return true
        }
        if case .string(let look) = profile.extra["messageBarLook"] {
            let lowered = look.lowercased()
            if lowered.contains("0000cb") || lowered.contains("delete") { return true }
        }
        if boolFromExtra(profile.extra["textBelowImages"]) == false {
            return true
        }
        return false
    }

    static func stripHash(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if value.hasPrefix("#") { value.removeFirst() }
        return value.uppercased()
    }

    private static func colorNameToHex(_ value: JSONValue?) -> String? {
        guard case .string(let name) = value else { return nil }
        switch name.lowercased() {
        case "black": return "000000"
        case "white": return "FFFFFF"
        default: return stripHash(name)
        }
    }

    private static func boolFromExtra(_ value: JSONValue?) -> Bool? {
        switch value {
        case .bool(let flag): return flag
        case .int(let number): return number != 0
        case .string(let text):
            switch text.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        default: return nil
        }
    }
}
