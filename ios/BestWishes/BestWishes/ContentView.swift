import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: CardStore
    @State var mode: CaregiverMode
    @State var profiles: ProfileStore
    @State var grid: GridLayout
    var sync: SyncCoordinator?
    @State private var draft = ""
    @State private var pendingHide: Card?
    @State private var pendingDelete: Card?
    @State private var pendingDeleteFolder: BoardFolder?
    @State private var pendingRenameSlug: String?
    @State private var pendingRenameFallback = ""
    @State private var renameDraft = ""
    @State private var draggingItemID: String?
    @State private var showingHidden = false
    @State private var editorDraft: ButtonEditorDraft?
    /// Word whose grammar forms are showing after a long-press.
    @State private var formsCard: Card?
    @State private var formsChip: SentenceChip?
    @State private var showingKeyboard = false
    @State private var showingPhrases = false
    @State private var showingHistory = false
    @State private var showingProfiles = false
    @State private var showingProfileBackup = false
    @State private var profileBackupDocument: BackupFileDocument?
    @State private var editorBusy = false
    @State private var showingSettings = false
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var showingMultiColor = false
    @State private var showingMultiMove = false
    @State private var pendingMultiDelete = false
    @State private var showingImporter = false
    @State private var importError: String?
    @State private var showingFolderShareReview = false
    @State private var pendingFolderShare: PendingFolderShare?
    @State private var help = CaregiverHelp()
    @State private var scanner = SwitchScanner()
    @State private var boardPage = 0
    @State private var boardPageCount = BoardPageCountModel()
    @State private var forceRowsPerPage: Int?
    @FocusState private var fieldFocused: Bool
    @FocusState private var searchFieldFocused: Bool
    @State private var voice = VoiceRecognizer()
    @State private var pendingVoiceWord: String?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var pinSheetPurpose: CaregiverPINChallenge?
    /// Short "Hold for 3 seconds to edit" hint after a quick tap on the kid-mode Edit button.
    @State private var editHoldHint: String?
    @State private var editHoldHintToken = 0
    @State private var showingPINOptions = false
    @State private var viewWidth: CGFloat = Self.initialViewWidth
    @State private var viewHeight: CGFloat = UIScreen.main.bounds.height

    private static var initialViewWidth: CGFloat {
        UIScreen.main.bounds.width
    }

    private var chrome: BoardChrome {
        BoardChrome.make(
            horizontalSizeClass: horizontalSizeClass,
            availableWidth: viewWidth,
            columnCount: defaultBoardColumns,
            availableHeight: viewHeight
        )
    }

    /// iPad held sideways turns the default board so it's wider than tall (Columns 4 and
    /// Rows 6 show 6 across and 4 down). Saved spots keep their row and column, so a button
    /// is in the same place in both orientations. Imported boards keep their own grid.
    private var turnsDefaultBoard: Bool {
        horizontalSizeClass != .compact && viewWidth >= 600 && viewWidth > viewHeight
    }

    /// Core-word home is laid out in fixed rows of six. The family's Columns setting is
    /// for their own board and must not wrap those rows (on a 3-column phone, "you" sat
    /// alone in the first row between "I" and "want").
    private var showsCoreWordHome: Bool {
        store.isAtRoot && !store.hasImportedBoard && store.homeLayout == .coreWords
    }

    private var defaultBoardColumns: Int {
        if showsCoreWordHome { return CoreWords.columnsPerRow }
        if isAlphabetBoard {
            return alphabetCompactGrid.cols
        }
        let columns = grid.columnCount(forFolder: defaultBoardFolderId)
        let rows = grid.rowCount(forFolder: defaultBoardFolderId)
        return turnsDefaultBoard ? max(columns, rows) : columns
    }

    private var defaultBoardRows: Int {
        if showsCoreWordHome {
            let count = store.coreHomeItems.count
            return max((count + CoreWords.columnsPerRow - 1) / CoreWords.columnsPerRow, 1)
        }
        if isAlphabetBoard {
            return alphabetCompactGrid.rows
        }
        let columns = grid.columnCount(forFolder: defaultBoardFolderId)
        let rows = grid.rowCount(forFolder: defaultBoardFolderId)
        return turnsDefaultBoard ? min(columns, rows) : rows
    }

    /// The open folder on the default board, which may have its own size.
    /// Imported boards carry their own sizes, so this is nil there.
    private var defaultBoardFolderId: String? {
        store.hasImportedBoard ? nil : store.folderPath.last
    }

    /// ABCs / Alphabet / Letters (imported or a starter folder).
    private var isAlphabetBoard: Bool {
        GlyphTile.isAlphabetBoardTitle(store.currentFolderName ?? "")
    }

    private var alphabetCompactGrid: (rows: Int, cols: Int) {
        LetterBoard.compactGrid(
            cellCount: max(store.currentItems.count, 1),
            preferredCols: store.importedBoardCols
                ?? grid.columnCount(forFolder: defaultBoardFolderId)
        )
    }

    init(
        store: CardStore,
        mode: CaregiverMode = CaregiverMode(),
        profiles: ProfileStore = ProfileStore(),
        grid: GridLayout? = nil,
        sync: SyncCoordinator? = nil
    ) {
        self.store = store
        self.sync = sync
        _mode = State(initialValue: mode)
        _profiles = State(initialValue: profiles)
        _grid = State(initialValue: grid ?? GridLayout(profile: profiles.active))
    }

    /// Measure the space the window offers, never the content's own size. Measuring the
    /// content let one too-wide row (for example the caregiver profile switcher on a phone)
    /// widen every fixed-width row, which then measured even wider and stuck off-screen.
    var body: some View {
        GeometryReader { geo in
            rootStack
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .onAppear {
                    updateViewWidth(geo.size.width)
                    viewHeight = geo.size.height
                }
                .onChange(of: geo.size.width) { _, width in updateViewWidth(width) }
                .onChange(of: geo.size.height) { _, height in if height > 0 { viewHeight = height } }
        }
    }

    private func updateViewWidth(_ width: CGFloat) {
        guard width > 0, abs(width - viewWidth) > 0.5 else { return }
        viewWidth = width
    }

    private var rootStack: some View {
        // AnyView cuts this giant SwiftUI type off from boardChrome's type. Together they
        // overflowed the main-thread stack on a real iPhone while decoding type metadata
        // (EXC_BAD_ACCESS / KERN_PROTECTION_FAILURE at first layout). Simulator stacks are
        // large enough that the same build often did not crash there.
        AnyView(boardChrome)
        .alert("Hide this card?", isPresented: hideAlertPresented, presenting: pendingHide) { card in
            Button("Hide", role: .destructive) {
                store.hideAfterConfirm(card.slug)
                pendingHide = nil
            }
            Button("Cancel", role: .cancel) {
                pendingHide = nil
            }
        } message: { card in
            Text("“\(store.displayLabel(for: card))” will leave this board until you Unhide it. It is not deleted on the server.")
        }
        .alert("Delete this card forever?", isPresented: deleteAlertPresented, presenting: pendingDelete) { card in
            Button("Delete", role: .destructive) {
                let slug = card.slug
                pendingDelete = nil
                Task { await store.deleteCardAfterConfirm(slug) }
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { card in
            Text("“\(store.displayLabel(for: card))” will be removed from the server. This cannot be undone. Hide keeps it for Unhide instead.")
        }
        .alert("Delete this folder?", isPresented: deleteFolderAlertPresented, presenting: pendingDeleteFolder) { folder in
            Button("Delete", role: .destructive) {
                let slug = folder.id
                pendingDeleteFolder = nil
                Task { await store.deleteFolderAfterConfirm(slug) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteFolder = nil
            }
        } message: { folder in
            Text("“\(store.displayLabel(for: folder))” will be removed. Words inside move to the home board.")
        }
        .alert("Rename this card?", isPresented: renameAlertPresented) {
            TextField("Display name", text: $renameDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save") {
                if let slug = pendingRenameSlug {
                    store.setDisplayLabel(renameDraft, for: slug)
                }
                pendingRenameSlug = nil
            }
            Button("Cancel", role: .cancel) {
                pendingRenameSlug = nil
            }
        } message: {
            Text("Only this iPad sees “\(renameDraft.isEmpty ? pendingRenameFallback : renameDraft)”. Speak still uses the original voice.")
        }
        .fullScreenCover(isPresented: $showingKeyboard) {
            KeyboardPage(store: store, onClose: { showingKeyboard = false })
        }
        .sheet(isPresented: $showingPhrases) {
            PhrasesSheet(store: store, canEdit: mode.showsAddChrome, onClose: { showingPhrases = false })
        }
        .sheet(isPresented: $showingHistory) {
            HistorySheet(store: store, onClose: { showingHistory = false })
        }
        .sheet(isPresented: $showingProfiles) {
            ProfilesSheet(
                profiles: profiles,
                store: store,
                grid: grid,
                onExportBackup: {
                    showingProfiles = false
                    do {
                        profileBackupDocument = BackupFileDocument(data: try store.makeBackupData())
                        showingProfileBackup = true
                    } catch { }
                },
                onClose: { showingProfiles = false },
                onSwitch: { selectedIDs = []; sync?.profileDidChange() }
            )
        }
        .fileExporter(
            isPresented: $showingProfileBackup,
            document: profileBackupDocument,
            contentType: .json,
            defaultFilename: VocabularyBackupIO.fileName()
        ) { _ in }
        .sheet(item: $formsChip) { chip in
            WordFormsSheet(
                word: store.displayLabel(for: chip.card),
                rows: store.wordFormLayout(forChip: chip),
                image: store.image(for: chip.card),
                remoteURL: chip.card.imageURL.isEmpty ? nil : store.remoteImageURL(for: chip.card),
                previewEnabled: store.settings.previewsWordForms,
                onPreviewToggle: { store.setPreviewWordForms($0) },
                onHear: { store.previewForm(chip.card, form: $0) },
                onPick: { form in
                    store.changeChipForm(chip.id, form: form)
                    formsChip = nil
                }
            )
            .presentationDetents([.height(chrome.isCompact ? 580 : 620)])
        }
        .sheet(item: $formsCard) { card in
            WordFormsSheet(
                word: store.displayLabel(for: card),
                rows: store.wordFormLayout(for: card),
                image: store.image(for: card),
                remoteURL: card.imageURL.isEmpty ? nil : store.remoteImageURL(for: card),
                previewEnabled: store.settings.previewsWordForms,
                onPreviewToggle: { store.setPreviewWordForms($0) },
                onHear: { store.previewForm(card, form: $0) },
                onPick: { form in
                    store.tapForm(card, form: form)
                    formsCard = nil
                }
            )
            .presentationDetents([.height(chrome.isCompact ? 580 : 620)])
        }
        .sheet(isPresented: editorPresented) {
            if editorDraft != nil {
                ButtonEditorSheet(
                    draft: editorDraftBinding,
                    availableFolders: store.grouping.folders.map { (id: $0.id, name: store.displayLabel(for: $0)) },
                    folderImages: Dictionary(uniqueKeysWithValues: store.grouping.folders.compactMap { folder in
                        store.image(for: folder).map { (folder.id, $0) }
                    }),
                    defaultAfterWordLabel: store.settings.returnHomeAfterSelection
                        ? "Same as Settings (go Home)"
                        : "Same as Settings (stay here)",
                    isBusy: editorBusy || store.isAdding,
                    errorMessage: store.errorMessage,
                    onSave: { Task { await saveEditor() } },
                    onCancel: { editorDraft = nil },
                    onDelete: deleteEditorItem,
                    pictureLibrary: store.pictureLibrary,
                    api: store.api
                )
            }
        }
        .onChange(of: mode.isEditing) { _, editing in
            if editing { showingHidden = false }
            if !editing {
                isSelecting = false
                selectedIDs = []
            }
        }
        .sheet(isPresented: $showingMultiColor) {
            multiColorSheet
        }
        .sheet(isPresented: $showingMultiMove) {
            multiMoveSheet
        }
        .alert("Delete these buttons forever?", isPresented: $pendingMultiDelete) {
            Button("Delete forever", role: .destructive) {
                let ids = Array(selectedIDs)
                selectedIDs = []
                pendingMultiDelete = false
                Task { await deleteSelected(ids) }
            }
            Button("Cancel", role: .cancel) { pendingMultiDelete = false }
        } message: {
            Text("This cannot be undone. Hide is the reversible way to take words off this child’s board.")
        }
        .onChange(of: horizontalSizeClass) { _, _ in
            grid.applySizeClassDefaultsIfNeeded(isCompact: horizontalSizeClass == .compact)
        }
    }

    private var boardChrome: some View {
        AnyView(contentStack)
        .background((Color(hex: store.settings.backgroundHex) ?? Theme.board).ignoresSafeArea())
        .sheet(isPresented: $showingSettings) {
            BoardSettingsSheet(
                store: store,
                grid: grid,
                sync: sync,
                profiles: profiles,
                mode: mode,
                onDismiss: { showingSettings = false },
                onImport: {
                    showingSettings = false
                    showingImporter = true
                }
            )
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.json, .folder],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
        .alert("Could not import that file", isPresented: importErrorPresented) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .sheet(isPresented: $showingFolderShareReview) {
            FolderShareReviewSheet(store: store)
        }
        .sheet(item: $pendingFolderShare) { pending in
            FolderShareImportSheet(share: pending.share, profileName: profiles.activeName) {
                do {
                    _ = try store.applyFolderShare(pending.share)
                } catch {
                    importError = error.localizedDescription
                }
                pendingFolderShare = nil
            }
        }
        .sheet(isPresented: caregiverChecklistPresented) {
            FirstRunChecklistSheet(help: help) {
                help.showingChecklist = false
                help.presentHelp()
            }
        }
        .sheet(isPresented: caregiverHelpPresented) {
            CaregiverHelpSheet(onClose: { help.showingHelp = false }, boardBackgroundHex: store.settings.backgroundHex)
        }
        .sheet(isPresented: $scanner.showingSetup) {
            SwitchScanSetupSheet(
                settings: Binding(
                    get: { store.settings.resolvedSwitchScan },
                    set: { store.settings.switchScan = $0 }
                ),
                onClose: { scanner.showingSetup = false }
            )
        }
        .environment(\.scanHighlightID, scanner.currentID)
        .background {
            if scanner.isOn {
                SwitchKeyCatcher(enabled: true, onKey: { scanner.handleKey($0) })
                    .frame(width: 0, height: 0)
            }
        }
        .environment(\.boardChrome, chrome)
        .environment(\.buttonDisplay, store.settings.resolvedButtonDisplay)
        .environment(\.pictureUnderLabel, store.settings.resolvedButtonDisplay.wordAbovePicture)
        .task {
            await store.bootstrap()
            applyPagingLaunchArguments()
            applyStarterLaunchHookIfNeeded()
            await BurstDriver.runIfRequested(store)
        }
        .onAppear {
            PerfTrace.launchAppeared()
            consumeLaunchArguments()
            scanner.onActivate = { target in activateScanTarget(target) }
            scanner.onCue = { name in store.speakTypingCue(name) }
            scanner.apply(store.settings.resolvedSwitchScan)
            refreshScanTargets()
            help.offerChecklistIfNeeded(isCaregiver: mode.isCaregiver, isKidMode: !mode.isCaregiver)
            help.offerNextHint(isCaregiver: mode.isCaregiver, isKidMode: !mode.isCaregiver)
        }
        .onChange(of: store.settings.switchScan) { _, _ in
            scanner.apply(store.settings.resolvedSwitchScan)
            refreshScanTargets()
        }
        .onChange(of: store.folderPath) { _, _ in
            refreshScanTargets()
        }
        .onChange(of: store.currentItems.count) { _, _ in
            refreshScanTargets()
        }
        .onChange(of: mode.isCaregiver) { _, isCaregiver in
            help.offerChecklistIfNeeded(isCaregiver: isCaregiver, isKidMode: !isCaregiver)
            help.offerNextHint(isCaregiver: isCaregiver, isKidMode: !isCaregiver)
        }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { now in
            if mode.shouldAutoLock(at: now) { lockEditing() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, mode.shouldAutoLock() { lockEditing() }
        }
        .sheet(item: pinSheetBinding) { purpose in
            CaregiverPINPad(mode: mode, purpose: purpose) { _ in
                pinSheetPurpose = nil
                mode.cancelPIN()
            }
        }
        .background(SyncHooks(sync: sync, busy: mode.isEditing || showingSettings || editorDraft != nil))
        .onChange(of: voice.finishedTranscript) { _, transcript in
            consumeVoiceTranscript(transcript)
        }
        .sheet(isPresented: voiceConfirmPresented) {
            VoiceConfirmSheet(
                word: voiceConfirmWord,
                onAdd: {
                    let word = pendingVoiceWord
                    pendingVoiceWord = nil
                    if let word {
                        Task { await VoiceAdd.confirm(word, into: store) }
                    }
                },
                onCancel: { pendingVoiceWord = nil }
            )
            .presentationDetents([.fraction(0.52), .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var contentStack: some View {
        VStack(spacing: 0) {
            topBar
                .overlay(alignment: .bottomTrailing) { editHoldHintToast }
                .zIndex(1)
            if mode.isCaregiver {
                caregiverBanner
            }
            if let progress = store.importProgress {
                ImportProgressBanner(progress: progress)
            }
            if let banner = store.banner {
                HStack(spacing: 12) {
                    Text(banner)
                        .font(.system(.headline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if store.multiEditUndo != nil {
                        Button("Undo") {
                            store.undoMultiEdit()
                        }
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cream, lineWidth: 2))
                        .accessibilityIdentifier("multiEditUndo")
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 10)
                .background(Theme.slate.opacity(0.92))
            }
            if mode.showsEditChrome, isSelecting {
                MultiEditBar(
                    selectedCount: selectedIDs.count,
                    totalCount: store.selectableItems(rows: defaultBoardRows, columns: defaultBoardColumns).count,
                    canPaste: !store.clipboard.isEmpty,
                    compact: chrome.isCompact,
                    onSelectAll: selectAllEditable,
                    onSelectNone: { selectedIDs = [] },
                    onHide: {
                        store.hideItems(Array(selectedIDs))
                        selectedIDs = []
                    },
                    onShow: {
                        store.showItems(Array(selectedIDs))
                    },
                    onColor: { showingMultiColor = true },
                    onMove: { showingMultiMove = true },
                    onCopy: { store.copyItems(Array(selectedIDs)) },
                    copyDestinations: profiles.profiles.filter { $0 != profiles.active }.map {
                        (id: $0.id, name: profiles.displayName(for: $0))
                    },
                    onCopyTo: { id in
                        if let target = profiles.profiles.first(where: { $0.id == id }) {
                            store.copyItems(Array(selectedIDs), to: target, named: profiles.displayName(for: target))
                        }
                    },
                    onPaste: {
                        _ = store.pasteClipboard(rows: defaultBoardRows, columns: defaultBoardColumns)
                        selectedIDs = []
                    },
                    onDelete: { pendingMultiDelete = true }
                )
            }
            if let error = store.errorMessage ?? voice.errorMessage {
                Text(error)
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(Theme.coral)
            }
            if voice.isListening {
                Text(voice.partialTranscript.isEmpty ? "Listening…" : voice.partialTranscript)
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.cream)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(Theme.coral.opacity(0.92))
                    .accessibilityIdentifier("voiceListeningBanner")
            }
            if mode.showsAddChrome, store.canShowMoreWords, store.isAtRoot {
                Button {
                    _ = store.showAFewMoreWords()
                } label: {
                    Text("Show a few more words")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, minHeight: chrome.isCompact ? 40 : 44)
                }
                .background(Theme.slate)
                .accessibilityIdentifier("showMoreWords")
            }
            if mode.isCaregiver, let hint = help.activeHint {
                CaregiverHintBanner(
                    hint: hint,
                    onDismiss: { help.dismissHint() },
                    onDontShow: { help.suppressHint(hint) }
                )
            }
            if mode.showsEditChrome, store.currentFolder != nil {
                Button {
                    showingFolderShareReview = true
                } label: {
                    Label("Share this folder", systemImage: "square.and.arrow.up")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, minHeight: chrome.isCompact ? 40 : 44)
                }
                .background(Theme.slate)
                .accessibilityIdentifier("shareFolder")
                .accessibilityHint("Makes a file you can send with AirDrop, Messages, Mail, or Files")
            }
            if store.settings.showsMessageVolume {
                MessageVolumePicker(level: $store.pendingMessageVolume, isCompact: chrome.isCompact)
                    .padding(.horizontal, chrome.stripPadding)
            }
            // Each part below reads the store in its own observation scope (`Isolated`), so a tap
            // redraws the message bar, the tapped tile and the Recents row, not the whole screen.
            Isolated {
                sentenceStrip
                    .onChange(of: store.strip.chips.count) { _, _ in
                        refreshScanTargets()
                    }
            }
            Isolated {
                if !store.coreCards.isEmpty, !isShowingSearchResults, !store.isGuidingSearch {
                    coreRow
                }
            }
            Isolated {
                if !store.recentCards.isEmpty, !isShowingSearchResults, !store.isGuidingSearch {
                    recentsRow
                }
            }
            Isolated {
                if mode.showsHiddenList && showingHidden {
                    hiddenList
                } else if let guide = store.searchGuide, !guide.isFinished {
                    board
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                        .overlay(alignment: .top) {
                            SearchGuideBanner(guide: guide, onCancel: { store.cancelGuide() })
                        }
                } else {
                    board
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                }
            }
        }
    }

    private var editorPresented: Binding<Bool> {
        Binding(
            get: { editorDraft != nil },
            set: { if !$0 { editorDraft = nil } }
        )
    }

    private var editorDraftBinding: Binding<ButtonEditorDraft> {
        Binding(
            get: { editorDraft ?? .blank(at: GridCoord(row: 0, col: 0)) },
            set: { editorDraft = $0 }
        )
    }

    private var hideAlertPresented: Binding<Bool> {
        Binding(
            get: { pendingHide != nil },
            set: { if !$0 { pendingHide = nil } }
        )
    }

    private var deleteAlertPresented: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private var deleteFolderAlertPresented: Binding<Bool> {
        Binding(
            get: { pendingDeleteFolder != nil },
            set: { if !$0 { pendingDeleteFolder = nil } }
        )
    }

    private var renameAlertPresented: Binding<Bool> {
        Binding(
            get: { pendingRenameSlug != nil },
            set: { if !$0 { pendingRenameSlug = nil } }
        )
    }

    private var voiceConfirmPresented: Binding<Bool> {
        Binding(
            get: { pendingVoiceWord != nil },
            set: { if !$0 { pendingVoiceWord = nil } }
        )
    }

    /// Editable confirm word. Parse only seeds this; Add reads the current string.
    private var voiceConfirmWord: Binding<String> {
        Binding(
            get: { pendingVoiceWord ?? "" },
            set: { newValue in
                if pendingVoiceWord != nil {
                    pendingVoiceWord = newValue
                }
            }
        )
    }

    private var topBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: chrome.isCompact ? 6 : 16) {
                folderNav
                // The title (and its hold-to-unlock) keeps its room before the spacer does.
                title.layoutPriority(1)
                Spacer(minLength: 0)
                if !mode.isEditing {
                    if mode.showsHistory {
                        Button {
                            showingHistory = true
                            mode.noteInteraction()
                        } label: {
                            Image(systemName: "clock.fill")
                                .font(.system(size: chrome.isCompact ? 16 : 20, weight: .bold))
                                .foregroundStyle(Theme.cream)
                                .frame(minWidth: chrome.isCompact ? 44 : 52, minHeight: chrome.isCompact ? 44 : 52)
                                .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.cream.opacity(0.35), lineWidth: 2))
                        }
                        .accessibilityLabel("History")
                        .accessibilityIdentifier("openHistory")
                    }
                    if mode.showsPhrases {
                    Button {
                        showingPhrases = true
                        mode.noteInteraction()
                    } label: {
                        Image(systemName: "text.bubble.fill")
                            .font(.system(size: chrome.isCompact ? 16 : 20, weight: .bold))
                            .foregroundStyle(Theme.cream)
                            .frame(minWidth: chrome.isCompact ? 44 : 52, minHeight: chrome.isCompact ? 44 : 52)
                            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.cream.opacity(0.35), lineWidth: 2))
                    }
                    .accessibilityLabel("Phrases")
                    .accessibilityIdentifier("openPhrases")
                    }
                    if mode.showsKeyboard {
                    Button {
                        showingKeyboard = true
                        mode.noteInteraction()
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.system(size: chrome.isCompact ? 16 : 20, weight: .bold))
                            .foregroundStyle(Theme.cream)
                            .frame(minWidth: chrome.isCompact ? 44 : 52, minHeight: chrome.isCompact ? 44 : 52)
                            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.cream.opacity(0.35), lineWidth: 2))
                    }
                    .accessibilityLabel("Keyboard")
                    .accessibilityIdentifier("openKeyboard")
                    }
                }
                if mode.showsEditChrome {
                    Button {
                        isSelecting.toggle()
                        if !isSelecting { selectedIDs = [] }
                    } label: {
                        VStack(spacing: 1) {
                            Image(systemName: isSelecting ? "checkmark.circle.fill" : "checkmark.circle")
                                .font(.system(size: chrome.isCompact ? 14 : 16, weight: .bold))
                            Text(isSelecting ? "Selecting" : "Select")
                                .font(.system(size: chrome.isCompact ? 12 : 14, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(Theme.cream)
                        .frame(minWidth: chrome.isCompact ? 56 : 64, minHeight: chrome.isCompact ? 48 : 56)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelecting ? Theme.coral : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                                )
                        )
                    }
                    .accessibilityLabel(isSelecting ? "Done selecting" : "Select many buttons")
                    .accessibilityIdentifier("multiEditSelect")
                }
                if mode.showsAddChrome {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: chrome.isCompact ? 16 : 18, weight: .bold))
                            .foregroundStyle(Theme.cream)
                            .frame(minWidth: chrome.isCompact ? 44 : 52, minHeight: chrome.isCompact ? 44 : 52)
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("boardSettings")
                }
                if mode.showsEditLock {
                    EditLockButton(
                        mode: mode,
                        isCompact: chrome.isCompact,
                        onLock: lockEditing,
                        onRequestUnlock: requestCaregiverUnlock,
                        onHint: showEditHoldHint
                    )
                }
            }
            if mode.showsProfileSwitcher {
                if chrome.isCompact {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            profileSwitcher
                            caregiverTools
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 12) {
                        profileSwitcher
                        Spacer(minLength: 8)
                        caregiverTools
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if mode.showsAddChrome, !isSelecting {
                addChrome
            }
            if showsSearchChrome {
                searchChrome
            }
        }
        .padding(.horizontal, chrome.isCompact ? 12 : 24)
        .padding(.vertical, mode.showsAddChrome ? (chrome.isCompact ? 8 : 16) : 14)
        .background(Theme.slate)
    }

    private var caregiverTools: some View {
        HStack(spacing: 12) {
            if mode.showsHiddenList {
                Button {
                    showingHidden.toggle()
                } label: {
                    VStack(spacing: 2) {
                        Text("Hidden")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                        Text("\(store.hiddenCards.count)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                    }
                    .frame(minWidth: 88, minHeight: 56)
                    .foregroundStyle(Theme.cream)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(showingHidden ? Theme.coral.opacity(0.85) : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                            )
                    )
                }
                .accessibilityLabel("Hidden cards")
                .accessibilityIdentifier("hiddenList")
            }

            Button(action: lockEditing) {
                Text("Lock")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .frame(minWidth: 88, minHeight: 56)
                    .foregroundStyle(Theme.cream)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                    )
            }
            .accessibilityLabel("Lock")
            .accessibilityIdentifier("lockCaregiver")
        }
    }

    /// Caregiver-only Child 1 / Child 2 switch. Kid mode never shows this.
    private var profileSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(profiles.profiles) { profile in
                Button {
                    profiles.switchTo(profile, overlay: store, grid: grid)
                    selectedIDs = []
                    sync?.profileDidChange()
                } label: {
                    Text(profiles.displayName(for: profile))
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(minWidth: 108, minHeight: 56)
                        .foregroundStyle(Theme.cream)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(profiles.active == profile ? Theme.coral : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                                )
                        )
                }
                .accessibilityLabel("Switch to \(profiles.displayName(for: profile))")
                .accessibilityIdentifier("switchProfile-\(profile.rawValue)")
                .accessibilityAddTraits(profiles.active == profile ? .isSelected : [])
            }
            Button {
                showingProfiles = true
            } label: {
                Text("Profiles")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .frame(minWidth: 108, minHeight: 56)
                    .foregroundStyle(Theme.cream)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                    )
            }
            .accessibilityLabel("Profiles")
            .accessibilityIdentifier("openProfiles")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kid profile")
        .accessibilityIdentifier("profileSwitcher")
    }

    /// Caregiver-only row × column size. Kid mode still uses the saved counts.
    /// Inside a folder on the default board the steppers size that folder only.
    @ViewBuilder
    private var gridPicker: some View {
        if let folderId = defaultBoardFolderId {
            folderGridPicker(folderId: folderId)
        } else {
            boardGridPicker
        }
    }

    private func folderGridPicker(folderId: String) -> some View {
        let ownSize = grid.folderSize(for: folderId) != nil
        return HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text("This folder")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                Text(ownSize ? "own size" : "board size")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .opacity(0.8)
            }
            .foregroundStyle(Theme.cream)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ownSize ? "This folder has its own size" : "This folder uses the board size")
            .accessibilityIdentifier("folderGridScope")
            gridStepper(
                title: "Columns",
                value: grid.columnCount(forFolder: folderId),
                range: GridLayout.allowedColumnRange,
                identifier: "gridColumns",
                accessibility: "columns in this folder"
            ) { grid.setFolderColumnCount($0, for: folderId) }
            gridStepper(
                title: "Rows",
                value: grid.rowCount(forFolder: folderId),
                range: GridLayout.allowedRowRange,
                identifier: "gridRows",
                accessibility: "rows in this folder"
            ) { grid.setFolderRowCount($0, for: folderId) }
            if ownSize {
                Button {
                    grid.clearFolderSize(for: folderId)
                } label: {
                    Text("Use board size")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .foregroundStyle(Theme.cream)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
                        )
                }
                .accessibilityLabel("Use the board size in this folder")
                .accessibilityIdentifier("folderGridReset")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Folder grid size")
        .accessibilityIdentifier("gridSize")
    }

    private var boardGridPicker: some View {
        HStack(spacing: 10) {
            gridStepper(
                title: "Columns",
                value: grid.columnCount,
                range: GridLayout.allowedColumnRange,
                identifier: "gridColumns",
                accessibility: "columns"
            ) { grid.setColumnCount($0) }
            gridStepper(
                title: "Rows",
                value: grid.rowCount,
                range: GridLayout.allowedRowRange,
                identifier: "gridRows",
                accessibility: "rows"
            ) { grid.setRowCount($0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grid size")
        .accessibilityIdentifier("gridSize")
    }

    private func gridStepper(
        title: String,
        value: Int,
        range: ClosedRange<Int>,
        identifier: String,
        accessibility: String,
        set: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Button {
                set(value - 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 16, weight: .heavy))
                    .frame(width: 36, height: 44)
            }
            .disabled(value <= range.lowerBound)
            .accessibilityLabel("Fewer \(accessibility)")
            .accessibilityIdentifier("\(identifier)Minus")

            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                Text("\(value)")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(Theme.cream)
            .frame(minWidth: 64)
            .accessibilityLabel("\(value) \(accessibility)")
            .accessibilityIdentifier("\(identifier)")
            .accessibilityValue("\(value)")

            Button {
                set(value + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .heavy))
                    .frame(width: 36, height: 44)
            }
            .disabled(value >= range.upperBound)
            .accessibilityLabel("More \(accessibility)")
            .accessibilityIdentifier("\(identifier)Plus")
        }
        .foregroundStyle(Theme.cream)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.cream.opacity(0.65), lineWidth: 3)
        )
    }

    /// Folder Home / Back — not the sentence-strip backspace (that control is already labeled Back).
    private var folderNav: some View {
        HStack(spacing: chrome.isCompact ? 6 : 10) {
            if mode.showsHomeButton {
            Button {
                if store.advanceGuide(ifMatching: "folderHome") { return }
                if store.isGuidingSearch { return }
                store.goHome()
                mode.noteInteraction()
                Task { await store.refresh() }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "house.fill")
                        .font(.system(size: 20, weight: .bold))
                    Text("Home")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                }
                .frame(minWidth: chrome.isCompact ? 52 : 76, minHeight: 56)
                .foregroundStyle(Theme.cream)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.cream.opacity(store.isAtRoot ? 0.28 : 0.75), lineWidth: 3)
                )
            }
            .disabled(store.isAtRoot && !store.isGuideHighlighted("folderHome"))
            .opacity(store.isGuideDimmed("folderHome") ? 0.3 : (store.isAtRoot ? 0.45 : 1))
            .accessibilityIdentifier("folderHome")
            .scanTarget("folderHome")
            .accessibilityLabel("Home")
            .accessibilityHint("Returns to the first board")
            }

            Button {
                if store.isGuidingSearch { return }
                store.goBack()
                mode.noteInteraction()
                Task { await store.refresh() }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 20, weight: .bold))
                    Text("Back")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                }
                .frame(minWidth: chrome.isCompact ? 52 : 76, minHeight: 56)
                .foregroundStyle(Theme.cream)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.cream.opacity(store.isAtRoot ? 0.28 : 0.75), lineWidth: 3)
                )
            }
            .disabled(store.isAtRoot)
            .opacity(store.isAtRoot ? 0.45 : 1)
            .accessibilityIdentifier("folderBack")
            .scanTarget("folderBack")
            .accessibilityLabel("Folder back")
            .accessibilityHint("Returns to the parent board")
        }
    }

    private var title: some View {
        // On a phone in caregiver mode the profile row below already names the child and the
        // Done/Edit button shows the mode, so the title keeps just the folder name.
        let slim = chrome.isCompact && mode.showsProfileSwitcher
        return VStack(alignment: .leading, spacing: 2) {
            if !slim {
            // Narrow phones drop to a smaller name, then to just the profile pill, rather than
            // squeezing either one into a sliver.
            ViewThatFits(in: .horizontal) {
                appName(chrome.isCompact ? .headline : .title2)
                appName(.footnote)
                Color.clear.frame(width: 0, height: 0)
            }
            Text(profiles.activeName)
                .lineLimit(1)
                .fixedSize()
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.cream)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Theme.coral)
                .clipShape(Capsule())
                .accessibilityIdentifier("activeProfile")
                .accessibilityLabel("Active profile \(profiles.activeName)")
            }
            if let folderName = store.currentFolderName {
                Text(folderName)
                    .lineLimit(slim ? 2 : nil)
                    .minimumScaleFactor(slim ? 0.8 : 1)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.cream.opacity(0.9))
                    .accessibilityIdentifier("currentFolderName")
            }
            if mode.isCaregiver {
                Text(mode.showsEditChrome ? "Caregiver · Edit" : "Caregiver")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.cream)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Theme.coral)
                    .clipShape(Capsule())
                    .accessibilityLabel("Caregiver mode is on")
            }
        }
        .padding(.trailing, 8)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: CaregiverMode.unlockHoldDuration) {
            requestCaregiverUnlock()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("boardTitle")
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Hold to unlock caregiver tools")
    }

    private func appName(_ style: Font.TextStyle) -> some View {
        Text("Hope's Voice")
            .font(.system(style, design: .rounded).weight(.heavy))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Theme.cream)
    }

    private var addChrome: some View {
        VStack(alignment: .leading, spacing: 10) {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 16) {
            Button {
                openNewButtonEditor()
            } label: {
                Text("+ Add button")
                    .font(.system(size: chrome.isCompact ? 16 : 22, weight: .heavy, design: .rounded))
                    .frame(minWidth: chrome.isCompact ? 108 : 148, minHeight: chrome.isCompact ? 52 : 64)
                    .foregroundStyle(Theme.cream)
                    .background(Theme.coral)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .accessibilityLabel("Add button")
            .accessibilityIdentifier("addButton")

            if showsCoreWordHome {
                Text("6 across")
                    .font(.system(size: chrome.isCompact ? 16 : 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.cream)
                    .padding(.horizontal, 12)
                    .frame(minHeight: chrome.isCompact ? 52 : 64)
                    .accessibilityLabel("Core words always sit 6 across, in the same rows on every device")
                    .accessibilityIdentifier("coreWordsSixAcross")
            } else {
                gridPicker
            }

            TextField("type a word", text: $draft)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(Theme.cream)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .focused($fieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await submit() } }
                .accessibilityLabel("Word to add")
                .accessibilityIdentifier("addWordField")
                .disabled(store.isAdding)

            Button {
                Task { await submit() }
            } label: {
                Group {
                    if store.isAdding {
                        ProgressView()
                            .tint(Theme.cream)
                            .scaleEffect(1.3)
                    } else {
                        Text("Add")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                    }
                }
                .frame(minWidth: 112, minHeight: 64)
                .foregroundStyle(Theme.cream)
                .background(canAdd ? Theme.coral : Theme.coral.opacity(0.4))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .disabled(!canAdd)
            .accessibilityLabel("Add word")
            .accessibilityIdentifier("addWord")

            Button {
                Task { await submitFolder() }
            } label: {
                Text("Folder")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .frame(minWidth: 100, minHeight: 64)
                    .foregroundStyle(Theme.cream)
                    .background(canAdd ? Theme.slate : Theme.slate.opacity(0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .disabled(!canAdd)
            .accessibilityLabel("Add folder")
            .accessibilityIdentifier("addFolder")

            if mode.showsVoiceChrome {
                voiceMicButton
            }
        }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            messageBarSettings
        }
        }
    }

    private var messageBarSettings: some View {
        HStack(spacing: 16) {
            messageBarToggle(MessageBarSettings.speakOnTapTitle, isOn: speakOnTapBinding, identifier: "speakOnTap")
            messageBarToggle(MessageBarSettings.speakOnBarTapTitle, isOn: speakOnBarTapBinding, identifier: "speakOnBarTap")
            messageBarToggle(MessageBarSettings.clearAfterSpeakTitle, isOn: clearAfterSpeakBinding, identifier: "clearAfterSpeak")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("messageBarSettings")
    }

    private func messageBarToggle(_ title: String, isOn: Binding<Bool>, identifier: String) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.cream)
        }
        .tint(Theme.coral)
        .accessibilityIdentifier(identifier)
    }

    private var speakOnTapBinding: Binding<Bool> {
        Binding(
            get: { store.messageBar.speakOnTap },
            set: {
                var next = store.messageBar
                next.speakOnTap = $0
                store.setMessageBar(next)
            }
        )
    }

    private var speakOnBarTapBinding: Binding<Bool> {
        Binding(
            get: { store.messageBar.speakOnBarTap },
            set: {
                var next = store.messageBar
                next.speakOnBarTap = $0
                store.setMessageBar(next)
            }
        )
    }

    private var clearAfterSpeakBinding: Binding<Bool> {
        Binding(
            get: { store.messageBar.clearAfterSpeak },
            set: {
                var next = store.messageBar
                next.clearAfterSpeak = $0
                store.setMessageBar(next)
            }
        )
    }

    /// Caregiver-only on-device mic. Kid mode never mounts this control.
    private var voiceMicButton: some View {
        Button {
            guard mode.showsVoiceChrome else { return }
            fieldFocused = false
            searchFieldFocused = false
            voice.clearError()
            Task { await voice.toggle() }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: voice.isListening ? "mic.fill" : "mic")
                    .font(.system(size: 22, weight: .bold))
                Text(voice.isListening ? "Stop" : "Mic")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
            }
            .frame(minWidth: 88, minHeight: 64)
            .foregroundStyle(Theme.cream)
            .background(voice.isListening ? Theme.coral : Theme.slate)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityLabel(voice.isListening ? "Stop listening" : "Add word by voice")
        .accessibilityIdentifier("voiceAddMic")
        .disabled(store.isAdding)
    }

    /// Caregiver search, or the child if the caregiver has turned that on.
    private var showsSearchChrome: Bool {
        !isSelecting && (mode.showsSearchChrome || store.settings.childCanSearchEnabled)
    }

    /// Results (or past searches) replace the board, so the core and recents rows step aside.
    private var isShowingSearchResults: Bool {
        showsSearchChrome && !store.isGuidingSearch
            && (!store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || searchFieldFocused)
    }

    /// Find a word on any board or folder. Separate from Add so a query cannot POST a card.
    private var searchChrome: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.ink.opacity(0.5))
                .accessibilityHidden(true)

            TextField("Find a word", text: searchQueryBinding)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .focused($searchFieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { store.recordRecentSearch(); searchFieldFocused = false }
                .accessibilityLabel("Find a word")
                .accessibilityIdentifier("boardSearchField")

            if !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    store.setSearchQuery("")
                    searchFieldFocused = false
                } label: {
                    Text("Clear")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .frame(minWidth: 88, minHeight: 56)
                        .foregroundStyle(Theme.cream)
                        .background(Theme.slate)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("clearBoardSearch")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .background(Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var searchQueryBinding: Binding<String> {
        Binding(
            get: { store.searchQuery },
            set: { store.setSearchQuery($0) }
        )
    }

    /// Sticky core vocabulary. Always on-screen at root and inside folders;
    /// kid mode can tap it; caregiver Edit does not hide it.
    private var coreRow: some View {
        HStack(spacing: chrome.coreSpacing) {
            ForEach(store.coreCards) { card in
                coreOrRecentCell(card, id: "core:\(card.slug)", identifier: "coreWord-\(card.slug)") {
                    guard store.acceptTouch() else { return }
                    store.tapCore(card)
                }
            }
        }
        .padding(.horizontal, chrome.corePadding)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .frame(height: chrome.coreRowHeight + 16)
        .background(Theme.slate)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Core words")
        .accessibilityIdentifier("coreRow")
        .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: handleTouchSelect, onExtra: handleTouchExtra)
    }

    /// Sticky Recents. Hidden when empty. Same cream/ink/slate cells as cores.
    /// Stays outside the grid ScrollView so it remains visible inside folders.
    private var recentsRow: some View {
        // Same fixed-width cells as the core row and at most `recentsLimit` of them, so the row
        // always fits the screen and never scrolls.
        HStack(spacing: chrome.coreSpacing) {
            ForEach(store.recentCards) { card in
                coreOrRecentCell(
                    card,
                    id: "recent:\(card.slug)",
                    identifier: "recentWord-\(card.slug)",
                    label: store.displayLabel(for: card)
                ) {
                    store.tapRecent(card)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, chrome.corePadding)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .frame(height: chrome.coreRowHeight + 16)
        .background(Theme.slate)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recents")
        .accessibilityIdentifier("recentsRow")
        .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: handleTouchSelect, onExtra: handleTouchExtra)
    }

    private var board: some View {
        Group {
            if store.showsEmptyBoard && !mode.isEditing {
                ScrollView {
                    emptyBoard
                        .padding(.top, 48)
                }
            } else if isShowingSearchResults {
                SearchResultsView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.hasImportedBoard {
                // Imported boards fill the remaining space with equal cells so a
                // 4×6 page fits (including empty rows, which keeps short folders
                // bottom-aligned when their cells are already on the last rows).
                importedBoardGrid
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.boardCellExpands, true)
            } else {
                defaultBoardGrid
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.boardCellExpands, true)
            }
        }
        .refreshable { await store.refresh() }
        .onPreferenceChange(BoardPageCountKey.self) { boardPageCount.count = max($0, 1) }
        .overlay(alignment: .bottom) {
            BoardPageControls(model: boardPageCount, store: store, page: $boardPage, isCompact: chrome.isCompact)
        }
    }

    /// The default board: exactly `columnCount` columns across the width and `rowCount`
    /// rows filling the height. Extra rows (more buttons than seats) scroll vertically;
    /// cells never get shorter than `chrome.minimumCellHeight` and never scroll sideways.

    private var defaultBoardGrid: some View {
        GeometryReader { geo in
            let slots = boardSlots
            let cols = max(store.importedBoardCols ?? defaultBoardColumns, 1)
            let occupiedRows = max((slots.lastIndex(where: { $0.item != nil }).map { $0 / cols + 1 } ?? 1), 1)
            // Kid mode grows a small board to fill the screen; Edit keeps every empty seat.
            let rowsForSize = mode.isEditing ? max(defaultBoardRows, occupiedRows) : occupiedRows
            let totalRows = mode.isEditing ? max((slots.count + cols - 1) / cols, rowsForSize) : occupiedRows
            let verticalPadding = chrome.gridPadding + chrome.highlightStroke
            let usableHeight = max(geo.size.height - geo.safeAreaInsets.bottom, 1)
            let alphabet = isAlphabetBoard
                ? LetterBoard.pageGrid(
                    cellCount: max(slots.filter { $0.item != nil }.count, 1),
                    available: CGSize(width: geo.size.width, height: usableHeight),
                    horizontalPadding: chrome.gridPadding,
                    verticalPadding: verticalPadding,
                    spacing: chrome.gridSpacing,
                    preferredCols: cols
                )
                : nil
            let displaySlots = alphabet.map { LetterBoard.reflow(slots, rows: $0.rows, cols: $0.cols) } ?? slots
            let gridCols = alphabet?.cols ?? cols
            let gridRows = alphabet?.rows ?? totalRows
            let cellWidth = alphabet?.cellWidth ?? chrome.cellWidth(columns: cols)
            let cellHeight = alphabet?.cellHeight ?? chrome.boardCellHeight(
                available: usableHeight,
                rows: max(rowsForSize, 1),
                cellWidth: cellWidth,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing
            )
            let visibleRows = alphabet?.rows ?? chrome.rowsThatFit(
                available: usableHeight,
                cellHeight: cellHeight,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing
            )
            let rowsPerPage = alphabet?.rows ?? max(forceRowsPerPage ?? visibleRows, 1)
            let pageCount = alphabet != nil ? 1 : BoardPaging.pageCount(totalRows: gridRows, rowsPerPage: rowsPerPage)
            let pageHeight = geo.size.height
            ScrollView(.vertical) {
                // A regular VStack + a hard frame, so a page is exactly the board
                // height. LazyVStack was sizing each page to the rows' intrinsic
                // height and the next row peeked at the bottom.
                VStack(spacing: 0) {
                    ForEach(0..<pageCount, id: \.self) { page in
                        ZStack(alignment: .top) {
                            Color.clear
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.fixed(cellWidth), spacing: chrome.gridSpacing), count: gridCols),
                                spacing: chrome.gridSpacing
                            ) {
                                ForEach(0..<(rowsPerPage * gridCols), id: \.self) { index in
                                    let slotIndex = page * rowsPerPage * gridCols + index
                                    Group {
                                        if slotIndex < gridRows * gridCols, slotIndex < displaySlots.count {
                                            boardSlotCell(displaySlots[slotIndex])
                                        } else {
                                            Color.clear
                                        }
                                    }
                                    .frame(width: cellWidth, height: cellHeight)
                                }
                            }
                            .padding(.horizontal, chrome.gridPadding)
                            .padding(.vertical, verticalPadding)
                        }
                        .frame(width: geo.size.width, height: pageHeight, alignment: .top)
                        .clipped()
                        .id(page)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition(id: boardPageBinding)
            .modifier(BoardScrollPaging(enabled: store.settings.scrollsByPage))
            .accessibilityIdentifier("boardScroll")
            .contentMargins(.bottom, 0, for: .scrollContent)
            .frame(width: geo.size.width, height: pageHeight)
            .clipped()
            .preference(key: BoardPageCountKey.self, value: pageCount)
            .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: handleTouchSelect, onExtra: handleTouchExtra)
        }
    }

    @ViewBuilder
    private var importedBoardGrid: some View {
        // A Grid of flexible cells has no intrinsic height. Take the size the
        // VStack offers and pass it down so empty rows still fill the page.
        GeometryReader { geo in
            filledImportGrid(
                slots: boardSlots,
                rows: importedDisplayRows,
                cols: max(store.importedBoardCols ?? viewportCols, 1)
            )
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onChange(of: store.folderPath) { old, new in
            if old != new { boardPage = 0 }
        }
    }

    /// Equal-sized cells that fill the board area, including empty rows, with vertical scrolling
    /// across all rows of multi-page imported boards.
    private func filledImportGrid(slots: [BoardSlot], rows: Int, cols: Int) -> some View {
        let rows = max(rows, 1)
        let cols = max(cols, 1)
        let verticalPadding = chrome.gridPadding + chrome.highlightStroke
        return GeometryReader { geo in
            let usableHeight = max(geo.size.height - geo.safeAreaInsets.bottom, 1)
            let isLandscape = geo.size.width > geo.size.height
            let alphabet = isAlphabetBoard
                ? LetterBoard.pageGrid(
                    cellCount: max(slots.filter { $0.item != nil }.count, 1),
                    available: CGSize(width: geo.size.width, height: usableHeight),
                    horizontalPadding: chrome.gridPadding,
                    verticalPadding: verticalPadding,
                    spacing: chrome.gridSpacing,
                    preferredCols: cols
                )
                : nil
            let displaySlots = alphabet.map { LetterBoard.reflow(slots, rows: $0.rows, cols: $0.cols) } ?? slots
            let displayLookup = Dictionary(uniqueKeysWithValues: displaySlots.map { ($0.coord, $0) })
            let gridCols = alphabet?.cols ?? cols
            let gridRows = alphabet?.rows ?? rows
            let cellWidth = alphabet?.cellWidth ?? chrome.cellWidth(columns: cols)
            let targetRows: Int = {
                if gridRows > viewportRows {
                    return viewportRows
                }
                let occupied = (0..<gridRows).filter { row in
                    (0..<gridCols).contains { col in
                        displayLookup[GridCoord(row: row, col: col)]?.item != nil
                    }
                }.count
                return mode.isEditing ? gridRows : max(occupied, 1)
            }()
            let cellHeight = alphabet?.cellHeight ?? chrome.boardCellHeight(
                available: usableHeight,
                rows: targetRows,
                cellWidth: cellWidth,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing,
                allowWideCells: isLandscape
            )
            let fittingRows = chrome.rowsThatFit(
                available: usableHeight,
                cellHeight: cellHeight,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing
            )
            let visibleRows = alphabet?.rows ?? min(fittingRows, viewportRows)
            let rowsPerPage = alphabet?.rows ?? max(forceRowsPerPage ?? visibleRows, 1)
            let pageCount = alphabet != nil ? 1 : BoardPaging.pageCount(totalRows: gridRows, rowsPerPage: rowsPerPage)
            let pageHeight = geo.size.height
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(0..<pageCount, id: \.self) { page in
                        ZStack(alignment: .top) {
                            Color.clear
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.fixed(cellWidth), spacing: chrome.gridSpacing), count: gridCols),
                                spacing: chrome.gridSpacing
                            ) {
                                ForEach(0..<(rowsPerPage * gridCols), id: \.self) { index in
                                    let row = page * rowsPerPage + index / gridCols
                                    let col = index % gridCols
                                    let coord = GridCoord(row: row, col: col)
                                    Group {
                                        if row < gridRows {
                                            boardSlotCell(displayLookup[coord] ?? .empty(coord))
                                        } else {
                                            Color.clear
                                        }
                                    }
                                    .frame(width: cellWidth, height: cellHeight)
                                }
                            }
                            .padding(.horizontal, chrome.gridPadding)
                            .padding(.vertical, verticalPadding)
                        }
                        .frame(width: geo.size.width, height: pageHeight, alignment: .top)
                        .clipped()
                        .id(page)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition(id: boardPageBinding)
            .modifier(BoardScrollPaging(enabled: store.settings.scrollsByPage))
            .accessibilityIdentifier("boardScroll")
            .contentMargins(.bottom, 0, for: .scrollContent)
            .frame(width: geo.size.width, height: pageHeight)
            .clipped()
            .preference(key: BoardPageCountKey.self, value: pageCount)
            .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: handleTouchSelect, onExtra: handleTouchExtra)
        }
    }

    /// Fixed row × column slots. Empty cells stay put so buttons never slide.
    private var boardSlots: [BoardSlot] {
        let slots = store.slots(
            rows: store.importedBoardRows ?? defaultBoardRows,
            columns: store.importedBoardCols ?? defaultBoardColumns,
            editing: mode.isEditing
        )
        // Kid and caregiver viewing: empty rows at the top slide away so the buttons start
        // at the top (#213). Edit keeps every saved seat so moves save real positions.
        guard store.hasImportedBoard, !mode.isEditing, !isAlphabetBoard else { return slots }
        return BoardSlot.droppingEmptyTopRows(slots)
    }

    /// Rows the imported grid draws: the saved row count, less any empty top rows dropped for display.
    private var importedDisplayRows: Int {
        let saved = max(store.importedBoardRows ?? viewportRows, 1)
        guard !mode.isEditing, !isAlphabetBoard else { return saved }
        return max((boardSlots.map(\.coord.row).max() ?? -1) + 1, 1)
    }

    private var viewportRows: Int {
        max(store.hasImportedBoard ? store.settings.viewportRows : defaultBoardRows, 1)
    }

    private var viewportCols: Int {
        max(store.hasImportedBoard ? store.settings.viewportCols : defaultBoardColumns, 1)
    }

    /// Kid mode always shows the full current board. Caregiver search is a view over it.
    private var visibleBoardItems: [BoardItem] {
        mode.showsSearchChrome ? store.filteredCurrentItems : store.currentItems
    }

    private var emptyBoard: some View {
        let ink = Theme.contrastingInk(forBackgroundHex: store.settings.backgroundHex)
        return VStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(ink.opacity(0.35), style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                .frame(width: 280, height: 320)
                .overlay {
                    VStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 56, weight: .bold))
                            .foregroundStyle(ink.opacity(0.45))
                        Text("empty card")
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundStyle(ink.opacity(0.7))
                    }
                }
            Text("This board is empty.")
                .font(.system(size: 36, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)
            Text(emptyBoardHint)
                .font(.system(size: 22, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 560)
            if store.isLoading {
                ProgressView("Looking for cards on the server…")
                    .font(.system(.title3, design: .rounded))
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 80)
    }

    @ViewBuilder
    private var sentenceStrip: some View {
        if store.messageBar.style == "compactBlue" {
            compactMessageBar
        } else {
        HStack(alignment: .center, spacing: chrome.stripSpacing) {
            Button {
                store.speakStrip()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: chrome.stripIconSize, weight: .bold))
                    Text("Speak")
                        .font(.system(size: chrome.stripLabelSize, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: chrome.speakWidth, height: chrome.stripHeight)
                .foregroundStyle(Theme.cream)
                .background(store.strip.isEmpty ? Theme.coral.opacity(0.4) : Theme.coral)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .disabled(store.strip.isEmpty)
            .accessibilityIdentifier("speakSentence")
            .scanTarget("speakSentence")
            .accessibilityLabel("Speak sentence")

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: chrome.stripChipSpacing) {
                        if store.strip.isEmpty {
                            Text(chrome.isCompact ? "Tap cards to talk" : "Tap cards to build a sentence")
                                .font(.system(size: chrome.stripPlaceholderSize, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .padding(.horizontal, 8)
                        } else {
                            ForEach(store.strip.chips) { chip in
                                let pictured = store.pictureCard(forChip: chip)
                                StripChipView(
                                    card: chip.card,
                                    label: store.chipLabel(chip),
                                    image: store.image(for: pictured),
                                    remoteURL: pictured.imageURL.isEmpty ? nil : store.remoteImageURL(for: pictured)
                                )
                                .id(chip.id)
                                .accessibilityIdentifier("stripChip-\(store.strip.chips.firstIndex(of: chip) ?? 0)")
                                // Hold or double-tap a word on the bar to change its form.
                                .touchSelectTarget("chip:\(chip.id.uuidString)")
                                .optionalLongPress(enabled: touchLogic.extra == .hold) { showChipForms(chip) }
                                .accessibilityAction(named: "Word forms") { showChipForms(chip) }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: chrome.stripHeight)
                    .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: { _ in }, onExtra: handleTouchExtra)
                }
                .onChange(of: store.strip.chips.count) {
                    if let last = store.strip.chips.last {
                        // Scroll immediately; a 200 ms animated scroll wakes the main loop at 60 Hz
                        // once the strip overflows and stretches tap settle into the next burst tap (#148).
                        proxy.scrollTo(last.id, anchor: .trailing)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minWidth: chrome.minimumChipWellWidth)
            .frame(height: chrome.stripHeight)
            .background(Theme.cream)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.ink.opacity(0.22), lineWidth: 3)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                store.tapBar()
            }
            .accessibilityIdentifier("sentenceStrip")
            .accessibilityHint("Tap to speak the sentence")

            Button {
                store.backspaceStrip()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "delete.backward.fill")
                        .font(.system(size: chrome.stripIconSize, weight: .bold))
                    Text("Back")
                        .font(.system(size: chrome.stripLabelSize, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: chrome.sideButtonWidth, height: chrome.stripHeight)
                .foregroundStyle(Theme.ink)
                .background(Theme.cream)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.ink.opacity(0.35), lineWidth: 3)
                )
            }
            .disabled(store.strip.isEmpty)
            .accessibilityIdentifier("backspaceSentence")
            .scanTarget("backspaceSentence")
            .accessibilityLabel("Backspace")

            Button {
                store.clearStrip()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "xmark")
                        .font(.system(size: chrome.stripIconSize, weight: .bold))
                    Text("Clear")
                        .font(.system(size: chrome.stripLabelSize, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: chrome.sideButtonWidth, height: chrome.stripHeight)
                .foregroundStyle(Theme.cream)
                .background(store.strip.isEmpty ? Theme.slate.opacity(0.45) : Theme.slate)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .disabled(store.strip.isEmpty)
            .accessibilityIdentifier("clearSentence")
            .scanTarget("clearSentence")
            .accessibilityLabel("Clear sentence")
        }
        .padding(.horizontal, chrome.stripPadding)
        .padding(.vertical, chrome.stripVerticalPadding)
        .background(Theme.board)
        }
    }

    private var compactMessageBar: some View {
        let barColor = Color(hex: store.messageBar.backgroundHex ?? "0000CB") ?? Color(red: 0, green: 0, blue: 0.8)
        return HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 10) {
                    if store.strip.isEmpty {
                        Text(" ")
                            .frame(minHeight: 52)
                    } else {
                        ForEach(store.strip.chips) { chip in
                            VStack(spacing: 2) {
                                Text(store.chipLabel(chip))
                                    .font(.system(size: 13, weight: .bold, design: .serif).italic())
                                    .foregroundStyle(Color(white: 0.82))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                if let image = store.image(for: chip.card) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 36, height: 28)
                                        .clipped()
                                } else {
                                    Color.white.opacity(0.15)
                                        .frame(width: 36, height: 28)
                                }
                            }
                            .id(chip.id)
                            .accessibilityIdentifier("stripChip-\(store.strip.chips.firstIndex(of: chip) ?? 0)")
                            .touchSelectTarget("chip:\(chip.id.uuidString)")
                            .optionalLongPress(enabled: touchLogic.extra == .hold) { showChipForms(chip) }
                            .accessibilityAction(named: "Word forms") { showChipForms(chip) }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .touchSelectSurface(logic: touchLogic, enabled: !mode.isEditing, onSelect: { _ in }, onExtra: handleTouchExtra)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                store.tapBar()
            }
            .accessibilityIdentifier("sentenceStrip")
            .accessibilityHint("Tap to speak the sentence")

            if store.messageBar.showDeleteLast {
                Button {
                    store.backspaceStrip()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.black))
                }
                .disabled(store.strip.isEmpty)
                .accessibilityIdentifier("backspaceSentence")
                .scanTarget("backspaceSentence")
                .accessibilityLabel("Delete last")
                .padding(.trailing, 8)
            }
        }
        .frame(height: 57)
        .background(barColor)
    }

    private var hiddenList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Hidden cards")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("These stay off the kid board until you Unhide them. They are not deleted on the server.")
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.muted)
                if store.hiddenCards.isEmpty {
                    Text("No hidden cards.")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 24)
                } else {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(store.hiddenCards) { card in
                            VStack(spacing: 10) {
                                CardCell(
                                    card: card,
                                    label: store.displayLabel(for: card),
                                    image: store.image(for: card),
                                    remoteURL: store.remoteImageURL(for: card),
                                    revision: store.imageRevision[card.slug, default: 0],
                                    highlighted: false,
                                    hasRecordedVoice: store.hasRecordedVoice(card.slug)
                                )
                                Button {
                                    store.unhide(card.slug)
                                } label: {
                                    Text("Unhide")
                                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                                        .frame(maxWidth: .infinity, minHeight: 52)
                                        .foregroundStyle(Theme.cream)
                                        .background(Theme.slate)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .accessibilityLabel("Unhide \(card.word)")
                                .accessibilityIdentifier("unhideCard-\(card.slug)")
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("hiddenBoard")
    }

    @ViewBuilder
    private func boardSlotCell(_ slot: BoardSlot) -> some View {
        switch slot {
        case .empty(let coord):
            emptyCell(at: coord)
        case .hidden(let item, let coord):
            boardCell(item, at: coord, dimmed: true)
        case .comingSoon(let item, let coord):
            boardCell(item, at: coord, dimmed: true, comingSoon: true)
        case .item(let item, let coord):
            boardCell(item, at: coord, dimmed: false)
        }
    }

    private func emptyCell(at coord: GridCoord) -> some View {
        let canAdd = mode.isEditing
        return Button {
            if canAdd {
                editorDraft = store.draftForNewButton(at: coord)
            }
        } label: {
            RoundedRectangle(cornerRadius: chrome.isCompact ? 16 : 22, style: .continuous)
                .stroke(canAdd ? Theme.ink.opacity(0.35) : Color.clear, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                .background(
                    RoundedRectangle(cornerRadius: chrome.isCompact ? 16 : 22, style: .continuous)
                        .fill(canAdd ? Theme.cream.opacity(0.35) : Color.clear)
                )
                .overlay {
                    if canAdd {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: chrome.isCompact ? 22 : 28, weight: .bold))
                            Text("Add")
                                .font(.system(size: chrome.isCompact ? 14 : 18, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(Theme.ink.opacity(0.45))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(!canAdd)
        .accessibilityLabel("Add button")
        .accessibilityHint("Adds a button in this cell")
        .accessibilityIdentifier("emptyCell-\(coord.row)-\(coord.col)")
        .allowsHitTesting(canAdd)
    }

    /// Marks a hidden button in Edit (it is not on the child's board).
    private var hiddenBadge: some View {
        Image(systemName: "eye.slash.fill")
            .font(.system(size: chrome.isCompact ? 13 : 17, weight: .bold))
            .foregroundStyle(Theme.cream)
            .padding(chrome.isCompact ? 5 : 7)
            .background(Circle().fill(Theme.slate))
            .padding(4)
    }

    private var comingSoonBadge: some View {
        Image(systemName: "clock.fill")
            .font(.system(size: chrome.isCompact ? 13 : 17, weight: .bold))
            .foregroundStyle(Theme.cream)
            .padding(chrome.isCompact ? 5 : 7)
            .background(Circle().fill(Theme.slate))
            .padding(4)
            .accessibilityIdentifier("comingSoonMark")
    }

    private var selectedBadge: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: chrome.isCompact ? 18 : 22, weight: .bold))
            .foregroundStyle(Theme.cream)
            .background(Circle().fill(Theme.coral))
            .padding(4)
            .accessibilityIdentifier("multiEditChecked")
    }

    private func selectAllEditable() {
        selectedIDs = Set(store.selectableItems(rows: defaultBoardRows, columns: defaultBoardColumns).map(\.id))
    }

    private func deleteSelected(_ ids: [String]) async {
        // Words first so a selected folder is empty of those words, then folders.
        for id in ids where !id.hasPrefix("folder:") {
            await store.deleteCardAfterConfirm(id)
        }
        for id in ids where id.hasPrefix("folder:") {
            await store.deleteFolderAfterConfirm(String(id.dropFirst("folder:".count)))
        }
    }

    private var multiColorSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Color")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.ink)
                Text("This color is the background of every selected button.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                HStack(spacing: 12) {
                    ForEach(ButtonEditorSheet.palette, id: \.self) { swatch in
                        Button {
                            store.recolorItems(Array(selectedIDs), backgroundHex: swatch)
                            showingMultiColor = false
                        } label: {
                            Circle()
                                .fill(Color(hex: swatch) ?? .gray)
                                .frame(width: 36, height: 36)
                                .overlay(Circle().stroke(Theme.ink.opacity(0.35), lineWidth: 1))
                        }
                        .accessibilityIdentifier("multiEditSwatch-\(swatch)")
                    }
                }
                Spacer()
            }
            .padding(20)
            .background(Theme.board.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingMultiColor = false }
                }
            }
        }
        .presentationDetents([.height(260)])
    }

    private var multiMoveSheet: some View {
        NavigationStack {
            List {
                Button("Home") {
                    store.moveItems(Array(selectedIDs), toFolder: nil)
                    selectedIDs = []
                    showingMultiMove = false
                }
                .accessibilityIdentifier("multiEditMoveHome")
                ForEach(store.availableFolderLinks, id: \.id) { folder in
                    Button {
                        store.moveItems(Array(selectedIDs), toFolder: folder.id)
                        selectedIDs = []
                        showingMultiMove = false
                    } label: {
                        Text(folder.name)
                    }
                    .accessibilityIdentifier("multiEditMove-\(folder.id)")
                }
            }
            .navigationTitle("Move to")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingMultiMove = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private func boardCell(_ item: BoardItem, at coord: GridCoord? = nil, dimmed: Bool = false, comingSoon: Bool = false) -> some View {
        let label = store.displayLabel(for: item)
        let style = store.style(for: item)
        let background = Color(hex: style.backgroundHex) ?? Theme.cream
        let border = Color(hex: style.borderHex) ?? Theme.cardStroke
        switch item {
        case .word(let card):
            PressTracking(
                enabled: mode.isEditing || !store.settings.usesCustomTouch,
                onPress: { store.touchDown(on: card) },
                onHold: { handleWordHold(card) }
            ) {
                ZStack(alignment: .topTrailing) {
                    // Its own observation scope: a tap changes `lastSpokenSlug`, and only the tiles
                    // that read it redraw, not the whole board.
                    Isolated {
                        CardCell(
                            card: card,
                            label: label,
                            image: store.image(for: card),
                            remoteURL: store.remoteImageURL(for: card),
                            revision: store.imageRevision[card.slug, default: 0],
                            highlighted: store.lastSpokenSlug == card.slug || store.isGuideHighlighted(item.id),
                            backgroundColor: background,
                            borderColor: border,
                            fillHex: style.backgroundHex,
                            hasRecordedVoice: store.hasRecordedVoice(card.slug),
                            contentMode: style.contentMode
                        )
                    }
                }
            }
            .opacity((dimmed || store.isGuideDimmed(item.id)) ? 0.45 : 1)
            .allowsHitTesting(!store.isGuideDimmed(item.id))
            .touchSelectTarget(item.id)
            .overlay(alignment: .topTrailing) {
                if comingSoon { comingSoonBadge }
                else if dimmed { hiddenBadge }
            }
            .overlay(alignment: .topLeading) {
                if isSelecting, selectedIDs.contains(item.id) { selectedBadge }
            }
            .optionalTap(enabled: mode.isEditing || !store.settings.usesCustomTouch) { handleBoardTap(item, at: coord) }
            .modifier(BoardReorderSupport(
                itemID: item.id,
                enabled: mode.showsEditChrome && !isSelecting,
                draggingItemID: $draggingItemID,
                store: store
            ))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { handleBoardTap(item, at: coord) }
            .accessibilityAction(named: "Word forms") { showForms(card) }
            .accessibilityLabel(label)
            .accessibilityValue(comingSoon ? "Coming soon" : (dimmed ? "Hidden" : ""))
            .accessibilityHint("Adds this word to the sentence")
            .accessibilityIdentifier("card-\(card.slug)")
            .scanTarget("card-\(card.slug)")
        case .folder(let folder):
            ZStack(alignment: .topTrailing) {
                FolderCell(
                    folder: folder,
                    label: label,
                    image: store.image(for: folder),
                    remoteURL: store.remoteImageURL(for: folder),
                    revision: store.imageRevision[folder.id, default: 0],
                    backgroundColor: background,
                    borderColor: border,
                    fillHex: style.backgroundHex,
                    contentMode: style.contentMode
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity((dimmed || store.isGuideDimmed(item.id)) ? 0.45 : 1)
            .allowsHitTesting(!store.isGuideDimmed(item.id))
            .touchSelectTarget(item.id)
            .overlay(alignment: .topTrailing) {
                if comingSoon { comingSoonBadge }
                else if dimmed { hiddenBadge }
            }
            .overlay {
                if store.isGuideHighlighted(item.id) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.coral, lineWidth: 5)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if isSelecting, selectedIDs.contains(item.id) { selectedBadge }
            }
            .optionalTap(enabled: mode.isEditing || !store.settings.usesCustomTouch) { handleBoardTap(item, at: coord) }
            .modifier(BoardReorderSupport(
                itemID: item.id,
                enabled: mode.showsEditChrome && !isSelecting,
                draggingItemID: $draggingItemID,
                store: store
            ))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { handleBoardTap(item, at: coord) }
            .accessibilityLabel("\(label) folder")
            .accessibilityValue(comingSoon ? "Coming soon" : (dimmed ? "Hidden" : ""))
            .accessibilityHint("Opens this folder")
            .accessibilityIdentifier("folder-\(folder.id)")
            .scanTarget("folder-\(folder.id)")
        }
    }

    /// Hide / Delete / Rename plus a drag handle. Kid mode never mounts this.
    @ViewBuilder
    private func editChrome(for item: BoardItem, label: String) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            switch item {
            case .word(let card):
                Button {
                    pendingHide = card
                } label: {
                    editCapsule("Hide", fill: Theme.slate)
                }
                .accessibilityLabel("Hide \(label)")
                .accessibilityIdentifier("hideCard-\(card.slug)")

                Button {
                    pendingDelete = card
                } label: {
                    editCapsule("Delete", fill: Theme.coral)
                }
                .accessibilityLabel("Delete \(label) forever")
                .accessibilityIdentifier("deleteCard-\(card.slug)")

                Button {
                    pendingRenameSlug = card.slug
                    pendingRenameFallback = card.word
                    renameDraft = store.displayLabel(for: card)
                } label: {
                    editCapsule("Rename", fill: Theme.slate)
                }
                .accessibilityLabel("Rename \(label)")
                .accessibilityIdentifier("renameCard-\(card.slug)")
            case .folder(let folder):
                Button {
                    pendingDeleteFolder = folder
                } label: {
                    editCapsule("Delete", fill: Theme.coral)
                }
                .accessibilityLabel("Delete \(label) folder")
                .accessibilityIdentifier("deleteFolder-\(folder.id)")

                Button {
                    pendingRenameSlug = folder.id
                    pendingRenameFallback = folder.name
                    renameDraft = store.displayLabel(for: folder)
                } label: {
                    editCapsule("Rename", fill: Theme.slate)
                }
                .accessibilityLabel("Rename \(label) folder")
                .accessibilityIdentifier("renameFolder-\(folder.id)")
            }
        }
        .padding(12)
    }

    private func dragHandle(itemID: String) -> some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 18, weight: .heavy))
            .foregroundStyle(Theme.cream)
            .frame(width: 40, height: 36)
            .background(Theme.slate)
            .clipShape(Capsule())
            .accessibilityLabel("Drag to reorder")
            .accessibilityIdentifier("dragHandle-\(itemID)")
    }

    private func editCapsule(_ title: String, fill: Color) -> some View {
        Text(title)
            .font(.system(size: 18, weight: .heavy, design: .rounded))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(Theme.cream)
            .background(fill)
            .clipShape(Capsule())
    }

    private var columns: [GridItem] {
        chrome.gridItems
    }

    private var emptyBoardHint: String {
        if mode.showsAddChrome {
            return "Type a word up top and tap Add.\nHope's Voice will make the picture and the voice."
        }
        return "Ask a grown-up to add a word.\nHope's Voice will make the picture and the voice."
    }

    private var caregiverBanner: some View {
        HStack(spacing: 12) {
            Text(mode.showsEditChrome ? "Caregiver mode is on · Edit" : "Caregiver mode is on")
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.cream)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            caregiverPINButton
            Button("Lock") { lockEditing() }
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cream, lineWidth: 2))
                .accessibilityLabel("Lock")
                .accessibilityIdentifier("caregiverBannerLock")
        }
        .padding(.horizontal, chrome.isCompact ? 12 : 24)
        .padding(.vertical, 8)
        .background(Theme.coral)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caregiverIndicator")
        .accessibilityLabel("Caregiver mode is on")
    }

    private var boardPageBinding: Binding<Int?> {
        Binding(
            get: { boardPage },
            set: { boardPage = BoardPaging.clamp($0 ?? 0, count: boardPageCount.count) }
        )
    }

    private var pinSheetBinding: Binding<CaregiverPINChallenge?> {
        Binding(
            get: { pinSheetPurpose ?? mode.pinChallenge },
            set: { newValue in
                pinSheetPurpose = newValue
                if newValue == nil { mode.cancelPIN() }
            }
        )
    }

    /// Floating pill under the top bar, so the board does not jump when it appears.
    @ViewBuilder private var editHoldHintToast: some View {
        if let hint = editHoldHint, !mode.isCaregiver {
            Label(hint, systemImage: "hand.tap.fill")
                .font(.system(chrome.isCompact ? .subheadline : .headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Capsule().fill(Theme.cream))
                .overlay(Capsule().stroke(Theme.coral, lineWidth: 2))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                .padding(.trailing, chrome.isCompact ? 8 : 20)
                .alignmentGuide(.bottom) { $0[.top] - 6 }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("holdToEditHint")
        }
    }

    private func showEditHoldHint(_ hint: String) {
        editHoldHintToken += 1
        let token = editHoldHintToken
        withAnimation(.easeOut(duration: 0.2)) { editHoldHint = hint }
        UIAccessibility.post(notification: .announcement, argument: hint)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            guard token == editHoldHintToken else { return }
            withAnimation(.easeIn(duration: 0.25)) { editHoldHint = nil }
        }
    }

    /// Optional caregiver PIN, set or changed right from Edit mode.
    private var caregiverPINButton: some View {
        Button {
            if mode.hasPIN {
                showingPINOptions = true
            } else {
                pinSheetPurpose = .create
            }
        } label: {
            Label(mode.hasPIN ? "PIN on" : "PIN off", systemImage: mode.hasPIN ? "lock.fill" : "lock.open")
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(mode.hasPIN ? Theme.coral : Theme.cream)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(mode.hasPIN ? Theme.cream : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.cream, lineWidth: 2)
                        )
                )
        }
        .accessibilityLabel(mode.hasPIN ? "Caregiver PIN is on" : "Caregiver PIN is off")
        .accessibilityHint(mode.hasPIN ? "Change or turn off the PIN" : "Add a 4-digit PIN that is asked before editing")
        .accessibilityIdentifier("editPINButton")
        .confirmationDialog("Caregiver PIN", isPresented: $showingPINOptions, titleVisibility: .visible) {
            Button("Change PIN") { pinSheetPurpose = .change }
                .accessibilityIdentifier("editChangePIN")
            Button("Turn off PIN", role: .destructive) { pinSheetPurpose = .remove }
                .accessibilityIdentifier("editRemovePIN")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The PIN is asked after holding Edit for 3 seconds.")
        }
    }

    private func requestCaregiverUnlock() {
        if mode.requestUnlock(enterEdit: true) == .needsPIN {
            pinSheetPurpose = .unlock
        }
    }

    private func lockEditing() {
        fieldFocused = false
        searchFieldFocused = false
        draft = ""
        store.setSearchQuery("")
        showingHidden = false
        showingSettings = false
        showingProfiles = false
        isSelecting = false
        selectedIDs = []
        pendingHide = nil
        editorDraft = nil
        pendingVoiceWord = nil
        voice.cancel()
        pinSheetPurpose = nil
        mode.lock()
    }

    private func openNewButtonEditor() {
        let coord = store.firstEmptyCoord(rows: defaultBoardRows, columns: defaultBoardColumns)
            ?? GridCoord(row: defaultBoardRows, col: 0)
        editorDraft = store.draftForNewButton(at: coord)
        if !mode.isEditing {
            mode.enterEdit()
        }
    }

    private var touchLogic: TouchSelectLogic { TouchSelectLogic(settings: store.settings) }

    @ViewBuilder
    private func coreOrRecentCell(
        _ card: Card,
        id: String,
        identifier: String,
        label: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let cell = CoreWordCell(
            card: card,
            label: label,
            image: store.image(for: card),
            backgroundColor: Color(hex: store.style(forCard: card.slug).backgroundHex),
            fillHex: store.style(forCard: card.slug).backgroundHex,
            remoteURL: store.remoteImageURL(for: card),
            revision: store.imageRevision[card.slug, default: 0],
            highlighted: store.lastSpokenSlug == card.slug,
            contentMode: store.style(forCard: card.slug).contentMode
        )
        .frame(width: chrome.coreCellWidth)
        .touchSelectTarget(id)
        if store.settings.usesCustomTouch, !mode.isEditing {
            cell
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(label ?? card.word)
                .accessibilityHint("Adds this word to the sentence")
                .accessibilityIdentifier(identifier)
                .scanTarget(identifier)
                .accessibilityAction { action() }
                .accessibilityAction(named: "Word forms") { showForms(card) }
        } else {
            Button(action: action) { cell }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(label ?? card.word)
                .accessibilityHint("Adds this word to the sentence")
                .accessibilityIdentifier(identifier)
                .scanTarget(identifier)
                .optionalLongPress(enabled: true) { handleWordHold(card) }
                .accessibilityAction(named: "Word forms") { showForms(card) }
        }
    }

    private func handleTouchSelect(_ id: String) {
        if id.hasPrefix("core:") {
            let slug = String(id.dropFirst(5))
            if let card = store.coreCards.first(where: { $0.slug == slug }) {
                guard store.acceptTouch() else { return }
                store.tapCore(card)
            }
            return
        }
        if id.hasPrefix("recent:") {
            let slug = String(id.dropFirst(7))
            if let card = store.recentCards.first(where: { $0.slug == slug }) {
                store.tapRecent(card)
            }
            return
        }
        if id.hasPrefix("chip:") { return }
        if let item = store.currentItems.first(where: { $0.id == id })
            ?? store.filteredCurrentItems.first(where: { $0.id == id }) {
            handleBoardTap(item, at: nil)
        }
    }

    private func handleTouchExtra(_ id: String) {
        if id.hasPrefix("chip:") {
            let raw = String(id.dropFirst(5))
            if let chip = store.strip.chips.first(where: { $0.id.uuidString == raw }) {
                showChipForms(chip)
            }
            return
        }
        let slug: String
        if id.hasPrefix("core:") {
            slug = String(id.dropFirst(5))
        } else if id.hasPrefix("recent:") {
            slug = String(id.dropFirst(7))
        } else if case .word(let card)? = (store.currentItems.first(where: { $0.id == id })
            ?? store.filteredCurrentItems.first(where: { $0.id == id })) {
            handleTouchWordExtra(card)
            return
        } else {
            slug = id
        }
        if let card = store.coreCards.first(where: { $0.slug == slug })
            ?? store.recentCards.first(where: { $0.slug == slug })
            ?? store.cards.first(where: { $0.slug == slug }) {
            handleTouchWordExtra(card)
        }
    }

    /// A hold can jump; a double-tap still only opens word forms, so the two don't fight.
    private func handleTouchWordExtra(_ card: Card) {
        if store.settings.resolvedExtraAction == .hold {
            handleWordHold(card)
        } else {
            showForms(card)
        }
    }

    private func handleWordHold(_ card: Card) {
        guard !mode.isEditing, !store.isComingSoon(card.slug) else { return }
        if store.applyHoldFollowUp(for: card.slug) { return }
        showForms(card)
    }

    private func showChipForms(_ chip: SentenceChip) {
        guard store.wordForms(forChip: chip).count > 1 else { return }
        formsChip = chip
    }

    /// Long-press a word (not in Edit) for its plural, tenses, or other forms.
    private func showForms(_ card: Card) {
        guard !mode.isEditing, store.wordForms(for: card).count > 1 else { return }
        formsCard = card
    }

    private func handleBoardTap(_ item: BoardItem, at coord: GridCoord?) {
        mode.noteInteraction()
        if store.isGuidingSearch {
            if store.advanceGuide(ifMatching: item.id), case .folder = item {
                Task { await store.refresh() }
            }
            return
        }
        if !mode.isEditing, store.isComingSoon(item.id) { return }
        if mode.isEditing {
            if isSelecting {
                if selectedIDs.contains(item.id) {
                    selectedIDs.remove(item.id)
                } else {
                    selectedIDs.insert(item.id)
                }
                return
            }
            let at = coord ?? GridCoord(row: 0, col: 0)
            editorDraft = store.draftForExisting(item, at: at)
            return
        }
        guard store.acceptTouch() else { return }
        store.select(item)
        if case .folder = item {
            Task { await store.refresh() }
        }
    }

    private func saveEditor() async {
        guard let draft = editorDraft, draft.canSave else { return }
        editorBusy = true
        defer { editorBusy = false }
        if await store.saveEditorDraft(draft) != nil {
            editorDraft = nil
        }
    }

    private func deleteEditorItem() {
        guard let draft = editorDraft, let existingID = draft.existingID else { return }
        editorDraft = nil
        if existingID.hasPrefix("folder:") {
            let id = String(existingID.dropFirst("folder:".count))
            pendingDeleteFolder = store.grouping.folder(id: id)
        } else if let card = store.cards.first(where: { $0.slug == existingID }) {
            pendingDelete = card
        }
    }

    private var canAdd: Bool {
        !store.isAdding && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() async {
        let word = draft
        draft = ""
        fieldFocused = false
        await store.addWord(word)
    }

    private func submitFolder() async {
        let name = draft
        draft = ""
        fieldFocused = false
        await store.addFolder(name)
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            Task { @MainActor in
                // Keep access to the picked folder until every picture has been copied.
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                var file = url
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    if let found = findBoardFile(in: url) {
                        file = found
                    } else {
                        importError = "That folder does not contain a bestwishes.board/v1 JSON file."
                        return
                    }
                }
                await importBoard(from: file)
            }
        }
    }

    private func findBoardFile(in directory: URL) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let json = files.filter { $0.pathExtension.lowercased() == "json" }
        return json.first(where: { $0.lastPathComponent.contains("bestwishes") }) ?? json.first
    }

    private func importBoard(from url: URL, showBanner: Bool = true) async {
        do {
            if let data = try? Data(contentsOf: url), let share = try? FolderShareIO.decode(data) {
                pendingFolderShare = PendingFolderShare(share: share)
                return
            }
            try await store.importBoard(from: url)
            applyPagingLaunchArguments()
            if let cols = store.importedBoardCols {
                grid.setColumnCount(cols)
            }
            boardPage = 0
            if showBanner {
                store.banner = "Imported \(store.importedDocument?.boards.count ?? 0) boards."
            }
        } catch {
            importError = error.localizedDescription
        }
    }


    private func applyPagingLaunchArguments(_ args: [String] = ProcessInfo.processInfo.arguments) {
        if args.contains("-PageButtons") {
            store.settings.showPageButtons = true
        }
        if let idx = args.firstIndex(of: "-ScrollByPage"), args.indices.contains(idx + 1) {
            switch args[idx + 1].lowercased() {
            case "0", "false", "off", "no": store.settings.scrollByPage = false
            case "1", "true", "on", "yes": store.settings.scrollByPage = true
            default: break
            }
        }
    }

    @MainActor
    private func applyBoardPageLaunchHook(_ page: Int) async {
        for _ in 0..<40 {
            if store.hasImportedBoard, store.importedPageCount > page { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        boardPage = max(page, 0)
        // The vertical scroll view may not exist yet on the first assignment; set it again once on screen.
        try? await Task.sleep(for: .milliseconds(800))
        boardPage = max(page, 0)
    }

    /// Test hooks that make a caregiver edit through the same store calls the editor uses:
    /// `-SyncDemoLabel slug=Label` renames, `-SyncDemoHide slug` hides.
    private func applySyncDemoEdits(_ args: [String]) {
        if let idx = args.firstIndex(of: "-SyncDemoLabel"), args.indices.contains(idx + 1) {
            let parts = args[idx + 1].split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { store.setDisplayLabel(parts[1], for: parts[0]) }
        }
        if let idx = args.firstIndex(of: "-SyncDemoHide"), args.indices.contains(idx + 1) {
            store.hideAfterConfirm(args[idx + 1])
        }
    }

    /// Real core-word buttons, not `core:` placeholder tiles, so coming-soon ids match the grid.
    private var starterLaunchBoardIsReady: Bool {
        ["I", "my"].allSatisfy { word in
            store.cards.contains { store.displayLabel(for: $0).caseInsensitiveCompare(word) == .orderedSame }
        }
    }

    /// `-StarterBoard` and `-ShowMoreWords` wait until those buttons are loaded.
    /// `card-i` can already exist on My board before this runs, so tests should not use it as the ready signal.
    private func applyStarterLaunchHookIfNeeded(_ args: [String] = ProcessInfo.processInfo.arguments) {
        let starterBoard: StarterBoard? = {
            guard let idx = args.firstIndex(of: "-StarterBoard"), args.indices.contains(idx + 1) else { return nil }
            return StarterBoard(rawValue: args[idx + 1])
        }()
        let starterStyle: NotReadyStyle = {
            if let sidx = args.firstIndex(of: "-NotReady"), args.indices.contains(sidx + 1) {
                return NotReadyStyle(rawValue: args[sidx + 1]) ?? .comingSoon
            }
            return .comingSoon
        }()
        let showMoreWords = args.contains("-ShowMoreWords")
        guard starterBoard != nil || showMoreWords else { return }
        Task { @MainActor in
            for _ in 0..<100 {
                if starterLaunchBoardIsReady { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if let board = starterBoard {
                store.applyStarterBoard(board, style: starterStyle)
            }
            if showMoreWords {
                _ = store.showAFewMoreWords()
            }
        }
    }

    /// First-run and Help never appear in kid mode, even if a test hook tried to open them.
    private var caregiverChecklistPresented: Binding<Bool> {
        Binding(
            get: { mode.isCaregiver && help.showingChecklist },
            set: { help.showingChecklist = $0 }
        )
    }

    private var caregiverHelpPresented: Binding<Bool> {
        Binding(
            get: { mode.isCaregiver && help.showingHelp },
            set: { help.showingHelp = $0 }
        )
    }

    private func consumeLaunchArguments() {


        let args = ProcessInfo.processInfo.arguments
        grid.applySizeClassDefaultsIfNeeded(isCompact: horizontalSizeClass == .compact)
        mode.applyLaunchArguments(args)
        help.applyLaunchArguments(args)
        profiles.applyLaunchArguments(args, overlay: store, grid: grid)
        // Test hook: start from the default board's Home (drops a saved import and folder).
        if args.contains("-ClearRecents") {
            store.clearRecents()
        }
        if args.contains("-ClearImportedBoard") {
            store.clearAddedFolderShares()
            store.clearImportedBoard()
            store.resetStarterLaunchState()
            grid.resetToSizeClassDefaults(isCompact: horizontalSizeClass == .compact)
            store.goHome()
        }
        applyStarterLaunchHookIfNeeded(args)
        // Test hook: Ignore repeated taps for this launch only (not saved). After -ClearImportedBoard, which resets settings.
        if let idx = args.firstIndex(of: "-IgnoreRepeat"), args.indices.contains(idx + 1), let wait = Double(args[idx + 1]) {
            store.settings.ignoreRepeatSeconds = wait
        }
        // Test hook: start the Phrases page from the starters.
        if args.contains("-ResetPhrases") {
            for phrase in store.quickPhrases.phrases { store.deleteQuickPhrase(phrase) }
            for phrase in QuickPhrases.starters.phrases.reversed() { store.saveQuickPhrase(phrase) }
        }
        if let idx = args.firstIndex(of: "-RestoreBackup"), args.indices.contains(idx + 1),
           let data = try? Data(contentsOf: URL(fileURLWithPath: args[idx + 1])) {
            do {
                try store.restoreBackup(data)
                grid.applyProfile(store.activeProfile)
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
        grid.applyLaunchArguments(args)
        applySyncDemoEdits(args)
        if let idx = args.firstIndex(of: "-ExportBackup"), args.indices.contains(idx + 1) {
            try? store.makeBackupData().write(to: URL(fileURLWithPath: args[idx + 1]), options: .atomic)
        }
        if args.contains("-OpenSettings") { showingSettings = true }
        applyPagingLaunchArguments(args)
        if let idx = args.firstIndex(of: "-ForceRowsPerPage"), args.indices.contains(idx + 1),
           let rows = Int(args[idx + 1]) {
            forceRowsPerPage = max(rows, 1)
        }
        func hookFlag(_ name: String) -> Bool? {
            guard let idx = args.firstIndex(of: name), args.indices.contains(idx + 1) else {
                return args.contains(name) ? true : nil
            }
            switch args[idx + 1].lowercased() {
            case "0", "false", "off", "no": return false
            case "1", "true", "on", "yes": return true
            default: return true
            }
        }
        if let on = hookFlag("-SpeakLetters") { store.settings.speakTypedLetters = on }
        if let on = hookFlag("-SpeakWords") { store.settings.speakTypedWords = on }
        if let on = hookFlag("-SpeakSentences") { store.settings.speakTypedSentences = on }
        if let on = hookFlag("-SpeakPunctuation") { store.settings.speakTypedPunctuation = on }
        if let on = hookFlag("-BigKeys") { store.settings.bigKeyboardKeys = on }
        if let on = hookFlag("-MessageVolume") { store.settings.showMessageVolume = on }
        if let on = hookFlag("-ShowCoreRow") { store.settings.showCoreRow = on }
        if let on = hookFlag("-ShowRecents") { store.settings.showRecents = on }
        // Test hook: force the cream Speak/Back/Clear bar or the thin solid bar.
        if let idx = args.firstIndex(of: "-MessageBarStyle"), args.indices.contains(idx + 1) {
            switch args[idx + 1] {
            case "standard": store.setMessageBar(.standard)
            case "compactBlue": store.setMessageBar(.compactBlue)
            default: break
            }
        }
        if let idx = args.firstIndex(of: "-ImportFolder"), args.indices.contains(idx + 1) {
            let path = args[idx + 1]
            // A relative path is inside the app's Documents folder, so a device run can push a
            // board there (devicectl) without knowing the container's absolute path.
            let boardURL = path.hasPrefix("/")
                ? URL(fileURLWithPath: path)
                : (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())).appendingPathComponent(path)
            Task { @MainActor in
                await importBoard(from: boardURL, showBanner: false)
            }
        }
        if args.contains("-OpenHistory") { showingHistory = true }
        if args.contains("-OpenProfiles") { showingProfiles = true }
        if args.contains("-AddProfile") { _ = profiles.addProfile() }
        if let idx = args.firstIndex(of: "-DuplicateProfile"), args.indices.contains(idx + 1),
           let source = profiles.resolve(args[idx + 1]) {
            _ = profiles.duplicate(source, cache: store.cache, grid: grid)
        }
        if args.contains("-SeedHistory") {
            Task { @MainActor in
                for _ in 0..<80 {
                    if !store.cards.isEmpty { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                store.seedMessageHistoryForTests()
            }
        }
        if args.contains("-ClearHistory") { store.clearMessageHistory() }
        if args.contains("-WordFormPreview") { store.setPreviewWordForms(true) }
        if let idx = args.firstIndex(of: "-ButtonContent"),
           args.indices.contains(idx + 1),
           let mode = ButtonContentMode(rawValue: args[idx + 1]) {
            store.setButtonContent(mode)
        }
        if let idx = args.firstIndex(of: "-ButtonTextSize"),
           args.indices.contains(idx + 1),
           let size = ButtonTextSize(rawValue: args[idx + 1]) {
            store.setButtonTextSize(size)
        }
        if args.contains("-ButtonWordAbove") { store.setButtonWordAbove(true) }
        if let idx = args.firstIndex(of: "-ImportBoard"), args.indices.contains(idx + 1) {
            let path = args[idx + 1]
            // A relative path is inside the app's Documents folder, so a device run can push a
            // board there (devicectl) without knowing the container's absolute path.
            let boardURL = path.hasPrefix("/")
                ? URL(fileURLWithPath: path)
                : (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())).appendingPathComponent(path)
            Task { @MainActor in
                await importBoard(from: boardURL, showBanner: false)
                // Let folder-name onChange reset the page before we apply launch hooks.
                try? await Task.sleep(for: .milliseconds(400))
                if let folderIdx = args.firstIndex(of: "-OpenFolder"), args.indices.contains(folderIdx + 1) {
                    await runFolderLaunchHooks(folderId: args[folderIdx + 1])
                    try? await Task.sleep(for: .milliseconds(300))
                }
                if let pageIdx = args.firstIndex(of: "-BoardPage"), args.indices.contains(pageIdx + 1),
                   let page = Int(args[pageIdx + 1]) {
                    await applyBoardPageLaunchHook(page)
                }
                if args.contains("-OpenShareFolder") {
                    showingFolderShareReview = true
                }
            }
        } else if let idx = args.firstIndex(of: "-OpenFolder"), args.indices.contains(idx + 1) {
            Task { @MainActor in
                await runFolderLaunchHooks(folderId: args[idx + 1])
                try? await Task.sleep(for: .milliseconds(300))
                if let pageIdx = args.firstIndex(of: "-BoardPage"), args.indices.contains(pageIdx + 1),
                   let page = Int(args[pageIdx + 1]) {
                    await applyBoardPageLaunchHook(page)
                }
                if args.contains("-OpenShareFolder") {
                    showingFolderShareReview = true
                }
            }
        } else if let pageIdx = args.firstIndex(of: "-BoardPage"), args.indices.contains(pageIdx + 1),
                  let page = Int(args[pageIdx + 1]) {
            Task { @MainActor in
                await applyBoardPageLaunchHook(page)
            }
        }
        if let idx = args.firstIndex(of: "-AddWord"), args.indices.contains(idx + 1) {
            let word = args[idx + 1]
            Task { await store.addWord(word) }
        }
        if let idx = args.firstIndex(of: "-SpeakSlug"), args.indices.contains(idx + 1) {
            let slug = args[idx + 1]
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                if let card = store.cards.first(where: { $0.slug == slug }) {
                    store.tap(card)
                }
            }
        }
        if let idx = args.firstIndex(of: "-StripAppend"), args.indices.contains(idx + 1) {
            let slugs = args[idx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            Task { await runStripLaunchHooks(slugs: slugs) }
        }
        if args.contains("-ShowHidden") {
            showingHidden = true
        }
        if let idx = args.firstIndex(of: "-HomeLayout"), args.indices.contains(idx + 1),
           let layout = HomeLayout(rawValue: args[idx + 1]) {
            store.setHomeLayout(layout)
        }
        if let idx = args.firstIndex(of: "-HideSlug"), args.indices.contains(idx + 1) {
            let slug = args[idx + 1]
            Task { await runHideLaunchHooks(slug: slug) }
        }
        if let idx = args.firstIndex(of: "-UnhideSlug"), args.indices.contains(idx + 1) {
            let slug = args[idx + 1]
            Task { await runUnhideLaunchHooks(slug: slug) }
        }
        if let idx = args.firstIndex(of: "-SetRecordedVoice"), args.indices.contains(idx + 1) {
            store.setRecordedVoice(RecordedVoice.silentWav(), for: args[idx + 1])
        }
        if let idx = args.firstIndex(of: "-AddFolder"), args.indices.contains(idx + 1) {
            let name = args[idx + 1]
            Task { await runAddFolderLaunchHooks(name: name) }
        }
        if let idx = args.firstIndex(of: "-ReorderIds"), args.indices.contains(idx + 1) {
            let ids = args[idx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            Task { await runReorderLaunchHooks(ids: ids) }
        }
        if let idx = args.firstIndex(of: "-RenameSlug"), args.indices.contains(idx + 1) {
            let slug = args[idx + 1]
            var label = ""
            if let labelIdx = args.firstIndex(of: "-RenameLabel"), args.indices.contains(labelIdx + 1) {
                label = args[labelIdx + 1]
            }
            Task { await runRenameLaunchHooks(slug: slug, label: label) }
        }
        if args.contains("-TapSlugs") || args.contains("-TapRecent") {
            Task { await runRecentsLaunchHooks() }
        }
        if args.contains("-SeedSearchTree") { store.seedSearchTreeForTests() }
        if args.contains("-ChildSearch") { store.setChildCanSearch(true) }
        if let idx = args.firstIndex(of: "-SearchQuery"), args.indices.contains(idx + 1) {
            let query = args[idx + 1]
            Task { await runSearchLaunchHooks(query: query) }
        }
        if let idx = args.firstIndex(of: "-VoiceTranscript"), args.indices.contains(idx + 1) {
            let transcript = args[idx + 1]
            Task { await runVoiceTranscriptLaunchHooks(transcript: transcript) }
        }
        if let idx = args.firstIndex(of: "-VoiceConfirm"), args.indices.contains(idx + 1) {
            let word = args[idx + 1]
            Task { await runVoiceConfirmLaunchHooks(word: word) }
        }
        if args.contains("-VoiceListen") {
            Task { await runVoiceListenLaunchHooks() }
        }
        applySwitchScanLaunchHooks(args)
    }

    private func applySwitchScanLaunchHooks(_ args: [String]) {
        var scan = store.settings.switchScan ?? .default
        var changed = false
        if let idx = args.firstIndex(of: "-SwitchScan"), args.indices.contains(idx + 1) {
            switch args[idx + 1].lowercased() {
            case "auto": scan.mode = .auto; changed = true
            case "step": scan.mode = .step; changed = true
            case "off": scan.mode = .off; changed = true
            default: break
            }
        }
        if let idx = args.firstIndex(of: "-ScanSpeed"), args.indices.contains(idx + 1) {
            if let speed = SwitchScanSpeed(rawValue: args[idx + 1].lowercased()) {
                scan.speed = speed
                changed = true
            }
        }
        if changed {
            store.settings.switchScan = scan
            scanner.apply(scan)
        }
        if args.contains("-OpenScanSetup") {
            scanner.showingSetup = true
        }
        let actions: [String]
        if let idx = args.firstIndex(of: "-ScanActions"), args.indices.contains(idx + 1) {
            actions = args[idx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        } else {
            var list: [String] = []
            if args.contains("-ScanNext") { list.append("next") }
            if args.contains("-ScanSelect") { list.append("select") }
            actions = list
        }
        if !actions.isEmpty || changed {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                refreshScanTargets(force: true)
                if scanner.isOn, scanner.currentID == nil {
                    scanner.moveToStart()
                }
                for action in actions {
                    try? await Task.sleep(for: .milliseconds(350))
                    switch action {
                    case "next": scanner.moveNext()
                    case "select": scanner.select()
                    default: break
                    }
                }
            }
        }
    }

    /// Rebuilds the list the scanner steps through. With scanning off nothing reads it, so the work (a label lookup for
    /// every button on the board) is skipped; turning scanning on applies the settings first and then calls this.
    private func refreshScanTargets(force: Bool = false) {
        guard force || scanner.isOn else { return }
        var list: [SwitchScanTarget] = []
        if !store.strip.isEmpty {
            list.append(SwitchScanTarget(id: "speakSentence", name: "Speak", group: .bar))
            list.append(SwitchScanTarget(id: "backspaceSentence", name: "Back", group: .bar))
            list.append(SwitchScanTarget(id: "clearSentence", name: "Clear", group: .bar))
        }
        if !store.isAtRoot {
            if mode.showsHomeButton {
                list.append(SwitchScanTarget(id: "folderHome", name: "Home", group: .folders))
            }
            list.append(SwitchScanTarget(id: "folderBack", name: "Back", group: .folders))
        }
        if !store.coreCards.isEmpty, !isShowingSearchResults, !store.isGuidingSearch {
            for card in store.coreCards {
                list.append(SwitchScanTarget(id: "coreWord-\(card.slug)", name: store.displayLabel(for: card), group: .core))
            }
        }
        if !store.recentCards.isEmpty, !isShowingSearchResults, !store.isGuidingSearch {
            for card in store.recentCards {
                list.append(SwitchScanTarget(id: "recentWord-\(card.slug)", name: store.displayLabel(for: card), group: .recents))
            }
        }
        for item in visibleBoardItems {
            if store.isComingSoon(item.id) { continue }
            switch item {
            case .word(let card):
                list.append(SwitchScanTarget(id: "card-\(card.slug)", name: store.displayLabel(for: card), group: .board))
            case .folder(let folder):
                list.append(SwitchScanTarget(id: "folder-\(folder.id)", name: store.displayLabel(for: folder), group: .board))
            }
        }
        scanner.setTargets(list)
    }

    private func activateScanTarget(_ target: SwitchScanTarget) {
        mode.noteInteraction()
        switch target.id {
        case "speakSentence":
            store.speakStrip()
        case "backspaceSentence":
            store.backspaceStrip()
        case "clearSentence":
            store.clearStrip()
        case "folderHome":
            store.goHome()
            Task { await store.refresh() }
        case "folderBack":
            store.goBack()
            Task { await store.refresh() }
        default:
            if target.id.hasPrefix("coreWord-") {
                let slug = String(target.id.dropFirst("coreWord-".count))
                if let card = store.coreCards.first(where: { $0.slug == slug }) {
                    store.tapCore(card)
                }
            } else if target.id.hasPrefix("recentWord-") {
                let slug = String(target.id.dropFirst("recentWord-".count))
                if let card = store.recentCards.first(where: { $0.slug == slug }) {
                    store.tapRecent(card)
                }
            } else if target.id.hasPrefix("card-") {
                let slug = String(target.id.dropFirst("card-".count))
                if let item = visibleBoardItems.first(where: { $0.id == slug }) {
                    handleBoardTap(item, at: nil)
                }
            } else if target.id.hasPrefix("folder-") {
                let id = String(target.id.dropFirst("folder-".count))
                if let item = visibleBoardItems.first(where: {
                    if case .folder(let folder) = $0 { return folder.id == id }
                    return false
                }) {
                    handleBoardTap(item, at: nil)
                }
            }
        }
        refreshScanTargets()
        scanner.moveToStart()
    }

    private func consumeVoiceTranscript(_ transcript: String?) {
        guard mode.showsVoiceChrome else {
            voice.clearFinishedTranscript()
            return
        }
        guard let transcript, !transcript.isEmpty else { return }
        voice.clearFinishedTranscript()
        if let word = VoiceAdd.word(from: transcript) {
            pendingVoiceWord = word
        } else {
            store.errorMessage = "Didn't catch a word. Try “add juice”."
        }
    }

    /// Screenshot path: parse the same way a finished dictation does, then show confirm.
    private func runVoiceTranscriptLaunchHooks(transcript: String) async {
        for _ in 0..<40 {
            let ready = !store.isLoading && (!store.cards.isEmpty || !store.grouping.folders.isEmpty)
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard mode.showsVoiceChrome else { return }
        if let word = VoiceAdd.word(from: transcript) {
            pendingVoiceWord = word
        }
    }

    /// Simulator probe: start the same on-device recognizer the Mic button uses.
    private func runVoiceListenLaunchHooks() async {
        for _ in 0..<40 {
            let ready = !store.isLoading && (!store.cards.isEmpty || !store.grouping.folders.isEmpty)
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard mode.showsVoiceChrome else { return }
        await voice.startListening()
    }

    /// Screenshot path: present the shipped confirm sheet for an already-parsed word.
    private func runVoiceConfirmLaunchHooks(word: String) async {
        for _ in 0..<40 {
            let ready = !store.isLoading && (!store.cards.isEmpty || !store.grouping.folders.isEmpty)
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard mode.showsVoiceChrome else { return }
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingVoiceWord = trimmed
    }

    /// Screenshot path: write the same query the search field uses, without focusing it
    /// so the software keyboard does not cover the filtered grid.
    private func runSearchLaunchHooks(query: String) async {
        for _ in 0..<40 {
            let ready = !store.isLoading && (!store.cards.isEmpty || !store.grouping.folders.isEmpty)
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.setSearchQuery(query)
        searchFieldFocused = false
        fieldFocused = false
    }

    /// Screenshot / demo path: tap board cards (counts toward Recents), optional
    /// strip clear, then tap a Recents cell through `tapRecent`.
    private func runRecentsLaunchHooks() async {
        let args = ProcessInfo.processInfo.arguments
        var tapSlugs: [String] = []
        if let idx = args.firstIndex(of: "-TapSlugs"), args.indices.contains(idx + 1) {
            tapSlugs = args[idx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        var tapRecentSlug: String?
        if let idx = args.firstIndex(of: "-TapRecent"), args.indices.contains(idx + 1) {
            tapRecentSlug = args[idx + 1]
        }
        let needed = tapSlugs + (tapRecentSlug.map { [$0] } ?? [])
        for _ in 0..<40 {
            let ready = needed.allSatisfy { slug in store.cards.contains { $0.slug == slug } }
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        for slug in tapSlugs {
            if let card = store.cards.first(where: { $0.slug == slug }) {
                store.tap(card)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        if args.contains("-StripClear") {
            try? await Task.sleep(for: .milliseconds(400))
            store.clearStrip()
        }
        if let slug = tapRecentSlug {
            for _ in 0..<20 {
                if store.recentSlugs.contains(slug) { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if let card = store.recentCards.first(where: { $0.slug == slug }) {
                store.tapRecent(card)
            }
        }
    }

    private func runReorderLaunchHooks(ids: [String]) async {
        for _ in 0..<40 {
            if !store.currentItems.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.reorderCurrentItems(ids: ids)
    }

    private func runRenameLaunchHooks(slug: String, label: String) async {
        for _ in 0..<40 {
            let knownCard = store.cards.contains { $0.slug == slug }
            let knownFolder = store.grouping.folder(id: slug) != nil
            if knownCard || knownFolder { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.setDisplayLabel(label, for: slug)
    }

    private func runHideLaunchHooks(slug: String) async {
        let args = ProcessInfo.processInfo.arguments
        for _ in 0..<40 {
            if store.cards.contains(where: { $0.slug == slug }) { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.hideAfterConfirm(slug)
        if args.contains("-ShowHidden") {
            showingHidden = true
        }
    }

    private func runUnhideLaunchHooks(slug: String) async {
        for _ in 0..<40 {
            if store.hiddenSlugs.contains(slug) { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.unhide(slug)
    }

    private func runAddFolderLaunchHooks(name: String) async {
        for _ in 0..<40 {
            let ready = !store.isLoading && (!store.cards.isEmpty || !store.grouping.folders.isEmpty)
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        await store.addFolder(name)
    }

    private func runFolderLaunchHooks(folderId: String) async {
        let args = ProcessInfo.processInfo.arguments
        for _ in 0..<40 {
            if let folder = store.grouping.folder(id: folderId) {
                let membersReady = folder.memberSlugs.allSatisfy { slug in
                    store.cards.contains { $0.slug == slug }
                }
                if membersReady { break }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.openFolder(id: folderId)
        if args.contains("-GoBack") {
            try? await Task.sleep(for: .milliseconds(700))
            store.goBack()
        }
        if args.contains("-GoHome") {
            try? await Task.sleep(for: .milliseconds(700))
            store.goHome()
        }
    }

    private func runStripLaunchHooks(slugs: [String]) async {
        let args = ProcessInfo.processInfo.arguments
        for _ in 0..<40 {
            let ready = slugs.allSatisfy { slug in store.cards.contains { $0.slug == slug } }
            if ready { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        store.appendSlugsFromBoard(slugs)
        if args.contains("-StripSpeak") {
            try? await Task.sleep(for: .milliseconds(600))
            store.speakStrip()
        }
        if args.contains("-StripBackspace") {
            try? await Task.sleep(for: .milliseconds(900))
            store.backspaceStrip()
        }
        if args.contains("-StripClear") {
            try? await Task.sleep(for: .milliseconds(900))
            store.clearStrip()
        }
    }
}

/// Compact high-contrast core-strip cell. Uses the same server image cache as `CardCell`.
struct CoreWordCell: View {
    let card: Card
    var label: String? = nil
    let image: UIImage?
    var backgroundColor: Color? = nil
    var fillHex: String? = nil
    let remoteURL: URL?
    let revision: Int
    let highlighted: Bool
    var contentMode: ButtonContentMode? = nil
    @Environment(\.boardChrome) private var chrome
    @Environment(\.buttonDisplay) private var display

    private var shown: String { label ?? card.word }
    private var paper: Color { PecsCard.paper(backgroundColor, hex: fillHex) }
    private var rim: Color { PecsCard.rim(fill: backgroundColor, fillHex: fillHex, border: Theme.cardStroke, highlighted: highlighted) }
    private var showsPicture: Bool { display.showsPicture(contentMode) }
    private var showsWord: Bool { display.showsWord(contentMode) }

    var body: some View {
        VStack(spacing: 0) {
            if display.wordAbovePicture, showsWord { coreLabel }
            if showsPicture {
                PecsImageView(image: image, remoteURL: remoteURL, placeholderSize: 28)
                    .padding(3)
                    .frame(maxWidth: .infinity)
                    .frame(height: showsWord ? chrome.coreImageHeight : chrome.coreRowHeight)
            }
            if !display.wordAbovePicture, showsWord { coreLabel }
        }
        .frame(maxWidth: .infinity)
        .frame(height: chrome.coreRowHeight)
        .background(paper)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(rim, lineWidth: highlighted ? 4 : 3)
        )
        .shadow(color: .black.opacity(0.14), radius: highlighted ? 6 : 3, y: 2)
        .id("core-\(card.slug)-\(revision)")
    }

    private var coreLabel: some View {
        Text(shown)
            .font(display.labelFont(size: chrome.coreTitleSize))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: chrome.coreLabelHeight)
            .padding(.horizontal, 2)
    }
}

struct StripChipView: View {
    let card: Card
    var label: String? = nil
    let image: UIImage?
    var remoteURL: URL? = nil
    @Environment(\.boardChrome) private var chrome
    @Environment(\.buttonDisplay) private var display
    @Environment(\.pictureUnderLabel) private var pictureUnderLabel

    private var shown: String { label ?? card.word }

    var body: some View {
        VStack(spacing: 0) {
            if pictureUnderLabel { chipLabel }
            Group {
                if CardStore.isTextChip(card.slug), image == nil, remoteURL == nil {
                    // A typed word, or a phrase with no pictured word, has no button of its own.
                    Image(systemName: card.slug.hasPrefix(CardStore.phraseSlugPrefix) ? "text.bubble.fill" : "keyboard")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.cardFill)
                } else {
                    PecsImageView(image: image, remoteURL: remoteURL, placeholderSize: 22)
                }
            }
            .frame(width: chrome.chipWidth, height: chrome.chipImageHeight)
            if !pictureUnderLabel { chipLabel }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.cardStroke, lineWidth: 2)
        )
        .accessibilityLabel(shown)
    }

    private var chipLabel: some View {
        Text(shown)
            .font(display.labelFont(size: chrome.stripLabelSize))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(width: chrome.chipWidth, height: chrome.chipLabelHeight)
    }
}

private enum BoardCellExpandsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var boardCellExpands: Bool {
        get { self[BoardCellExpandsKey.self] }
        set { self[BoardCellExpandsKey.self] = newValue }
    }
}

/// Manila-folder silhouette so folder buttons are distinct from word cells.
struct FolderTabShape: Shape {
    /// Height of the protruding tab for a folder of `size`.
    static func tabHeight(in size: CGSize) -> CGFloat {
        max(10, min(size.height * 0.11, 20))
    }

    /// Top inset that keeps 1-line and 2-line titles below the tab notch and stroke.
    /// Uses the tallest tab (20pt) so a compact iPhone cell is never short-changed.
    static func contentTopInset(lineWidth: CGFloat) -> CGFloat {
        20 + max(4, (lineWidth / 2).rounded(.up))
    }

    /// Top inset for a folder cell of `size`: the real tab for that size plus the stroke,
    /// so a short phone cell does not reserve the tallest tab it will never draw.
    static func contentTopInset(lineWidth: CGFloat, in size: CGSize) -> CGFloat {
        tabHeight(in: size) + max(4, (lineWidth / 2).rounded(.up))
    }

    func path(in rect: CGRect) -> Path {
        let tabHeight = Self.tabHeight(in: rect.size)
        let tabWidth = min(rect.width * 0.42, 96)
        let corner = min(14, rect.width * 0.08, rect.height * 0.08)
        var path = Path()
        path.move(to: CGPoint(x: corner, y: tabHeight))
        path.addLine(to: CGPoint(x: tabWidth * 0.12, y: tabHeight))
        path.addQuadCurve(
            to: CGPoint(x: tabWidth * 0.20, y: tabHeight * 0.25),
            control: CGPoint(x: tabWidth * 0.12, y: tabHeight * 0.15)
        )
        path.addLine(to: CGPoint(x: tabWidth * 0.78, y: tabHeight * 0.25))
        path.addQuadCurve(
            to: CGPoint(x: tabWidth, y: tabHeight),
            control: CGPoint(x: tabWidth * 0.92, y: tabHeight * 0.15)
        )
        path.addLine(to: CGPoint(x: rect.maxX - corner, y: tabHeight))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: tabHeight + corner),
            control: CGPoint(x: rect.maxX, y: tabHeight)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - corner))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - corner, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: corner, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: 0, y: rect.maxY - corner),
            control: CGPoint(x: 0, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: 0, y: tabHeight + corner))
        path.addQuadCurve(
            to: CGPoint(x: corner, y: tabHeight),
            control: CGPoint(x: 0, y: tabHeight)
        )
        path.closeSubpath()
        return path
    }
}

/// Where a folder cell puts its tab inset, title band, and picture well. The title band
/// and the picture well never overlap, whichever side of the picture the word is on.
struct FolderCellLayout: Equatable {
    /// Distance from the top of the cell to the folder body's top edge, stroke included.
    let topInset: CGFloat
    let labelFrame: CGRect
    let pictureFrame: CGRect

    /// Height a two-line title needs at `titleSize`, including the label's own padding.
    static func twoLineLabelHeight(titleSize: CGFloat, compact: Bool) -> CGFloat {
        let font = UIFont.systemFont(ofSize: titleSize, weight: .heavy)
        return (font.lineHeight * CGFloat(PecsCardLabelLayout.lineLimit)).rounded(.up)
            + (compact ? 6 : 10)
    }

    static func make(
        size: CGSize,
        titleSize: CGFloat,
        compact: Bool,
        lineWidth: CGFloat,
        showsPicture: Bool,
        showsWord: Bool,
        wordAbovePicture: Bool
    ) -> FolderCellLayout {
        let inset = FolderTabShape.contentTopInset(lineWidth: lineWidth, in: size)
        // The title band always holds two lines, so one-line and two-line folders in a row
        // share one picture size. Cap it so a tiny cell keeps most of its picture.
        let band = showsWord
            ? min(twoLineLabelHeight(titleSize: titleSize, compact: compact), size.height * 0.36)
            : 0
        let bodyHeight = max(size.height - inset, 0)
        let labelY = wordAbovePicture ? inset : max(size.height - band, inset)
        let label = showsWord
            ? CGRect(x: 0, y: labelY, width: size.width, height: min(band, bodyHeight))
            : .zero
        let pictureHeight = showsPicture ? max(bodyHeight - band, 0) : 0
        let pictureY = wordAbovePicture ? inset + band : inset
        let picture = showsPicture
            ? CGRect(x: 0, y: pictureY, width: size.width, height: pictureHeight)
            : .zero
        return FolderCellLayout(topInset: inset, labelFrame: label, pictureFrame: picture)
    }
}

struct FolderCell: View {
    let folder: BoardFolder
    var label: String? = nil
    var image: UIImage? = nil
    var remoteURL: URL? = nil
    var revision: Int = 0
    var backgroundColor: Color? = nil
    var borderColor: Color? = nil
    var fillHex: String? = nil
    var contentMode: ButtonContentMode? = nil
    @Environment(\.boardChrome) private var chrome
    @Environment(\.boardCellExpands) private var expands
    @Environment(\.buttonDisplay) private var display

    private var shown: String { label ?? folder.name }
    private var showsPicture: Bool { display.showsPicture(contentMode) }
    private var showsWord: Bool { display.showsWord(contentMode) }
    private var lineWidth: CGFloat { chrome.isCompact ? 3 : 5 }
    private var paper: Color { PecsCard.paper(backgroundColor, hex: fillHex) }
    private var rim: Color { PecsCard.rim(fill: backgroundColor, fillHex: fillHex, border: borderColor, highlighted: false) }

    var body: some View {
        // Lay the tab inset, picture well, and label out in the cell's real size so
        // the picture cannot shrink to a ~20 pt tile when the title wraps (issue #133),
        // and so the title never draws over the picture (issue #135).
        GeometryReader { geo in
            let layout = FolderCellLayout.make(
                size: geo.size,
                titleSize: chrome.cellTitleSize * display.textSize.scale,
                compact: chrome.isCompact,
                lineWidth: lineWidth,
                showsPicture: showsPicture,
                showsWord: showsWord,
                wordAbovePicture: display.wordAbovePicture
            )
            // Picture and label are positioned independently from the same layout:
            // a two-line title must neither compress the well nor sit on top of it.
            ZStack(alignment: .topLeading) {
                if showsPicture {
                    folderPicture
                        .frame(width: layout.pictureFrame.width, height: layout.pictureFrame.height)
                        .offset(x: layout.pictureFrame.minX, y: layout.pictureFrame.minY)
                }
                if showsWord {
                    folderLabel
                        .frame(width: layout.labelFrame.width, height: layout.labelFrame.height)
                        .offset(x: layout.labelFrame.minX, y: layout.labelFrame.minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .background(paper)
            .clipShape(FolderTabShape())
            .overlay(
                FolderTabShape()
                    .stroke(rim, lineWidth: lineWidth)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 5)
        .id("folder-\(folder.id)-\(revision)")
        .accessibilityLabel("\(shown) folder")
    }

    @ViewBuilder
    private var folderPicture: some View {
        if let image {
            FillingImage(image: image)
                .padding(6)
        } else if remoteURL != nil {
            PecsImageView(image: nil, remoteURL: remoteURL, placeholderSize: 44)
        } else {
            folderFallbackIcon
        }
    }

    private var folderLabel: some View {
        // `fitsFrame`: the label scales to the band it is given, so a two-line title is
        // never cropped (issue #135).
        PecsCardLabel(text: shown, size: chrome.cellTitleSize * display.textSize.scale, compact: chrome.isCompact, design: display.font.design, fitsFrame: true)
    }

    private var folderFallbackIcon: some View {
        Image(systemName: "folder.fill")
            .font(.system(size: chrome.isCompact ? 44 : 76, weight: .bold))
            .foregroundStyle(Theme.slate.opacity(0.82))
            .accessibilityHidden(true)
    }
}

struct CardCell: View {
    let card: Card
    var label: String? = nil
    let image: UIImage?
    let remoteURL: URL?
    let revision: Int
    let highlighted: Bool
    var backgroundColor: Color? = nil
    var borderColor: Color? = nil
    var fillHex: String? = nil
    var hasRecordedVoice: Bool = false
    var contentMode: ButtonContentMode? = nil
    @Environment(\.boardChrome) private var chrome
    @Environment(\.boardCellExpands) private var expands
    @Environment(\.buttonDisplay) private var display

    private var shown: String { label ?? card.word }
    private var showsPicture: Bool { display.showsPicture(contentMode) }
    private var showsWord: Bool { display.showsWord(contentMode) }
    private var corner: CGFloat { chrome.isCompact ? 16 : 22 }
    private var lineWidth: CGFloat {
        highlighted ? chrome.highlightStroke : (chrome.isCompact ? 3 : 5)
    }
    private var paper: Color { PecsCard.paper(backgroundColor, hex: fillHex) }
    private var rim: Color { PecsCard.rim(fill: backgroundColor, fillHex: fillHex, border: borderColor, highlighted: highlighted) }

    /// A text-only numeral or letter fills the panel; ordinary word tiles are unchanged.
    private var isGlyphTile: Bool {
        showsWord && !showsPicture && (NumberButtons.isNumeral(shown) || GlyphTile.isSingleLetter(shown))
    }

    var body: some View {
        Group {
            if isGlyphTile {
                glyphLabel
            } else {
                VStack(spacing: 0) {
                    if display.wordAbovePicture, showsWord { cardLabel }
                    if showsPicture {
                        PecsImageView(image: image, remoteURL: remoteURL, placeholderSize: 36)
                            .padding(5)
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: expands ? .infinity : nil)
                            .aspectRatio(expands ? nil as CGFloat? : 1, contentMode: .fit)
                    }
                    if !display.wordAbovePicture, showsWord { cardLabel }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: expands ? .infinity : nil)
        .background(paper)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(rim, lineWidth: lineWidth)
        )
        .shadow(color: .black.opacity(0.18), radius: highlighted ? 8 : 5, y: 4)
        .overlay(alignment: .bottomTrailing) {
            if hasRecordedVoice {
                Image(systemName: "mic.fill")
                    .font(.system(size: chrome.isCompact ? 11 : 13, weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .padding(5)
                    .background(Circle().fill(Theme.slate))
                    .padding(5)
                    .accessibilityIdentifier("recordedVoiceMark")
            }
        }
        .id("\(card.slug)-\(revision)")
    }

    private var glyphLabel: some View {
        GeometryReader { geo in
            let size = GlyphTile.fontSize(fitting: shown, in: geo.size)
            Text(shown)
                .font(.system(size: size, weight: .heavy, design: display.font.design))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private var cardLabel: some View {
        PecsCardLabel(text: shown, size: chrome.cellTitleSize * display.textSize.scale, compact: chrome.isCompact, design: display.font.design)
    }
}

/// Edit-only drag-and-drop onto grid cells. Kid mode never enables this.
private struct BoardReorderSupport: ViewModifier {
    let itemID: String
    let enabled: Bool
    @Binding var draggingItemID: String?
    let store: CardStore

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrag {
                    draggingItemID = itemID
                    return NSItemProvider(object: itemID as NSString)
                }
                .onDrop(
                    of: [UTType.plainText],
                    delegate: BoardReorderDropDelegate(
                        targetID: itemID,
                        store: store,
                        draggingItemID: $draggingItemID
                    )
                )
        } else {
            content
        }
    }
}

private struct BoardReorderDropDelegate: DropDelegate {
    let targetID: String
    let store: CardStore
    @Binding var draggingItemID: String?

    func performDrop(info: DropInfo) -> Bool {
        draggingItemID = nil
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let draggingItemID, draggingItemID != targetID else { return }
        store.moveCurrentItem(id: draggingItemID, before: targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

#Preview("Empty board") {
    ContentView(store: CardStore())
}

#Preview("iPad") {
    ContentView(store: CardStore())
}

/// Shown while an imported board's pictures are being copied onto the device.
struct ImportProgressBanner: View {
    let progress: BoardImportProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(progress.total > 0
                 ? "Adding pictures… \(progress.done) of \(progress.total)"
                 : "Reading board…")
                .font(.system(.headline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.cream)
            if progress.total > 0 {
                ProgressView(value: Double(progress.done), total: Double(progress.total))
                    .tint(Theme.cream)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .background(Theme.slate.opacity(0.92))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("importProgress")
    }
}

/// Runs `content` inside this view's own body, so every store property it reads is tracked here
/// and a change redraws only this part. Without it the read belongs to the enclosing body, and a
/// tap redraws the entire screen (issue #147).
struct Isolated<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}

/// Runs `onPress` the instant a finger lands, before it lifts (to get the voice ready, so the
/// lift only has to press play); holding still runs `onHold`, as the plain hold gesture did.
/// Draws nothing itself.
struct PressTracking<Content: View>: View {
    let enabled: Bool
    let onPress: () -> Void
    let onHold: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        if enabled {
            content()
                .onLongPressGesture(minimumDuration: 0.45, perform: onHold, onPressingChanged: { down in
                    if down { onPress() }
                })
        } else {
            content()
        }
    }
}
