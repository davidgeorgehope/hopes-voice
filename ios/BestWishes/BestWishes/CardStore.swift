import Foundation
import Observation
import UIKit

@Observable
final class CardStore {
    /// Probe slugs stripped from the visible board via the same local hide path.
    static let probeSlugs = ["hello-test-probe", "bubble"]

    var cards: [Card] = []
    var grouping = BoardGrouping.empty
    /// Local overlay: slugs hidden from every board/folder view until Unhide.
    var hiddenSlugs: Set<String> = []
    /// Per-child: dimmed on the board and not tappable. Never both hidden and coming soon.
    var comingSoonSlugs: Set<String> = []
    /// Local overlay: ordered `BoardItem.id`s per folder (empty key = root).
    var orderOverlays: [String: [String]] = [:]
    /// Local overlay: display labels keyed by card slug or folder id.
    var labelOverlays: [String: String] = [:]
    var positionOverlays: [String: [String: GridCoord]] = [:]
    var speakOverlays: [String: String] = [:]
    var styleOverlays: [String: CellStyle] = [:]
    /// Per-button "after this word" and optional hold follow-up.
    var followUps: [String: ButtonFollowUp] = [:]
    /// Copied buttons, ready to paste in another folder or profile on this device.
    var clipboard = BoardClipboard(sourceProfile: "")
    /// One-step undo for a multi-select hide, show, color, move, or paste.
    var multiEditUndo: MultiEditUndo?
    var messageBar: MessageBarSettings = .default
    var settings: ProfileSettings = .default
    var importedDocument: BoardImportDocument?
    var importActions: [String: String] = [:]
    var importTargets: [String: String] = [:]
    /// Word cells that also open a board: the word goes on the strip, then the board opens.
    var importWordTargets: [String: String] = [:]
    var importAddToMessage: [String: Bool] = [:]
    /// Spoken slugs, most-recent-first, unique, capped at `recentsLimit`.
    private(set) var recentSlugs: [String] = []
    private(set) var messageHistory: [MessageHistoryItem] = []
    /// Folder ids from root to the open board. Empty means the root board.
    var folderPath: [String] = []
    var isLoading = false
    var isAdding = false
    var addingWord: String?
    var errorMessage: String?
    var banner: String?
    /// Set while a board import is copying its pictures (nil otherwise).
    var importProgress: BoardImportProgress?
    var lastSpokenSlug: String?
    /// Set by sync so it can tell when the board is in use. Not observed by views.
    @ObservationIgnored var onInteraction: (() -> Void)?
    @ObservationIgnored private var lastAcceptedTouch: Date?

    /// Whether a board tap counts, given Ignore repeated taps. An ignored tap does nothing
    /// and does not restart the wait.
    func acceptTouch(at now: Date = Date()) -> Bool {
        let wait = settings.ignoreRepeatSeconds ?? 0
        if wait > 0, let last = lastAcceptedTouch, now.timeIntervalSince(last) < wait {
            return false
        }
        lastAcceptedTouch = now
        return true
    }
    var imageRevision: [String: Int] = [:]
    var strip = SentenceStrip()
    /// Soft / Normal / Loud for the next spoken message. Resets to Normal after Speak.
    var pendingMessageVolume: MessageVolumeLevel = .normal
    /// See `homeLayout`.
    var storedHomeLayout: HomeLayout = .myBoard
    private var makingPendingPictures = false
    /// Saved sentences for the active profile (Phrases page).
    var quickPhrases = QuickPhrases.starters
    /// Caregiver search text. Filter is a view over `currentItems`; not persisted.
    var searchQuery: String = ""
    /// Past search queries for this profile, newest first.
    var recentSearches: [String] = []
    /// Step-by-step "Guide me" walk to a search hit. Session only, not persisted.
    var searchGuide: SearchGuide? = nil
    /// Active kid overlay. Board cards and PECS/MP3 cache are shared.
    private(set) var activeProfile: KidProfile
    /// Last `GET /v1/board` succeeded. Core POST bootstrap only runs after a live fetch.
    private(set) var lastBoardFetchSucceeded = false

    /// True when the current board (root or folder) has nothing to show.
    var showsEmptyBoard: Bool { currentItems.isEmpty }

    var isAtRoot: Bool { folderPath.isEmpty }

    /// Folder name for chrome. `nil` on the root board. Uses the display overlay when set.
    var currentFolderName: String? {
        if let title = importedBoardTitle, !isAtRoot { return title }
        guard let folder = currentFolder else { return nil }
        return displayLabel(for: folder)
    }

    var currentFolder: BoardFolder? {
        guard let id = folderPath.last else { return nil }
        if let folder = grouping.folder(id: id) { return folder }
        if let document = importedDocument,
           let board = document.boards.first(where: { $0.id == id }) {
            return BoardFolder(id: board.id, name: board.title, parentId: nil, memberSlugs: [])
        }
        return nil
    }

    /// Items on the open board after hide, then the local order overlay.
    /// Search does not change this list — Edit reorder and hide read it.
    var currentItems: [BoardItem] {
        if let document = importedDocument, let board = currentImportedBoard(in: document) {
            return board.cells.compactMap { cell in
                if cell.hidden { return nil }
                return boardItem(from: cell)
            }
        }
        let parentId = currentFolder?.id
        if parentId == nil, homeLayout == .coreWords {
            return coreHomeItems
        }
        return Self.applyingOrder(membershipItems(parentId: parentId), saved: orderOverlays[Self.orderKey(folderId: parentId)])
    }

    /// Core-word home, including coming-soon buttons but not hidden ones.
    var coreHomeItems: [BoardItem] {
        coreHomeAllItems.filter { !hiddenSlugs.contains($0.id) }
    }

    /// Every core-word-home seat in fixed order, including hidden and coming-soon buttons,
    /// so later words keep their spots when earlier ones are off the board.
    var coreHomeAllItems: [BoardItem] {
        let folders = grouping.folders(parentId: nil).filter { !isCoreWordsStore($0.id) }
        return CoreWords.items(
            existing: { word in
                cards.first { displayLabel(for: $0).caseInsensitiveCompare(word) == .orderedSame }
            },
            folders: folders
        )
    }

    /// The shared board keeps the core words' pictures in one folder. It backs the Core words
    /// home and is never shown as a folder, so My board stays as the family arranged it.
    func isCoreWordsStore(_ folderId: String) -> Bool {
        !hasImportedBoard && folderId == CoreWords.storeFolderId
    }

    /// Home screen choice for this profile. Only boards that aren't imported offer it.
    var homeLayout: HomeLayout {
        hasImportedBoard ? .myBoard : storedHomeLayout
    }

    func setHomeLayout(_ layout: HomeLayout) {
        storedHomeLayout = layout
        cache.saveHomeLayout(layout, for: activeProfile)
    }

    /// `BoardItem.id`s on the open board, in the order the grid shows.
    var currentItemIDs: [String] { currentItems.map(\.id) }

    /// Current board after the caregiver search filter. Empty query equals `currentItems`.
    var filteredCurrentItems: [BoardItem] {
        Self.filtering(currentItems, query: searchQuery, displayLabel: { displayLabel(for: $0) })
    }

    /// Hidden vocabulary for the caregiver restore list. Sorted by word.
    var hiddenCards: [Card] {
        cards
            .filter { hiddenSlugs.contains($0.slug) }
            .sorted { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
    }

    var hiddenListSlugs: [String] {
        hiddenCards.map(\.slug)
    }

    var currentWordSlugs: [String] {
        currentItems.compactMap {
            if case .word(let card) = $0 { return card.slug }
            return nil
        }
    }

    var currentFolderIds: [String] {
        currentItems.compactMap {
            if case .folder(let folder) = $0 { return folder.id }
            return nil
        }
    }

    /// Core strip in display order. Drawn from the full vocabulary, not `currentItems`,
    /// so opening Food (or any folder) cannot hide the six cores.
    var coreCards: [Card] {
        guard settings.showCoreRow else { return [] }
        return CoreVocabulary.resolved(from: cards)
    }

    var coreSlugs: [String] {
        coreCards.map(\.slug)
    }

    /// Max distinct words on the Recents row: one row of cells, the same width as the core row,
    /// so it fits any screen without scrolling.
    static let recentsLimit = 6

    /// Most recent first, one entry per word, never a core-row word, at most `recentsLimit`.
    /// Applied when a word is spoken, when Recents are read from disk and when they are saved,
    /// so a file written by an older version (8 entries, core words) is trimmed on load.
    nonisolated static func sanitizedRecents(_ slugs: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for slug in slugs where !slug.isEmpty && !CoreVocabulary.slugs.contains(slug) {
            guard seen.insert(slug).inserted else { continue }
            result.append(slug)
            if result.count == recentsLimit { break }
        }
        return result
    }

    /// Recents in display order (most recent first). Missing vocabulary is skipped.
    var recentCards: [Card] {
        guard settings.showRecents else { return [] }
        let found = recentSlugs.compactMap { slug in
            cards.first { $0.slug == slug }
        }.filter { !CoreVocabulary.matches($0) }
        return Array(found.prefix(Self.recentsLimit))
    }

    let api: APIClient
    let cache: AssetCache
    private let player: SpeechPlayer
    @ObservationIgnored let thumbnails: ThumbnailCache
    @ObservationIgnored private var pendingThumbnailSlugs: Set<String> = []
    @ObservationIgnored private var thumbnailFlushScheduled = false
    @ObservationIgnored private var pendingBoardETags: [String: String] = [:]
    @ObservationIgnored private var didRevalidateAssets = false

    init(
        api: APIClient = .shared,
        cache: AssetCache = .shared,
        player: SpeechPlayer = .shared,
        profile: KidProfile = .child1,
        thumbnails: ThumbnailCache = .shared
    ) {
        self.api = api
        self.cache = cache
        self.player = player
        self.thumbnails = thumbnails
        self.activeProfile = profile
        grouping = cache.loadGrouping() ?? .empty
        hiddenSlugs = cache.loadHiddenSlugs(for: profile)
        comingSoonSlugs = cache.loadComingSoonSlugs(for: profile)
        orderOverlays = cache.loadOrderOverlays(for: profile)
        labelOverlays = cache.loadLabelOverlays(for: profile)
        positionOverlays = cache.loadPositionOverlays(for: profile)
        speakOverlays = cache.loadSpeakOverlays(for: profile)
        styleOverlays = cache.loadStyleOverlays(for: profile)
        followUps = cache.loadFollowUps(for: profile)
        settings = cache.loadProfileSettings(for: profile)
        messageBar = cache.loadMessageBarSettings(for: profile)
        recentSlugs = Self.sanitizedRecents(cache.loadRecents(for: profile))
        messageHistory = cache.loadMessageHistory(for: profile)
        storedHomeLayout = cache.loadHomeLayout(for: profile)
        quickPhrases = cache.loadQuickPhrases(for: profile)
        recentSearches = cache.loadRecentSearches(for: profile)
        folderPath = clampedFolderPath(cache.loadFolderPath(for: profile))
        loadImportedBoardIfPresent()
        if hasImportedBoard {
            let cached = cache.loadCachedCards()
            if !cached.isEmpty { cards = cached }
            messageBar = settings.messageBar
        }
    }

    /// Re-read this profile's hide, order, label, position, spoken-text, color and follow-up overlays.
    /// Sync calls this after it writes an update from another device.
    func reloadOverlaysFromDisk() {
        hiddenSlugs = cache.loadHiddenSlugs(for: activeProfile)
        comingSoonSlugs = cache.loadComingSoonSlugs(for: activeProfile)
        orderOverlays = cache.loadOrderOverlays(for: activeProfile)
        labelOverlays = cache.loadLabelOverlays(for: activeProfile)
        positionOverlays = cache.loadPositionOverlays(for: activeProfile)
        speakOverlays = cache.loadSpeakOverlays(for: activeProfile)
        styleOverlays = cache.loadStyleOverlays(for: activeProfile)
        followUps = cache.loadFollowUps(for: activeProfile)
        folderPath = clampedFolderPath(folderPath)
        messageHistory = cache.loadMessageHistory(for: activeProfile)
    }

    /// Replace this device's boards, edits, on-device pictures, and settings (every profile)
    /// with a backup. The whole file is checked first, so a bad file changes nothing.
    @discardableResult
    func restoreBackup(_ data: Data, defaults: UserDefaults = .standard) throws -> VocabularyBackup {
        let backup = try VocabularyBackupIO.decode(data)
        let hadImport = hasImportedBoard
        VocabularyBackupIO.writeFiles(backup, cache: cache, defaults: defaults)
        let saved = backup.profiles[activeProfile.fileKey]
        if let raw = cache.loadImportedBoard(for: activeProfile), let document = try? BoardImport.decode(raw) {
            applyImportedDocument(document, raw: raw)
        } else if hadImport {
            clearImportedBoard()
        }
        if let saved {
            // Importing and clearing reset these; put the backup's versions back.
            SyncPlanner.writeOverlays(saved.doc.overlays, cache: cache, profile: activeProfile)
            cache.saveProfileSettings(saved.settings, for: activeProfile)
            cache.saveMessageBarSettings(saved.messageBar, for: activeProfile)
            saved.doc.images.keys.forEach(bumpImage)
        }
        reloadOverlaysFromDisk()
        settings = cache.loadProfileSettings(for: activeProfile)
        messageBar = hasImportedBoard ? settings.messageBar : cache.loadMessageBarSettings(for: activeProfile)
        applyVoiceSettings()
        recentSlugs = Self.sanitizedRecents(cache.loadRecents(for: activeProfile))
        messageHistory = cache.loadMessageHistory(for: activeProfile)
        quickPhrases = cache.loadQuickPhrases(for: activeProfile)
        recentSearches = cache.loadRecentSearches(for: activeProfile)
        strip.clear()
        banner = "Restored the backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))."
        return backup
    }

    /// Everything on this device as one backup file.
    func makeBackupData(defaults: UserDefaults = .standard) throws -> Data {
        try VocabularyBackupIO.encode(VocabularyBackupIO.make(cache: cache, defaults: defaults))
    }

    /// Same path the caregiver profile switcher uses. Reloads this profile's
    /// hide list, order, labels, recents, and folder path. Clears the sentence strip.
    /// Recents are not wiped. Does not refetch the server board or touch cached PECS/MP3 files.
    func switchToProfile(_ profile: KidProfile) {
        guard profile != activeProfile else { return }
        activeProfile = profile
        reloadOverlaysFromDisk()
        settings = cache.loadProfileSettings(for: profile)
        messageBar = cache.loadMessageBarSettings(for: profile)
        recentSlugs = Self.sanitizedRecents(cache.loadRecents(for: profile))
        messageHistory = cache.loadMessageHistory(for: profile)
        storedHomeLayout = cache.loadHomeLayout(for: profile)
        quickPhrases = cache.loadQuickPhrases(for: profile)
        recentSearches = cache.loadRecentSearches(for: profile)
        folderPath = clampedFolderPath(cache.loadFolderPath(for: profile))
        loadImportedBoardIfPresent()
        if hasImportedBoard {
            let cached = cache.loadCachedCards()
            if !cached.isEmpty { cards = cached }
            grouping = cache.loadGrouping() ?? grouping
            messageBar = settings.messageBar
        }
        strip.clear()
        lastSpokenSlug = nil
        applyProbeHides()
    }

    func bootstrap() async {
        if ProcessInfo.processInfo.arguments.contains("-UIEmptyBoard") {
            cards = []
            grouping = .empty
            folderPath = []
            return
        }
        let cached = cache.loadCachedCards()
        if !cached.isEmpty {
            cards = cached
        } else if !hasImportedBoard, cache.loadBoard(folderId: nil) != nil {
            // The saved cards index is gone or unreadable, but the last server board is on disk: show it
            // now instead of an empty board until the network answers (#156).
            applySavedBoardSnapshots()
        } else {
            seedStarterPackIfNew()
        }
        applyProbeHides()
        prefetchThumbnails()
        // After the first frame: pay the one-time audio costs now, silently, so the first tap is quick.
        player.launchWarmUp(sampleAudio: warmUpSampleAudio())
        if KokoroRuntime.isSelected(settings.voice) { KokoroRuntime.warmUp() }
        if hasImportedBoard { return }
        await refresh()
        await ensureCoreVocabulary()
    }

    /// A real cached clip for the warm-up to load, so the codec the taps use is the one warmed.
    private func warmUpSampleAudio() -> URL? {
        for card in cards.prefix(40) where cache.hasAudio(card.slug) { return cache.audioURL(for: card.slug) }
        return nil
    }

    /// A brand-new install shows the bundled starter words (pictures and voices) right away,
    /// online or not. Never runs on an install that already has a board or an imported one.
    func seedStarterPackIfNew(identity: InstallIdentity = .shared, bundle: Bundle = .main) {
        // Only the app's real cache; tests that bring their own cache start empty on purpose.
        guard identity.seed == .starter, !hasImportedBoard, cards.isEmpty,
              cache.rootURL.standardizedFileURL == AssetCache.defaultRootURL.standardizedFileURL,
              cache.loadBoard(folderId: nil) == nil,
              let board = StarterPack.board(in: bundle) else { return }
        let ready = Set(StarterPack.installAssets(for: board, into: cache, bundle: bundle))
        let items = board.items.filter { ready.contains($0.slug) }
        guard !items.isEmpty else { return }
        let starter = BoardResponse(items: items, folderId: nil, count: items.count)
        applyBoard(starter)
        cache.saveBoard(starter)
        persistSnapshot()
        // New installs open on the core-word home: the starter words in their fixed spots.
        setHomeLayout(.coreWords)
    }

    /// Tests and launch-arg hooks seed the same tree the UI navigates.
    func seedLocalBoard(cards: [Card], folders: [BoardFolder]) {
        self.cards = cards
        grouping = BoardGrouping(folders: folders)
        folderPath = []
        cache.saveCards(cards)
        cache.saveGrouping(grouping)
        persistFolderPath()
        prefetchThumbnails()
    }

    func refresh() async {
        if hasImportedBoard { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            // Always already on screen from the cached snapshot. This only asks the server
            // whether anything changed (If-None-Match); a 304 costs one tiny round trip.
            let folderId = folderPath.last
            switch try await fetchBoardIfChanged(folderId: folderId) {
            case .updated(let board):
                applyBoard(board)
            case .unchanged:
                break
            }
            applyProbeHides()
            lastBoardFetchSucceeded = true
            if !cache.loadPendingPictures().isEmpty {
                Task { await makePendingPictures() }
            }
            if isAtRoot {
                await prefetchChildBoards()
            }
            await prefetchAssets()
        } catch {
            lastBoardFetchSucceeded = false
            // A failed GET changes nothing here: the board is only applied after a successful fetch, so a
            // warm board and its on-device assets stay. Putting back a copy taken when this refresh started
            // would undo what a refresh that started later already applied (#153).
            if cards.isEmpty && grouping.folders.isEmpty {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } else {
                banner = "Offline — showing saved cards."
            }
        }
    }

    @discardableResult
    func addWord(_ raw: String, hint: String? = nil, imageFrom: String? = nil) async -> Card? {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return nil }
        isAdding = true
        addingWord = word
        errorMessage = nil
        banner = imageFrom == nil ? "Making a picture and voice for “\(word)”…" : "Making a voice for “\(word)”…"
        defer {
            isAdding = false
            addingWord = nil
        }
        do {
            let card = try await api.createCard(word: word, folderId: currentFolder?.id, hint: hint, imageFrom: imageFrom)
            integrateNewCard(card)
            await cache.ensureAssets(for: card, api: api)
            bumpImage(card.slug)
            banner = "“\(card.word)” is on the board."
            preview(card)
            await refresh()
            return card
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            banner = nil
            return nil
        }
    }

    @discardableResult
    func addFolder(_ raw: String) async -> BoardFolder? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        isAdding = true
        errorMessage = nil
        banner = "Making a folder named “\(name)”…"
        defer { isAdding = false }
        do {
            let folder = try await api.createFolder(name: name)
            upsertFolder(folder.asFolder(parentId: folderPath.last))
            persistSnapshot()
            banner = "Folder “\(folder.displayName)” is on the board."
            await refresh()
            return folder.asFolder(parentId: folderPath.last)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            banner = nil
            return nil
        }
    }

    /// Server Delete (forever). Not Hide. Clears this slug's on-device assets, then refreshes.
    func deleteCardAfterConfirm(_ slug: String) async {
        guard !slug.isEmpty else { return }
        errorMessage = nil
        do {
            try await api.deleteCard(slug: slug)
            cache.removeAssets(for: slug)
            cards.removeAll { $0.slug == slug }
            hiddenSlugs.remove(slug)
            persistHidden()
            var next = grouping
            next.remove(slug: slug)
            grouping = next
            persistSnapshot()
            await refresh()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Server delete folder. Children move to root on the server, then we refresh.
    func deleteFolderAfterConfirm(_ slug: String) async {
        guard !slug.isEmpty else { return }
        errorMessage = nil
        do {
            try await api.deleteFolder(slug: slug)
            if folderPath.contains(slug) {
                folderPath.removeAll()
                persistFolderPath()
            }
            var next = grouping
            next.removeFolder(id: slug)
            grouping = next
            cache.removeAddedFolderShare(id: slug)
            persistSnapshot()
            await refresh()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// A finger just landed on this word. Get its voice ready so the lift plays at once.
    func touchDown(on card: Card) {
        guard messageBar.speakOnTap else { return }
        player.prepare(card: card, cache: cache)
    }

    func tap(_ card: Card) {
        PerfTrace.settle("tap")
        let t0 = CACurrentMediaTime()
        onInteraction?()
        strip.append(card)
        let t1 = CACurrentMediaTime()
        if messageBar.speakOnTap {
            preview(card)
        }
        let t2 = CACurrentMediaTime()
        recordSpoken(slugs: [card.slug])
        let t3 = CACurrentMediaTime()
        SpeakTrace.log(String(format: "perf stage tap.sync strip=%.1f preview=%.1f recents=%.1f", (t1 - t0) * 1000, (t2 - t1) * 1000, (t3 - t2) * 1000))
    }

    /// Long-press word forms: put this form of the word on the message bar and say it.
    /// The chip keeps the button's picture; the form is spoken with the device voice.
    func tapForm(_ card: Card, form: String) {
        onInteraction?()
        let base = displayLabel(for: card)
        let text = form == base ? nil : form
        strip.append(card, text: text)
        if messageBar.speakOnTap {
            lastSpokenSlug = card.slug
            speakWithPendingVolume {
                player.speak(card: card, spokenText: text ?? speakText(for: card), cache: cache, api: api)
            }
        }
        recordSpoken(slugs: [card.slug])
    }

    /// Forms for a word already on the message bar. Typed words and phrases have none.
    func wordForms(forChip chip: SentenceChip) -> [String] {
        guard !Self.isTextChip(chip.card.slug) else { return [] }
        return wordForms(for: chip.card)
    }

    /// Long-press a word on the message bar and pick another form: the chip changes in
    /// place (same picture), and the new form is said so the child hears the change.
    func changeChipForm(_ chipID: UUID, form: String) {
        guard let chip = strip.chips.first(where: { $0.id == chipID }) else { return }
        onInteraction?()
        let base = displayLabel(for: chip.card)
        let text = form == base ? nil : form
        strip.setText(text, forChip: chipID)
        if messageBar.speakOnTap {
            speakWithPendingVolume {
                player.speak(card: chip.card, spokenText: text ?? speakText(for: chip.card), cache: cache, api: api)
            }
        }
    }

    /// What a message-bar chip shows.
    func chipLabel(_ chip: SentenceChip) -> String {
        chip.text ?? displayLabel(for: chip.card)
    }

    /// Forms offered on long-press for a word button (the word itself first).
    func wordForms(for card: Card) -> [String] {
        wordFormLayout(for: card).flatMap(\.forms)
    }

    func wordFormLayout(for card: Card) -> [WordForms.Row] {
        WordForms.layout(
            for: displayLabel(for: card),
            as: wordClass(for: card),
            kinds: settings.wordFormKinds,
            verbLevel: settings.resolvedVerbFormLevel,
            agreeingPronoun: lastPronounOnBar
        )
    }

    /// Last pronoun on the message bar, if there is one, so verb forms can match "I" / "he".
    var lastPronounOnBar: String? {
        for chip in strip.chips.reversed() {
            let label = chipLabel(chip)
            if WordForms.isPronoun(label) { return label }
        }
        return nil
    }

    func wordFormLayout(forChip chip: SentenceChip) -> [WordForms.Row] {
        guard !Self.isTextChip(chip.card.slug) else { return [] }
        return wordFormLayout(for: chip.card)
    }

    /// Speak a form without adding it (Preview in the forms popup).
    func previewForm(_ card: Card, form: String) {
        speakWithPendingVolume {
            player.speak(card: card, spokenText: form, cache: cache, api: api)
        }
    }

    func setPreviewWordForms(_ on: Bool) {
        var next = settings
        next.previewWordForms = on ? true : nil
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
    }

    func setButtonContent(_ mode: ButtonContentMode) {
        var next = settings
        next.buttonContent = mode == .pictureAndWord ? nil : mode
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
    }

    func setButtonTextSize(_ size: ButtonTextSize) {
        var next = settings
        next.buttonTextSize = size == .medium ? nil : size
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
    }

    func setButtonWordAbove(_ on: Bool) {
        var next = settings
        next.buttonWordAbove = on
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
    }

    // MARK: Keyboard page

    /// Message-bar chips for typed words use this slug prefix. They have no picture or
    /// recording, are spoken with the device voice, and are kept out of Recents.
    static let typedSlugPrefix = "typed:"
    static let phraseSlugPrefix = "phrase:"

    /// Message-bar chips that are text only (typed words, saved phrases): no button, no recording.
    static func isTextChip(_ slug: String) -> Bool {
        slug.hasPrefix(typedSlugPrefix) || slug.hasPrefix(phraseSlugPrefix)
    }

    /// Pictures for a phrase from the buttons on the board (any folder).
    func pictureCards(forPhrase phrase: String) -> [Card] {
        QuickPhrases.pictureCards(for: phrase) { word in
            cards.first { !hiddenSlugs.contains($0.slug) && displayLabel(for: $0).caseInsensitiveCompare(word) == .orderedSame }
        }
    }

    /// The card whose picture a message-bar chip shows. A phrase chip shows its last
    /// pictured word ("I need help" → help); anything else shows its own card.
    func pictureCard(forChip chip: SentenceChip) -> Card {
        guard chip.card.slug.hasPrefix(Self.phraseSlugPrefix), let text = chip.text else { return chip.card }
        return pictureCards(forPhrase: text).last ?? chip.card
    }

    /// Phrases page: say a saved sentence right away.
    func speakPhrase(_ phrase: String) {
        onInteraction?()
        speakWithPendingVolume {
            player.speakText(phrase)
        }
        recordSpokenMessage(parts: [MessageHistoryItem.Part(slug: Self.phraseSlugPrefix + phrase.lowercased(), text: phrase)])
    }

    /// Phrases page: put the whole sentence on the message bar as one chip.
    func addPhraseToMessageBar(_ phrase: String) {
        onInteraction?()
        strip.append(Card(word: "", slug: Self.phraseSlugPrefix + phrase.lowercased(), imageURL: "", audioURL: ""), text: phrase)
    }

    /// The message bar as one sentence, as Speak would say it.
    var messageBarText: String {
        QuickPhrases.clean(strip.chips.map { $0.text ?? speakText(for: $0.card) }.joined(separator: " "))
    }

    @discardableResult
    func saveQuickPhrase(_ text: String) -> Bool {
        var phrases = quickPhrases
        guard phrases.add(text) else { return false }
        quickPhrases = phrases
        cache.saveQuickPhrases(phrases, for: activeProfile)
        return true
    }

    func deleteQuickPhrase(_ phrase: String) {
        quickPhrases.remove(phrase)
        cache.saveQuickPhrases(quickPhrases, for: activeProfile)
    }

    func keyboardPredictor() -> WordPredictor {
        WordPredictor(
            boardWords: cards.map { displayLabel(for: $0) },
            history: cache.loadKeyboardHistory(for: activeProfile)
        )
    }

    /// Speak button on the keyboard page. Typed words join the message bar first.
    func speakTyped(_ text: String) {
        onInteraction?()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            speakStrip()
            return
        }
        addTypedToMessageBar(text)
        speakWithPendingVolume {
            player.speakText(trimmed)
        }
    }

    /// Quiet cue while typing (letter, word, sentence, or punctuation name).
    func speakTypingCue(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onInteraction?()
        speakWithPendingVolume(consume: false) {
            player.speakText(trimmed)
        }
    }

    func stopSpeaking() {
        player.stop()
    }

    /// Apply Soft / Normal / Loud to the next playback. Resets to Normal afterwards unless `consume` is false.
    private func speakWithPendingVolume(consume: Bool = true, _ work: () -> Void) {
        player.playbackVolume = settings.showsMessageVolume ? pendingMessageVolume.output : 1
        work()
        if consume, settings.showsMessageVolume {
            pendingMessageVolume = .normal
        }
    }

    /// "Add to bar": each typed word becomes its own message-bar chip.
    func addTypedToMessageBar(_ text: String) {
        onInteraction?()
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return }
        for word in words {
            let shown = WordPredictor.shown(word)
            // A word that already has a button uses it: same picture, same recorded voice.
            if let card = cards.first(where: { displayLabel(for: $0).caseInsensitiveCompare(shown) == .orderedSame }) {
                strip.append(card)
            } else {
                strip.append(Card(word: "", slug: Self.typedSlugPrefix + shown.lowercased(), imageURL: "", audioURL: ""), text: shown)
            }
        }
        learnTyped(text)
    }

    private func learnTyped(_ text: String) {
        var history = cache.loadKeyboardHistory(for: activeProfile)
        history.learn(text)
        cache.saveKeyboardHistory(history, for: activeProfile)
    }

    /// Same path a grid word cell uses. Core-row buttons call this.
    func tapCore(_ card: Card) {
        onInteraction?()
        tap(card)
        applyAfterWord(for: card.slug)
    }

    /// Same path a board/core tap uses: append to the strip and play cached MP3.
    func tapRecent(_ card: Card) {
        onInteraction?()
        tap(card)
        applyAfterWord(for: card.slug)
    }

    /// Every button needs a picture: a word added offline is queued, and made for real here.
    func queuePictureForLater(word: String, folderId: String?) {
        var pending = cache.loadPendingPictures()
        guard !pending.contains(where: { $0.word.caseInsensitiveCompare(word) == .orderedSame }) else { return }
        pending.append(PendingPicture(word: word, folderId: folderId))
        cache.savePendingPictures(pending)
    }

    /// Ask the server for each queued word's picture and voice. A word that still fails stays queued.
    func makePendingPictures() async {
        guard !makingPendingPictures else { return }
        makingPendingPictures = true
        defer { makingPendingPictures = false }
        for item in cache.loadPendingPictures() {
            do {
                let card = try await api.createCard(word: item.word, folderId: item.folderId)
                upsert(card)
                var next = grouping
                next.add(slug: card.slug, to: item.folderId)
                grouping = next
                persistSnapshot()
                cache.savePendingPictures(cache.loadPendingPictures().filter { $0 != item })
                await cache.ensureAssets(for: card, api: api)
                bumpImage(card.slug)
            } catch {
                continue
            }
        }
    }

    /// After a successful live GET, POST any core that is not already a server card
    /// to **root** (`{ "word" }` — no `folder_id`). Prefer cards already loaded.
    func ensureCoreVocabulary() async {
        guard lastBoardFetchSucceeded else { return }
        var missing = CoreVocabulary.missing(from: cards)
        guard !missing.isEmpty else { return }

        do {
            let remote = try await api.fetchCards()
            for card in remote where CoreVocabulary.matches(card) {
                if cards.contains(where: { $0.slug == card.slug }) { continue }
                upsert(card)
            }
            persistSnapshot()
        } catch {
            // Fall through to POST for whatever is still missing.
        }

        missing = CoreVocabulary.missing(from: cards)
        for entry in missing {
            do {
                let card = try await api.createCard(word: entry.word, folderId: nil)
                upsert(card)
                persistSnapshot()
                await cache.ensureAssets(for: card, api: api)
                bumpImage(card.slug)
            } catch {
                if case APIError.http(409, _) = error {
                    await mergeRemoteCores()
                }
                // Do not surface a board-blocking error: cores are a bootstrap, not Add.
            }
        }
    }

    private func mergeRemoteCores() async {
        do {
            let remote = try await api.fetchCards()
            for card in remote where CoreVocabulary.matches(card) {
                upsert(card)
            }
            persistSnapshot()
        } catch {
            // Keep whatever we already have.
        }
    }

    /// Same path the board cells use: words append, folders navigate.
    func select(_ item: BoardItem) {
        guard !isComingSoon(item.id) else { return }
        onInteraction?()
        if selectImported(item) { return }
        switch item {
        case .word(let card):
            tap(card)
            applyAfterWord(for: card.slug)
        case .folder(let folder):
            openFolder(folder)
        }
    }

    func openFolder(_ folder: BoardFolder) {
        onInteraction?()
        openFolder(id: folder.id)
    }

    func openFolder(id: String) {
        onInteraction?()
        let stripped = id.hasPrefix("folder:") ? String(id.dropFirst("folder:".count)) : id
        let resolved = importTargets[id] ?? importTargets[stripped] ?? stripped
        let exists = grouping.folder(id: resolved) != nil
            || (importedDocument?.boards.contains(where: { $0.id == resolved }) ?? false)
        guard exists else { return }
        if importedDocument?.profile.homeBoard == resolved {
            goHome()
            return
        }
        if folderPath.last == resolved { return }
        PerfTrace.settle("nav-open")
        folderPath.append(resolved)
        persistFolderPath()
        prerenderNeuralVoice()
    }

    func goBack() {
        onInteraction?()
        guard !folderPath.isEmpty else { return }
        PerfTrace.settle("nav-back")
        folderPath.removeLast()
        persistFolderPath()
        prerenderNeuralVoice()
    }

    func goHome() {
        PerfTrace.settle("nav-home")
        onInteraction?()
        folderPath.removeAll()
        persistFolderPath()
        prerenderNeuralVoice()
    }

    /// Same path the Edit confirm button uses. Local only — no DELETE/PATCH.
    func hideAfterConfirm(_ slug: String) {
        setVisibility(.hidden, of: slug)
    }

    /// Same path the Hidden list Unhide button uses.
    func unhide(_ slug: String) {
        setVisibility(.shown, of: slug)
    }

    /// Same path Edit drag uses. Local overlay only — no order API.
    func reorderCurrentItems(ids: [String]) {
        orderOverlays[Self.orderKey(folderId: currentFolder?.id)] = ids
        persistOrder()
    }

    /// Same path a drop-on-cell uses while dragging in Edit.
    func moveCurrentItem(id: String, before targetId: String) {
        var ids = currentItemIDs
        guard let from = ids.firstIndex(of: id),
              ids.contains(targetId),
              id != targetId else { return }
        let key = currentFolderKey
        if var folderMap = positionOverlays[key],
           let origin = folderMap[id],
           let destCoord = folderMap[targetId] {
            folderMap[id] = destCoord
            folderMap[targetId] = origin
            positionOverlays[key] = folderMap
            persistPositions()
        }
        ids.remove(at: from)
        let dest = ids.firstIndex(of: targetId) ?? ids.endIndex
        ids.insert(id, at: dest)
        reorderCurrentItems(ids: ids)
    }

    /// Same path Edit rename Save uses. Empty string clears the overlay.
    /// Local only — does not PATCH `/v1/cards`.
    func setDisplayLabel(_ raw: String, for slug: String) {
        guard !slug.isEmpty else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            labelOverlays.removeValue(forKey: slug)
        } else {
            labelOverlays[slug] = trimmed
        }
        persistLabels()
    }

    /// Same path the search field and `-SearchQuery` launch hook use.
    func setSearchQuery(_ raw: String) {
        searchQuery = raw
    }

    /// Grid and strip chip label. Overlay if set, otherwise server `word`.
    func displayLabel(for card: Card) -> String {
        displayLabel(slug: card.slug, fallback: card.word)
    }

    /// Grid and folder-chrome label. Overlay if set, otherwise server `name`.
    func displayLabel(for folder: BoardFolder) -> String {
        displayLabel(slug: folder.id, fallback: folder.name)
    }

    func displayLabel(for item: BoardItem) -> String {
        switch item {
        case .word(let card):
            return displayLabel(for: card)
        case .folder(let folder):
            return displayLabel(for: folder)
        }
    }

    /// Hide probe cards through the same persist path when they exist on the board.
    func applyProbeHides() {
        for slug in Self.probeSlugs where cards.contains(where: { $0.slug == slug }) {
            hideAfterConfirm(slug)
        }
    }

    /// After a successful POST, put the card in the vocabulary and on the current board.
    func integrateNewCard(_ card: Card) {
        upsert(card)
        var next = grouping
        next.add(slug: card.slug, to: currentFolder?.id)
        grouping = next
        persistSnapshot()
    }

    func applyVoiceSettings() {
        player.voiceSettings = settings.voice
        prerenderNeuralVoice()
    }

    func preview(_ card: Card) {

        lastSpokenSlug = card.slug
        speakWithPendingVolume {
            player.speak(card: card, spokenText: speakText(for: card), cache: cache, api: api)
        }
        Task { await cache.ensureAssets(for: card, api: api) }
    }

    func speakStrip() {
        PerfTrace.settle("speak-button")
        onInteraction?()
        guard !strip.isEmpty else { return }
        lastSpokenSlug = strip.cards.first?.slug
        let texts = strip.chips.map { $0.text ?? speakText(for: $0.card) }
        speakWithPendingVolume {
            player.speakSequence(strip.cards, spokenTexts: texts, cache: cache, api: api)
        }
        recordSpoken(slugs: strip.cards.map(\.slug).filter { !Self.isTextChip($0) })
        recordSpokenMessage(from: strip.chips)
        if messageBar.clearAfterSpeak {
            clearStrip()
        }
    }

    /// The child tapped the message bar itself: say the sentence when Tap bar to speak is on.
    func tapBar() {
        guard messageBar.speakOnBarTap, !strip.isEmpty else { return }
        speakStrip()
    }

    func backspaceStrip() {
        onInteraction?()
        strip.backspace()
    }

    func clearStrip() {
        onInteraction?()
        strip.clear()
        lastSpokenSlug = nil
    }

    func appendSlugsFromBoard(_ slugs: [String]) {
        onInteraction?()
        for slug in slugs {
            if let card = cards.first(where: { $0.slug == slug }) {
                strip.append(card)
            }
        }
    }

    /// Trimmed, downsampled picture for a card, from memory only. `nil` while it is still
    /// loading in the background; the grid redraws when it lands (see `thumbnailDidLoad`).
    func image(for card: Card) -> UIImage? {
        thumbnail(slug: card.slug)
    }

    func image(for folder: BoardFolder) -> UIImage? {
        thumbnail(slug: folder.id)
    }

    private func thumbnail(slug: String) -> UIImage? {
        thumbnails.thumbnail(for: cache.imageURL(for: slug)) { [weak self] in
            Task { @MainActor in self?.thumbnailDidLoad(slug) }
        }
    }

    /// Several pictures usually land together. Redraw once per burst, not once per picture.
    private func thumbnailDidLoad(_ slug: String) {
        pendingThumbnailSlugs.insert(slug)
        guard !thumbnailFlushScheduled else { return }
        thumbnailFlushScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self else { return }
            self.thumbnailFlushScheduled = false
            let slugs = self.pendingThumbnailSlugs
            self.pendingThumbnailSlugs = []
            var next = self.imageRevision
            for slug in slugs { next[slug, default: 0] += 1 }
            self.imageRevision = next
        }
    }

    /// Start decoding pictures for the cards on screen and the core row before they are drawn.
    func prefetchThumbnails(limit: Int = 60) {
        var slugs: [String] = coreCards.map(\.slug)
        for item in currentItems.prefix(limit) {
            switch item {
            case .word(let card): slugs.append(card.slug)
            case .folder(let folder): slugs.append(folder.id)
            }
        }
        thumbnails.prefetch(slugs.map { cache.imageURL(for: $0) })
    }

    /// Remote fallback only while nothing is on disk. With a cached picture the grid waits for
    /// the background thumbnail instead of starting a network fetch.
    func remoteImageURL(for card: Card) -> URL? {
        guard !cache.hasImage(card.slug) else { return nil }
        return api.absoluteURL(for: card.imageURL)
    }

    func remoteImageURL(for folder: BoardFolder) -> URL? {
        guard let path = folder.imageURL, !path.isEmpty, !cache.hasImage(folder.id) else { return nil }
        return api.absoluteURL(for: path)
    }

    /// Apply a successful CONTRACT board payload as the source of truth for that folder.
    func applyBoard(_ board: BoardResponse) {
        let parentId = board.folderId
        var nextCards = Dictionary(uniqueKeysWithValues: cards.map { ($0.slug, $0) })
        var nextFolders = Dictionary(uniqueKeysWithValues: grouping.folders.map { ($0.id, $0) })

        var wordSlugs: [String] = []
        var folderSlugs: [String] = []

        for item in board.items {
            switch item.kind {
            case .folder:
                folderSlugs.append(item.slug)
                nextFolders[item.slug] = item.asFolder(parentId: parentId)
            case .word:
                wordSlugs.append(item.slug)
                nextCards[item.slug] = item.asCard()
            }
        }

        if let parentId {
            if var folder = nextFolders[parentId] {
                folder.memberSlugs = wordSlugs
                nextFolders[parentId] = folder
            }
            let previousMembers = grouping.folder(id: parentId)?.memberSlugs ?? []
            for slug in previousMembers where !wordSlugs.contains(slug) {
                nextCards.removeValue(forKey: slug)
            }
            for (id, folder) in nextFolders where folder.parentId == parentId && !folderSlugs.contains(id) {
                nextFolders.removeValue(forKey: id)
            }
        } else {
            let previousRoot = cards
                .map(\.slug)
                .filter { !grouping.allMemberSlugs.contains($0) }
            for slug in previousRoot where !wordSlugs.contains(slug) {
                nextCards.removeValue(forKey: slug)
            }
            for (id, folder) in nextFolders where folder.parentId == nil && !folderSlugs.contains(id) {
                nextFolders.removeValue(forKey: id)
            }
        }

        cards = nextCards.values.sorted { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
        grouping = BoardGrouping(folders: Array(nextFolders.values))
        folderPath = clampedFolderPath(folderPath)
        persistSnapshot()
        persistFolderPath()
        cache.saveBoard(board)
        cache.saveBoardETag(pendingBoardETags.removeValue(forKey: parentId ?? ""), folderId: parentId)
        mergeAddedFolderShares()
    }

    /// Put folders added from a share back after a server refresh, which would otherwise drop them.
    func mergeAddedFolderShares() {
        let added = cache.loadAddedFolderShare()
        guard !added.folders.isEmpty else { return }
        var changed = false
        for card in added.cards where !cards.contains(where: { $0.slug == card.slug }) {
            upsert(card)
            changed = true
        }
        for (slug, label) in added.labels where labelOverlays[slug] == nil {
            labelOverlays[slug] = label
            changed = true
        }
        for folder in added.folders where grouping.folder(id: folder.id) == nil {
            upsertFolder(folder)
            changed = true
        }
        if changed {
            persistSnapshot()
            persistLabels()
        }
    }

    func clearAddedFolderShares() {
        cache.clearAddedFolderShare()
    }

    private func upsert(_ card: Card) {
        if let idx = cards.firstIndex(where: { $0.slug == card.slug }) {
            cards[idx] = card
        } else {
            cards.append(card)
            cards.sort { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
        }
    }

    private func upsertFolder(_ folder: BoardFolder) {
        var next = grouping
        if let idx = next.folders.firstIndex(where: { $0.id == folder.id }) {
            next.folders[idx] = folder
        } else {
            next.folders.append(folder)
        }
        grouping = next
    }

    func persistSnapshot() {
        cache.saveCards(cards)
        cache.saveGrouping(grouping)
    }

    /// One folder (and folders inside it) for the system share sheet.
    func makeFolderShare(
        folderId: String? = nil,
        includeFamilyPhotos: Bool = true,
        includeAppPictures: Bool = true,
        includeRecordings: Bool = true
    ) throws -> FolderShare {
        guard let id = folderId ?? currentFolder?.id else { throw FolderShareError.folderNotFound }
        return try FolderShareIO.make(
            folderId: id,
            grouping: grouping,
            cards: cards,
            cache: cache,
            labels: labelOverlays,
            includeFamilyPhotos: includeFamilyPhotos,
            includeAppPictures: includeAppPictures,
            includeRecordings: includeRecordings
        )
    }

    /// Add a shared folder to this board. Existing buttons keep their pictures and labels.
    /// New folder ids are always used so adding the same file twice cannot overwrite the first copy.
    @discardableResult
    func applyFolderShare(_ share: FolderShare, underParent parentId: String? = nil) throws -> String {
        try FolderShareIO.validate(share)
        guard let root = share.folders.first else { throw FolderShareError.notAFolderShare }
        var idMap: [String: String] = [:]
        for folder in share.folders {
            idMap[folder.id] = "folder-" + UUID().uuidString
        }
        for card in share.cards {
            let already = cards.contains(where: { $0.slug == card.slug })
            if !already {
                upsert(card)
                if let label = share.labels[card.slug] {
                    labelOverlays[card.slug] = label
                }
                if let sha = share.pictureSHA[card.slug], let data = share.pictures[sha] {
                    let family = share.pictureKinds[card.slug] == .familyPhoto
                    cache.writeImageData(data, for: card.slug, familyPhoto: family)
                }
                if let sha = share.recordingSHA[card.slug], let data = share.recordings[sha] {
                    cache.writeRecordedVoice(data, for: card.slug)
                }
            }
        }
        var rootNewId = idMap[root.id] ?? "folder-" + UUID().uuidString
        for folder in share.folders {
            let newId = idMap[folder.id] ?? "folder-" + UUID().uuidString
            let parent = folder.parentId.flatMap { idMap[$0] } ?? parentId
            upsertFolder(
                BoardFolder(
                    id: newId,
                    name: folder.name,
                    parentId: parent,
                    memberSlugs: folder.memberSlugs,
                    imageURL: folder.imageURL
                )
            )
            if let sha = share.pictureSHA[folder.id], let data = share.pictures[sha] {
                let family = share.pictureKinds[folder.id] == .familyPhoto
                cache.writeImageData(data, for: newId, familyPhoto: family)
            }
        }
        let addedFolders = share.folders.map { folder in
            BoardFolder(
                id: idMap[folder.id] ?? folder.id,
                name: folder.name,
                parentId: folder.parentId.flatMap { idMap[$0] } ?? parentId,
                memberSlugs: folder.memberSlugs,
                imageURL: folder.imageURL
            )
        }
        cache.appendAddedFolderShare(folders: addedFolders, cards: share.cards, labels: share.labels)
        persistSnapshot()
        persistLabels()
        banner = "Added “\(share.folderName)” to the board."
        return rootNewId
    }

    func persistHidden() {
        cache.saveHiddenSlugs(hiddenSlugs, for: activeProfile)
        cache.saveComingSoonSlugs(comingSoonSlugs, for: activeProfile)
    }

    func persistComingSoon() {
        persistHidden()
    }

    func visibility(of id: String) -> ButtonVisibility {
        if hiddenSlugs.contains(id) { return .hidden }
        if comingSoonSlugs.contains(id) { return .comingSoon }
        return .shown
    }

    func isComingSoon(_ id: String) -> Bool {
        comingSoonSlugs.contains(id) && !hiddenSlugs.contains(id)
    }

    func setVisibility(_ visibility: ButtonVisibility, of id: String) {
        guard !id.isEmpty else { return }
        switch visibility {
        case .shown:
            hiddenSlugs.remove(id)
            comingSoonSlugs.remove(id)
        case .comingSoon:
            hiddenSlugs.remove(id)
            comingSoonSlugs.insert(id)
        case .hidden:
            comingSoonSlugs.remove(id)
            hiddenSlugs.insert(id)
        }
        persistHidden()
    }

    /// Apply a starting-board preset to the core-word home. Only the 36 core words and
    /// the family's root folders are changed; custom hides inside folders are left alone.
    func applyStarterBoard(_ board: StarterBoard, style: NotReadyStyle) {
        guard !hasImportedBoard else { return }
        setHomeLayout(.coreWords)
        let items = coreHomeAllItems
        let count = StarterVocab.shownCount(for: board, total: items.count)
        var next = settings
        next.starterBoard = board
        next.notReadyStyle = style
        next.starterShownCount = count
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
        let shown = Set(items.prefix(count).map(\.id))
        let managed = Set(items.map(\.id))
        hiddenSlugs.subtract(managed)
        comingSoonSlugs.subtract(managed)
        let notReady = managed.subtracting(shown)
        switch style {
        case .hidden:
            hiddenSlugs.formUnion(notReady)
        case .comingSoon:
            comingSoonSlugs.formUnion(notReady)
        }
        persistHidden()
    }

    /// How many leading core-word-home seats the current starter has revealed.
    var starterShownCount: Int {
        let total = coreHomeAllItems.count
        if let saved = settings.starterShownCount {
            return min(max(saved, 0), total)
        }
        return StarterVocab.shownCount(for: settings.resolvedStarterBoard, total: total)
    }

    var canShowMoreWords: Bool {
        guard !hasImportedBoard, homeLayout == .coreWords else { return false }
        let total = coreHomeAllItems.count
        return StarterVocab.nextGroupEnd(currentShown: starterShownCount, total: total) != nil
    }

    /// Reveal the next group of words (or folders). Already-revealed words, and any the
    /// caregiver hid by hand inside the already-shown prefix, stay as they are.
    @discardableResult
    func showAFewMoreWords() -> Bool {
        guard !hasImportedBoard else { return false }
        setHomeLayout(.coreWords)
        let items = coreHomeAllItems
        let total = items.count
        let current = starterShownCount
        guard let nextEnd = StarterVocab.nextGroupEnd(currentShown: current, total: total) else {
            return false
        }
        for item in items[current..<nextEnd] {
            hiddenSlugs.remove(item.id)
            comingSoonSlugs.remove(item.id)
        }
        var next = settings
        next.starterShownCount = nextEnd
        next.starterBoard = StarterVocab.board(forShownCount: nextEnd, total: total)
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
        persistHidden()
        return true
    }

    /// `-ClearImportedBoard` also returns Home to My board and drops coming-soon seats,
    /// so a starter test cannot leave the next test on a core-word home with no "car".
    func resetStarterLaunchState() {
        setHomeLayout(.myBoard)
        guard !comingSoonSlugs.isEmpty else { return }
        comingSoonSlugs.removeAll()
        persistHidden()
    }

    private func persistOrder() {
        cache.saveOrderOverlays(orderOverlays, for: activeProfile)
    }

    func persistLabels() {
        cache.saveLabelOverlays(labelOverlays, for: activeProfile)
    }

    private func persistRecents() {
        cache.saveRecents(recentSlugs, for: activeProfile)
    }

    /// Counting events: grid tap, core-row tap, Recents tap (via `tap`), and
    /// sentence-strip Speak. Folder taps do not count. Unique by slug, insert
    /// front, cap `recentsLimit`, core-row words skipped. Speak of `[I, want, juice, ice cream]` → `ice-cream, juice`.
    /// Test hook: forget the Recents row for this profile.
    func clearRecents() {
        recentSlugs = []
        persistRecents()
    }

    func recordSpoken(slugs: [String]) {
        var next = recentSlugs
        for slug in slugs where !slug.isEmpty {
            next.removeAll { $0 == slug }
            next.insert(slug, at: 0)
        }
        recentSlugs = Self.sanitizedRecents(next)
        persistRecents()
    }

    func recordSpokenMessage(from chips: [SentenceChip]) {
        let parts = chips.map { MessageHistoryItem.Part(slug: $0.card.slug, text: chipLabel($0)) }
            .filter { !$0.text.isEmpty }
        recordSpokenMessage(parts: parts)
    }

    func recordSpokenMessage(parts: [MessageHistoryItem.Part]) {
        guard settings.keepsMessageHistory, !parts.isEmpty else { return }
        var next = messageHistory
        next.insert(MessageHistoryItem(parts: parts), at: 0)
        messageHistory = MessageHistory.sanitized(next)
        persistMessageHistory()
    }

    func clearMessageHistory() {
        messageHistory = []
        persistMessageHistory()
    }

    private func persistMessageHistory() {
        cache.saveMessageHistory(messageHistory, for: activeProfile)
    }

    /// Put a history row back on the message bar, and say it if `speak` is true.
    func replayHistory(_ item: MessageHistoryItem, speak: Bool) {
        onInteraction?()
        strip.clear()
        for part in item.parts where !part.text.isEmpty {
            if let card = cards.first(where: { $0.slug == part.slug }) {
                let base = displayLabel(for: card)
                strip.append(card, text: part.text == base ? nil : part.text)
            } else {
                let slug = part.slug.isEmpty ? Self.typedSlugPrefix + part.text.lowercased() : part.slug
                strip.append(Card(word: part.text, slug: slug, imageURL: "", audioURL: ""), text: part.text)
            }
        }
        if speak, !strip.isEmpty {
            lastSpokenSlug = strip.cards.first?.slug
            let texts = strip.chips.map { $0.text ?? speakText(for: $0.card) }
            speakWithPendingVolume {
                player.speakSequence(strip.cards, spokenTexts: texts, cache: cache, api: api)
            }
            recordSpoken(slugs: strip.cards.map(\.slug).filter { !Self.isTextChip($0) })
            recordSpokenMessage(from: strip.chips)
        }
    }

    /// Picture for a history chip: the button if we still have it, else a word in the phrase.
    func historyPictureCard(for part: MessageHistoryItem.Part) -> Card? {
        if let card = cards.first(where: { $0.slug == part.slug }), !card.imageURL.isEmpty || image(for: card) != nil {
            return card
        }
        if let card = cards.first(where: { $0.slug == part.slug }) { return card }
        return pictureCards(forPhrase: part.text).first
    }

    /// Add each word that is not already a button. Existing cards are left alone, so we
    /// do not pay for a new picture of a word the board already has.
    @discardableResult
    func addMissingHistoryWords(_ item: MessageHistoryItem) async -> [Card] {
        var added: [Card] = []
        for part in item.parts {
            let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if cards.contains(where: { displayLabel(for: $0).caseInsensitiveCompare(text) == .orderedSame }) {
                continue
            }
            if let card = await addWord(text) { added.append(card) }
        }
        return added
    }

    /// Test hook: a Today row so History UI can open with a known sentence.
    func seedMessageHistoryForTests(textWords: [String] = ["I", "want", "more"], spokenAt: Date = Date()) {
        let parts: [MessageHistoryItem.Part] = textWords.map { word in
            if let card = cards.first(where: { displayLabel(for: $0).caseInsensitiveCompare(word) == .orderedSame }) {
                return .init(slug: card.slug, text: displayLabel(for: card))
            }
            return .init(slug: Self.typedSlugPrefix + word.lowercased(), text: word)
        }
        var next = messageHistory.filter { $0.id.uuidString != "00000000-0000-0000-0000-000000000001" }
        next.insert(
            MessageHistoryItem(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                spokenAt: spokenAt,
                parts: parts
            ),
            at: 0
        )
        messageHistory = MessageHistory.sanitized(next)
        persistMessageHistory()
    }

    func persistFolderPath() {
        cache.saveFolderPath(folderPath, for: activeProfile)
    }

    /// Membership of the open board after hide, before the order overlay.
    /// Default is folders first (name), then word cards.
    func membershipItems(parentId: String?) -> [BoardItem] {
        let folderItems = grouping.folders(parentId: parentId)
            .filter { !isCoreWordsStore($0.id) }
            .map { BoardItem.folder($0) }
        let wordItems: [BoardItem]
        if let parentId, let folder = grouping.folder(id: parentId) {
            wordItems = folder.memberSlugs.compactMap { slug in
                cards.first { $0.slug == slug }.map { BoardItem.word($0) }
            }
        } else {
            let grouped = grouping.allMemberSlugs
            wordItems = cards
                .filter { !grouped.contains($0.slug) }
                .map { BoardItem.word($0) }
        }
        return (folderItems + wordItems).filter { item in
            // Words hide by slug, folders by "folder:<id>" (so a word and a folder can share a name).
            !hiddenSlugs.contains(item.id)
        }
    }

    /// Case-insensitive substring over display label, server word/name, and slug/id.
    /// Scoped to `items` (the current board). Does not pull children onto root.
    static func filtering(_ items: [BoardItem], query: String, displayLabel: (BoardItem) -> String) -> [BoardItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return items }
        return items.filter { itemMatches($0, query: needle, displayLabel: displayLabel($0)) }
    }

    static func itemMatches(_ item: BoardItem, query: String, displayLabel: String) -> Bool {
        func matches(_ value: String) -> Bool {
            value.localizedCaseInsensitiveContains(query)
        }
        if matches(displayLabel) { return true }
        switch item {
        case .word(let card):
            return matches(card.word) || matches(card.slug)
        case .folder(let folder):
            return matches(folder.name) || matches(folder.id)
        }
    }

    /// Re-apply a saved order after hide/refresh. Unknown ids drop; new members append.
    static func applyingOrder(_ items: [BoardItem], saved: [String]?) -> [BoardItem] {
        guard let saved, !saved.isEmpty else { return items }
        var remaining = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var result: [BoardItem] = []
        result.reserveCapacity(items.count)
        for id in saved {
            if let item = remaining.removeValue(forKey: id) {
                result.append(item)
            }
        }
        for item in items where remaining[item.id] != nil {
            result.append(item)
            remaining.removeValue(forKey: item.id)
        }
        return result
    }

    static func orderKey(folderId: String?) -> String {
        folderId ?? ""
    }

    private func displayLabel(slug: String, fallback: String) -> String {
        let overlay = labelOverlays[slug]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let overlay, !overlay.isEmpty { return overlay }
        return fallback
    }

    private func clampedFolderPath(_ stored: [String]) -> [String] {
        if grouping.folders.isEmpty {
            // An imported board's path is clamped before that board loads, so it has no folders here yet.
            // Anything else with no folders has no folder to be inside (#152).
            let hasImport = importedDocument != nil
                || FileManager.default.fileExists(atPath: cache.importedBoardFileURL(for: activeProfile).path)
            return hasImport ? stored : []
        }
        var valid: [String] = []
        for id in stored {
            guard grouping.folder(id: id) != nil else { break }
            valid.append(id)
        }
        return valid
    }

    func bumpImage(_ slug: String) {
        imageRevision[slug, default: 0] += 1
    }

    func hasRecordedVoice(_ slug: String) -> Bool {
        cache.hasRecordedVoice(slug)
    }

    @discardableResult
    func setRecordedVoice(_ data: Data, for slug: String) -> Bool {
        let ok = cache.writeRecordedVoice(data, for: slug)
        if ok { bumpImage(slug) }
        return ok
    }

    func clearRecordedVoice(for slug: String) {
        cache.removeRecordedVoice(for: slug)
        bumpImage(slug)
    }

    /// Every picture we already have: the server's whole card list, plus this board's own
    /// cards (offline, or an imported board). Typed and phrase chips are not pictures.
    func pictureLibraryCards() async -> [Card] {
        var all = cards
        if let server = try? await api.fetchCards() {
            all = server + all
        }
        return all.filter { !Self.isTextChip($0.slug) && !$0.imageURL.isEmpty }
    }

    /// The full-size picture for a card, downloading it if this device doesn't have it yet.
    func fullPicture(for card: Card) async -> UIImage? {
        if !cache.hasImage(card.slug) {
            await cache.ensureAssets(for: card, api: api)
        }
        return UIImage(contentsOfFile: cache.imageURL(for: card.slug).path)
    }

    var pictureLibrary: PictureLibrary {
        PictureLibrary(
            load: { [weak self] in await self?.pictureLibraryCards() ?? [] },
            thumbnail: { [weak self] in self?.image(for: $0) },
            remoteURL: { [weak self] card in card.imageURL.isEmpty ? nil : self?.remoteImageURL(for: card) },
            revision: { [weak self] in self?.imageRevision[$0.slug, default: 0] ?? 0 },
            fullImage: { [weak self] in await self?.fullPicture(for: $0) }
        )
    }

    /// Fetch the pictures a screen is about to show (for example every phrase's word pictures)
    /// ahead of the whole-board prefetch, and redraw each one as it lands.
    func warmPictures(for cards: [Card]) async {
        var seen = Set<String>()
        let missing = cards.filter { !$0.imageURL.isEmpty && !cache.hasImage($0.slug) && seen.insert($0.slug).inserted }
        guard !missing.isEmpty else { return }
        await withTaskGroup(of: String?.self) { group in
            for card in missing {
                group.addTask { [cache, api] in
                    await cache.ensureAssets(for: card, api: api) ? card.slug : nil
                }
            }
            for await slug in group {
                if let slug { bumpImage(slug) }
            }
        }
    }

    private enum BoardRefresh {
        case updated(BoardResponse)
        case unchanged
    }

    /// Conditional board fetch. The validator is only sent when a snapshot of that folder is on
    /// disk and the in-memory board is not empty, so a 304 can never leave the screen blank.
    private func fetchBoardIfChanged(folderId: String?) async throws -> BoardRefresh {
        var validator: String?
        if let known = cache.boardETag(folderId: folderId), cache.loadBoard(folderId: folderId) != nil,
           !(cards.isEmpty && grouping.folders.isEmpty) {
            validator = known
        }
        switch try await api.fetchBoard(folderId: folderId, ifNoneMatch: validator) {
        case .notModified:
            return .unchanged
        case .modified(let board, let etag):
            // The validator is saved after the board snapshot (applyBoard saves it) so the two never disagree.
            pendingBoardETags[folderId ?? ""] = etag
            return .updated(board)
        }
    }

    private func prefetchChildBoards() async {
        let children = grouping.folders(parentId: nil)
        for folder in children {
            do {
                if case .updated(let board) = try await fetchBoardIfChanged(folderId: folder.id) {
                    applyBoard(board)
                }
            } catch {
                // Keep the last cached child snapshot. Root fetch already succeeded.
            }
        }
    }

    private func prefetchAssets() async {
        // Once per launch, ask the server whether pictures and voices we already have changed.
        let revalidate = !didRevalidateAssets
        didRevalidateAssets = true
        let changed = await withTaskGroup(of: String?.self) { group -> [String] in
            for card in cards {
                group.addTask { [cache, api] in
                    await cache.ensureAssets(for: card, api: api, revalidate: revalidate) ? card.slug : nil
                }
            }
            for folder in grouping.folders {
                group.addTask { [cache, api] in
                    await cache.ensureAssets(for: folder, api: api, revalidate: revalidate) ? folder.id : nil
                }
            }
            var slugs: [String] = []
            for await slug in group {
                if let slug { slugs.append(slug) }
            }
            return slugs
        }
        // Redraw only the pictures that actually changed, in one update.
        guard !changed.isEmpty else { return }
        var next = imageRevision
        for slug in changed { next[slug, default: 0] += 1 }
        imageRevision = next
    }
}
