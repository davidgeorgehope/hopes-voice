import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import os

/// Disk cache for PECS images, MP3s, and the last successful board snapshot.
final class AssetCache: Sendable {
    static let shared = AssetCache()

    private let root: URL
    private let cardsIndexURL: URL
    private let groupingURL: URL
    private let addedFolderShareURL: URL
    private let hiddenURL: URL
    private let boardsURL: URL
    private let fileManager = FileManager.default
    private let changeState = OSAllocatedUnfairLock(initialState: ChangeState())

    private struct ChangeState {
        var observer: (@Sendable (KidProfile?) -> Void)?
        var mutedDepth = 0
    }

    var rootURL: URL { root }

    /// Called after a local edit is written (`nil` profile = a picture, shared by every profile).
    /// Sync uses this to know when to push. Writes made by sync itself are muted.
    func setChangeObserver(_ observer: (@Sendable (KidProfile?) -> Void)?) {
        changeState.withLock { $0.observer = observer }
    }

    func withoutChangeNotifications<T>(_ body: () throws -> T) rethrows -> T {
        changeState.withLock { $0.mutedDepth += 1 }
        defer { changeState.withLock { $0.mutedDepth -= 1 } }
        return try body()
    }

    private func noteChange(_ profile: KidProfile?) {
        FileFacts.shared.invalidate()
        let observer = changeState.withLock { $0.mutedDepth == 0 ? $0.observer : nil }
        observer?(profile)
    }

    /// Application Support/BestWishes: where the shared cache keeps boards, pictures, and voices.
    static var defaultRootURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        return base.appendingPathComponent("BestWishes", isDirectory: true)
    }

    init(root: URL? = nil) {
        let resolved = root ?? Self.defaultRootURL
        self.root = resolved
        cardsIndexURL = resolved.appendingPathComponent("cards.json", isDirectory: false)
        groupingURL = resolved.appendingPathComponent("grouping.json", isDirectory: false)
        addedFolderShareURL = resolved.appendingPathComponent("added-folder-shares.json", isDirectory: false)
        hiddenURL = resolved.appendingPathComponent("hidden.json", isDirectory: false)
        boardsURL = resolved.appendingPathComponent("boards.json", isDirectory: false)
        try? fileManager.createDirectory(at: resolved, withIntermediateDirectories: true)
    }

    /// Decodes a saved JSON file. A file that exists but no longer decodes (cut short, or written
    /// by an older or newer app) is copied to `<name>.unreadable` before the caller falls back to
    /// a default. Otherwise the next save would silently replace the only copy of a family's
    /// changes. The first unreadable copy is kept; later ones don't overwrite it.
    nonisolated func decodeOrSetAside<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        DeferredWrites.flush() // a read sees every save made before it
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let aside = url.appendingPathExtension("unreadable")
            if !FileManager.default.fileExists(atPath: aside.path) {
                try? data.write(to: aside, options: .atomic)
            }
            print("BestWishes: \(url.lastPathComponent) did not decode, kept a copy: \(error)")
            return nil
        }
    }

    nonisolated func directory(for slug: String) -> URL {
        root.appendingPathComponent("assets", isDirectory: true)
            .appendingPathComponent(slug, isDirectory: true)
    }

    nonisolated func imageURL(for slug: String) -> URL {
        directory(for: slug).appendingPathComponent("image.png", isDirectory: false)
    }

    nonisolated func audioURL(for slug: String) -> URL {
        directory(for: slug).appendingPathComponent("audio.mp3", isDirectory: false)
    }

    func hasImage(_ slug: String) -> Bool {
        FileFacts.shared.fileExists(atPath: imageURL(for: slug).path, using: fileManager)
    }

    nonisolated func hasAudio(_ slug: String) -> Bool {
        FileFacts.shared.fileExists(atPath: audioURL(for: slug).path, using: fileManager)
    }

    /// Drop a cached server or starter MP3. Recorded caregiver voices are a different file.
    nonisolated func removeAudio(_ slug: String) {
        defer { FileFacts.shared.invalidate() }
        try? fileManager.removeItem(at: audioURL(for: slug))
    }

    func loadImage(_ slug: String) -> UIImage? {
        UIImage(contentsOfFile: imageURL(for: slug).path)
    }

    nonisolated func localImageMarkerURL(for slug: String) -> URL {
        directory(for: slug).appendingPathComponent("image.local", isDirectory: false)
    }

    /// True when the caregiver chose an on-device photo. Remote fetches must not overwrite it.
    func isLocalImage(_ slug: String) -> Bool {
        FileFacts.shared.fileExists(atPath: localImageMarkerURL(for: slug).path, using: fileManager)
    }

    /// Write a caregiver photo (or a trimmed generated replacement) and mark it on-device only.
    @discardableResult
    func saveLocalImage(_ image: UIImage, for slug: String) -> Bool {
        defer { noteChange(nil) }
        guard let data = image.pngData() else { return false }
        let dir = directory(for: slug)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: imageURL(for: slug), options: .atomic)
            try Data("local".utf8).write(to: localImageMarkerURL(for: slug), options: .atomic)
            return true
        } catch {
            print("BestWishes: failed to save local image for \(slug): \(error)")
            return false
        }
    }

    /// Forget this card's picture (and that it was an on-device photo) so the next fetch
    /// downloads the server's picture from scratch. Used after "New picture".
    func dropImageForRefetch(_ slug: String) {
        defer { noteChange(nil) }
        let image = imageURL(for: slug)
        try? fileManager.removeItem(at: localImageMarkerURL(for: slug))
        try? fileManager.removeItem(at: validatorURL(for: image))
        try? fileManager.removeItem(at: image)
    }

    nonisolated func recordedVoiceURL(for slug: String) -> URL {
        directory(for: slug).appendingPathComponent("voice.m4a", isDirectory: false)
    }

    nonisolated func recordedVoiceMarkerURL(for slug: String) -> URL {
        directory(for: slug).appendingPathComponent("voice.local", isDirectory: false)
    }

    nonisolated func hasRecordedVoice(_ slug: String) -> Bool {
        FileFacts.shared.fileExists(atPath: recordedVoiceURL(for: slug).path, using: fileManager)
            && FileFacts.shared.fileExists(atPath: recordedVoiceMarkerURL(for: slug).path, using: fileManager)
    }

    /// Caregiver recording, kept next to the button and never sent to the public repo.
    @discardableResult
    func writeRecordedVoice(_ data: Data, for slug: String) -> Bool {
        guard !data.isEmpty else { return false }
        defer { noteChange(nil) }
        let dir = directory(for: slug)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: recordedVoiceURL(for: slug), options: .atomic)
            try Data("local".utf8).write(to: recordedVoiceMarkerURL(for: slug), options: .atomic)
            return true
        } catch {
            print("BestWishes: failed to write recorded voice for \(slug): \(error)")
            return false
        }
    }

    func loadRecordedVoice(_ slug: String) -> Data? {
        guard hasRecordedVoice(slug) else { return nil }
        return try? Data(contentsOf: recordedVoiceURL(for: slug))
    }

    func removeRecordedVoice(for slug: String) {
        defer { noteChange(nil) }
        try? fileManager.removeItem(at: recordedVoiceURL(for: slug))
        try? fileManager.removeItem(at: recordedVoiceMarkerURL(for: slug))
    }

    /// Slugs that have a caregiver recording on this device (these are what sync shares).
    func recordedVoiceSlugs() -> [String] {
        let assets = root.appendingPathComponent("assets", isDirectory: true)
        let names = (try? fileManager.contentsOfDirectory(atPath: assets.path)) ?? []
        return names.filter { hasRecordedVoice($0) }.sorted()
    }

    /// Slugs that have a caregiver photo on this device (these are what sync shares).
    func localImageSlugs() -> [String] {
        let assets = root.appendingPathComponent("assets", isDirectory: true)
        let names = (try? fileManager.contentsOfDirectory(atPath: assets.path)) ?? []
        return names.filter { isLocalImage($0) && hasImage($0) }.sorted()
    }

    /// Write picture bytes that came from sync (already PNG) and mark them on-device.
    @discardableResult
    func writeLocalImageData(_ data: Data, for slug: String) -> Bool {
        defer { noteChange(nil) }
        let dir = directory(for: slug)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: imageURL(for: slug), options: .atomic)
            try Data("local".utf8).write(to: localImageMarkerURL(for: slug), options: .atomic)
            return true
        } catch {
            print("BestWishes: failed to write synced image for \(slug): \(error)")
            return false
        }
    }

    /// Write picture bytes. `familyPhoto` marks an on-device caregiver photo; app-made pictures stay unmarked.
    @discardableResult
    func writeImageData(_ data: Data, for slug: String, familyPhoto: Bool) -> Bool {
        defer { noteChange(nil) }
        let dir = directory(for: slug)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: imageURL(for: slug), options: .atomic)
            if familyPhoto {
                try Data("local".utf8).write(to: localImageMarkerURL(for: slug), options: .atomic)
            } else {
                try? fileManager.removeItem(at: localImageMarkerURL(for: slug))
            }
            return true
        } catch {
            print("BestWishes: failed to write image for \(slug): \(error)")
            return false
        }
    }

    /// Wipe one slug's on-device picture and MP3. Used after a server Delete, not Hide.
    func removeAssets(for slug: String) {
        defer { FileFacts.shared.invalidate() }
        let dir = directory(for: slug)
        guard fileManager.fileExists(atPath: dir.path) else { return }
        try? fileManager.removeItem(at: dir)
    }

    func saveCards(_ cards: [Card]) {
        do {
            let data = try JSONEncoder().encode(cards)
            try data.write(to: cardsIndexURL, options: .atomic)
        } catch {
            print("BestWishes: failed to persist card index: \(error)")
        }
    }

    func loadCachedCards() -> [Card] {
        return decodeOrSetAside([Card].self, at: cardsIndexURL) ?? []
    }

    func saveGrouping(_ grouping: BoardGrouping) {
        do {
            let data = try JSONEncoder().encode(grouping)
            try data.write(to: groupingURL, options: .atomic)
        } catch {
            print("BestWishes: failed to persist folder grouping: \(error)")
        }
    }

    func loadGrouping() -> BoardGrouping? {
        return decodeOrSetAside(BoardGrouping.self, at: groupingURL)
    }

    func loadAddedFolderShare() -> AddedFolderShareStore {
        guard let store = decodeOrSetAside(AddedFolderShareStore.self, at: addedFolderShareURL) else {
            return AddedFolderShareStore()
        }
        return store
    }

    func saveAddedFolderShare(_ store: AddedFolderShareStore) {
        do {
            let data = try JSONEncoder().encode(store)
            try data.write(to: addedFolderShareURL, options: .atomic)
        } catch {
            print("BestWishes: failed to persist added folders: \(error)")
        }
    }

    func appendAddedFolderShare(folders: [BoardFolder], cards: [Card], labels: [String: String]) {
        var store = loadAddedFolderShare()
        for folder in folders {
            store.folders.removeAll { $0.id == folder.id }
            store.folders.append(folder)
        }
        for card in cards {
            if !store.cards.contains(where: { $0.slug == card.slug }) {
                store.cards.append(card)
            }
        }
        for (slug, label) in labels where store.labels[slug] == nil {
            store.labels[slug] = label
        }
        saveAddedFolderShare(store)
    }

    func removeAddedFolderShare(id: String) {
        var store = loadAddedFolderShare()
        store.folders.removeAll { $0.id == id }
        saveAddedFolderShare(store)
    }

    func clearAddedFolderShare() {
        try? fileManager.removeItem(at: addedFolderShareURL)
    }

    /// Last successful GET /v1/board per folder (empty key is root). Offline fallback only.
    func saveBoard(_ board: BoardResponse) {
        var file = loadBoardFile()
        file[Self.boardKey(board.folderId)] = board
        do {
            let data = try JSONEncoder().encode(file)
            try data.write(to: boardsURL, options: .atomic)
        } catch {
            print("BestWishes: failed to persist board snapshot: \(error)")
        }
    }

    func loadBoard(folderId: String?) -> BoardResponse? {
        loadBoardFile()[Self.boardKey(folderId)]
    }

    /// Validator (`ETag`) of the board snapshot saved for this folder, if any.
    func boardETag(folderId: String?) -> String? {
        loadETagFile()[Self.boardKey(folderId)]
    }

    func saveBoardETag(_ etag: String?, folderId: String?) {
        var file = loadETagFile()
        if let etag, !etag.isEmpty {
            file[Self.boardKey(folderId)] = etag
        } else {
            file.removeValue(forKey: Self.boardKey(folderId))
        }
        do {
            try JSONEncoder().encode(file).write(to: boardETagsURL, options: .atomic)
        } catch {
            print("BestWishes: failed to persist board validators: \(error)")
        }
    }

    private var boardETagsURL: URL { root.appendingPathComponent("board-etags.json", isDirectory: false) }

    private func loadETagFile() -> [String: String] {
        return decodeOrSetAside([String: String].self, at: boardETagsURL) ?? [:]
    }

    /// Local hide overlay. Not a server DELETE — persists next to grouping.json.
    func saveHiddenSlugs(_ slugs: Set<String>, for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(slugs.sorted())
            try data.write(to: hiddenFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist hidden slugs: \(error)")
        }
    }

    func loadHiddenSlugs(for profile: KidProfile) -> Set<String> {
        if let slugs = decodeStringSet(at: hiddenFileURL(for: profile)) {
            return slugs
        }
        // Legacy un-namespaced hide file: Child 1 only.
        if profile == .child1, let slugs = decodeStringSet(at: hiddenURL) {
            return slugs
        }
        return []
    }

    /// Last open folder path for this profile. Empty is the root board.
    func saveFolderPath(_ path: [String], for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(path)
            DeferredWrites.write(data, to: folderPathFileURL(for: profile))
        } catch {
            print("BestWishes: failed to persist folder path: \(error)")
        }
    }

    func loadFolderPath(for profile: KidProfile) -> [String] {
        return decodeOrSetAside([String].self, at: folderPathFileURL(for: profile)) ?? []
    }

    
    func saveRecentSearches(_ queries: [String], for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(queries)
            try data.write(to: recentSearchesFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist recent searches: \(error)")
        }
    }

    func loadRecentSearches(for profile: KidProfile) -> [String] {
        return decodeOrSetAside([String].self, at: recentSearchesFileURL(for: profile)) ?? []
    }

    func recentSearchesFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("recent-searches-\(profile.fileKey).json", isDirectory: false)
    }

func hiddenFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("hidden-\(profile.fileKey).json", isDirectory: false)
    }

    func saveComingSoonSlugs(_ slugs: Set<String>, for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(slugs.sorted())
            try data.write(to: comingSoonFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist coming-soon slugs: \(error)")
        }
    }

    func loadComingSoonSlugs(for profile: KidProfile) -> Set<String> {
        decodeStringSet(at: comingSoonFileURL(for: profile)) ?? []
    }

    func comingSoonFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("coming-soon-\(profile.fileKey).json", isDirectory: false)
    }

    func folderPathFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("folder-path-\(profile.fileKey).json", isDirectory: false)
    }

    /// Local cell order overlay per folder (empty key is root). Not a server order API.
    func saveOrderOverlays(_ overlays: [String: [String]], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: orderFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist order overlay: \(error)")
        }
    }

    func loadOrderOverlays(for profile: KidProfile) -> [String: [String]] {
        return decodeOrSetAside([String: [String]].self, at: orderFileURL(for: profile)) ?? [:]
    }

    /// Local display-label overlay keyed by slug. Server `word` is unchanged.
    func saveLabelOverlays(_ overlays: [String: String], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: labelsFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist label overlay: \(error)")
        }
    }

    func loadLabelOverlays(for profile: KidProfile) -> [String: String] {
        return decodeOrSetAside([String: String].self, at: labelsFileURL(for: profile)) ?? [:]
    }

    func orderFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("order-\(profile.fileKey).json", isDirectory: false)
    }

    func labelsFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("labels-\(profile.fileKey).json", isDirectory: false)
    }

    func savePositionOverlays(_ overlays: [String: [String: GridCoord]], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: positionsFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist positions: \(error)")
        }
    }

    func loadPositionOverlays(for profile: KidProfile) -> [String: [String: GridCoord]] {
        return decodeOrSetAside([String: [String: GridCoord]].self, at: positionsFileURL(for: profile)) ?? [:]
    }

    func positionsFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("positions-\(profile.fileKey).json", isDirectory: false)
    }

    func saveSpeakOverlays(_ overlays: [String: String], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: speakFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist speak overlay: \(error)")
        }
    }

    func loadSpeakOverlays(for profile: KidProfile) -> [String: String] {
        return decodeOrSetAside([String: String].self, at: speakFileURL(for: profile)) ?? [:]
    }

    func speakFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("speak-\(profile.fileKey).json", isDirectory: false)
    }

    func saveStyleOverlays(_ overlays: [String: CellStyle], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: stylesFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist style overlay: \(error)")
        }
    }

    func loadStyleOverlays(for profile: KidProfile) -> [String: CellStyle] {
        return decodeOrSetAside([String: CellStyle].self, at: stylesFileURL(for: profile)) ?? [:]
    }

    func stylesFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("styles-\(profile.fileKey).json", isDirectory: false)
    }

    func saveFollowUps(_ overlays: [String: ButtonFollowUp], for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            let data = try JSONEncoder().encode(overlays)
            try data.write(to: followUpFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist follow-up overlay: \(error)")
        }
    }

    func loadFollowUps(for profile: KidProfile) -> [String: ButtonFollowUp] {
        return decodeOrSetAside([String: ButtonFollowUp].self, at: followUpFileURL(for: profile)) ?? [:]
    }

    func followUpFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("follow-up-\(profile.fileKey).json", isDirectory: false)
    }

    func saveMessageBarSettings(_ settings: MessageBarSettings, for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(settings)
            try data.write(to: messageBarFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist message bar settings: \(error)")
        }
    }

    func loadMessageBarSettings(for profile: KidProfile) -> MessageBarSettings {
        guard let settings = decodeOrSetAside(MessageBarSettings.self, at: messageBarFileURL(for: profile)) else {
            return .default
        }
        return settings
    }

    func messageBarFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("message-bar-\(profile.fileKey).json", isDirectory: false)
    }

    /// Last spoken slugs, most-recent-first, unique, no core words, capped at `CardStore.recentsLimit`. Per profile.
    func saveRecents(_ slugs: [String], for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(CardStore.sanitizedRecents(slugs))
            DeferredWrites.write(data, to: recentsFileURL(for: profile))
        } catch {
            print("BestWishes: failed to persist recents: \(error)")
        }
    }

    func loadRecents(for profile: KidProfile) -> [String] {
        return CardStore.sanitizedRecents(decodeOrSetAside([String].self, at: recentsFileURL(for: profile)) ?? [])
    }

    /// Words typed on the keyboard page, for prediction. Per profile, on this device only.
    func saveKeyboardHistory(_ history: KeyboardHistory, for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(history)
            try data.write(to: keyboardHistoryFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist keyboard history: \(error)")
        }
    }

    func loadKeyboardHistory(for profile: KidProfile) -> KeyboardHistory {
        return decodeOrSetAside(KeyboardHistory.self, at: keyboardHistoryFileURL(for: profile)) ?? KeyboardHistory()
    }

    func keyboardHistoryFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("keyboard-\(profile.fileKey).json", isDirectory: false)
    }

    func saveHomeLayout(_ layout: HomeLayout, for profile: KidProfile) {
        try? Data(layout.rawValue.utf8).write(to: homeLayoutFileURL(for: profile), options: .atomic)
    }

    func loadHomeLayout(for profile: KidProfile) -> HomeLayout {
        guard let data = try? Data(contentsOf: homeLayoutFileURL(for: profile)),
              let layout = HomeLayout(rawValue: String(decoding: data, as: UTF8.self)) else { return .myBoard }
        return layout
    }

    func homeLayoutFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("home-layout-\(profile.fileKey).txt", isDirectory: false)
    }

    func saveQuickPhrases(_ phrases: QuickPhrases, for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(phrases)
            try data.write(to: quickPhrasesFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist phrases: \(error)")
        }
    }

    /// Saved phrases, or the starters when this profile never saved any.
    func loadQuickPhrases(for profile: KidProfile) -> QuickPhrases {
        return decodeOrSetAside(QuickPhrases.self, at: quickPhrasesFileURL(for: profile)) ?? .starters
    }

    func quickPhrasesFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("phrases-\(profile.fileKey).json", isDirectory: false)
    }

    /// Words made while offline that still need their picture and voice from the server.
    /// The shared board is the same for every profile, so this list is too.
    func loadPendingPictures() -> [PendingPicture] {
        return decodeOrSetAside([PendingPicture].self, at: pendingPicturesFileURL) ?? []
    }

    func savePendingPictures(_ pending: [PendingPicture]) {
        if pending.isEmpty {
            try? FileManager.default.removeItem(at: pendingPicturesFileURL)
            return
        }
        try? JSONEncoder().encode(pending).write(to: pendingPicturesFileURL, options: .atomic)
    }

    var pendingPicturesFileURL: URL { root.appendingPathComponent("pending-pictures.json", isDirectory: false) }

    func recentsFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("recents-\(profile.fileKey).json", isDirectory: false)
    }

    func saveMessageHistory(_ items: [MessageHistoryItem], for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(MessageHistory.sanitized(items))
            DeferredWrites.write(data, to: messageHistoryFileURL(for: profile))
        } catch {
            print("BestWishes: failed to persist message history: \(error)")
        }
    }

    func loadMessageHistory(for profile: KidProfile) -> [MessageHistoryItem] {
        return MessageHistory.sanitized(decodeOrSetAside([MessageHistoryItem].self, at: messageHistoryFileURL(for: profile)) ?? [])
    }

    func messageHistoryFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("history-\(profile.fileKey).json", isDirectory: false)
    }

    private func decodeStringSet(at url: URL) -> Set<String>? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let list = (try? JSONDecoder().decode([String].self, from: data)) ?? []
        return Set(list)
    }

    /// Make sure the card's picture and voice are on disk. Missing files are downloaded. With
    /// `revalidate`, files already on disk are checked with a conditional GET (`If-None-Match`,
    /// or `If-Modified-Since` for files saved before validators were kept) and replaced only if
    /// the server has a newer one. Returns true if the picture file changed.
    @discardableResult
    func ensureAssets(for card: Card, api: APIClient, revalidate: Bool = false) async -> Bool {
        let imageChanged = await withTaskGroup(of: Bool.self) { group -> Bool in
            if !isLocalImage(card.slug), let remote = api.absoluteURL(for: card.imageURL) {
                group.addTask {
                    // A caregiver photo can arrive (from the editor or sync) while this download is
                    // in flight; it must win, or the server picture would replace it and sync it out.
                    await self.fetch(remote, to: self.imageURL(for: card.slug), api: api, revalidate: revalidate,
                                     label: "image \(card.slug)", stillWanted: { !self.isLocalImage(card.slug) })
                }
            }
            if !card.audioURL.isEmpty, let remote = api.absoluteURL(for: card.audioURL) {
                group.addTask {
                    _ = await self.fetch(remote, to: self.audioURL(for: card.slug), api: api, revalidate: revalidate, label: "audio \(card.slug)")
                    return false
                }
            }
            var changed = false
            for await result in group where result { changed = true }
            return changed
        }
        return imageChanged
    }

    @discardableResult
    func ensureAssets(for folder: BoardFolder, api: APIClient, revalidate: Bool = false) async -> Bool {
        guard let path = folder.imageURL, !path.isEmpty, let remote = api.absoluteURL(for: path) else { return false }
        return await fetch(remote, to: imageURL(for: folder.id), api: api, revalidate: revalidate, label: "folder image \(folder.id)")
    }

    private func validatorURL(for file: URL) -> URL {
        file.deletingPathExtension().appendingPathExtension("etag")
    }

    /// Download if missing; if present and `revalidate`, ask the server whether it changed.
    /// Returns true when the file was written.
    private func fetch(
        _ remote: URL,
        to local: URL,
        api: APIClient,
        revalidate: Bool,
        label: String,
        stillWanted: (() -> Bool)? = nil
    ) async -> Bool {
        let exists = fileManager.fileExists(atPath: local.path)
        if exists && !revalidate { return false }
        let validator = validatorURL(for: local)
        var etag: String?
        var modified: Date?
        if exists {
            etag = (try? String(contentsOf: validator, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
            if etag?.isEmpty ?? true {
                etag = nil
                modified = (try? fileManager.attributesOfItem(atPath: local.path))?[.modificationDate] as? Date
            }
        }
        // With a `stillWanted` check, download beside the file and only move it into place if
        // the file is still ours to replace when the download finishes.
        let target = stillWanted == nil ? local : local.appendingPathExtension("part")
        do {
            switch try await api.download(remote, to: target, ifNoneMatch: etag, ifModifiedSince: modified) {
            case .notModified:
                return false
            case .downloaded(let newTag):
                defer { FileFacts.shared.invalidate() }
                if let stillWanted {
                    guard stillWanted() else {
                        try? fileManager.removeItem(at: target)
                        return false
                    }
                    if fileManager.fileExists(atPath: local.path) {
                        _ = try fileManager.replaceItemAt(local, withItemAt: target)
                    } else {
                        try fileManager.moveItem(at: target, to: local)
                    }
                }
                if let newTag, !newTag.isEmpty {
                    try? Data(newTag.utf8).write(to: validator, options: .atomic)
                } else {
                    try? fileManager.removeItem(at: validator)
                }
                return true
            }
        } catch {
            print("BestWishes: cache failed for \(label): \(error)")
            return false
        }
    }

    private func loadBoardFile() -> [String: BoardResponse] {
        return decodeOrSetAside([String: BoardResponse].self, at: boardsURL) ?? [:]
    }

    private static func boardKey(_ folderId: String?) -> String {
        folderId ?? ""
    }

    func importedBoardFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("import-\(profile.fileKey).json", isDirectory: false)
    }

    func importedImagesDirectory(for profile: KidProfile) -> URL {
        let url = root.appendingPathComponent("import-images-\(profile.fileKey)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func saveImportedBoard(_ data: Data, for profile: KidProfile) {
        defer { noteChange(profile) }
        do {
            try data.write(to: importedBoardFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist imported board: \(error)")
        }
    }

    func loadImportedBoard(for profile: KidProfile) -> Data? {
        try? Data(contentsOf: importedBoardFileURL(for: profile))
    }

    func clearImportedBoard(for profile: KidProfile) {
        defer { FileFacts.shared.invalidate() }
        try? FileManager.default.removeItem(at: importedBoardFileURL(for: profile))
        try? FileManager.default.removeItem(at: importedImagesDirectory(for: profile))
    }

    func saveProfileSettings(_ settings: ProfileSettings, for profile: KidProfile) {
        do {
            let data = try JSONEncoder().encode(settings)
            try data.write(to: profileSettingsFileURL(for: profile), options: .atomic)
        } catch {
            print("BestWishes: failed to persist profile settings: \(error)")
        }
    }

    func loadProfileSettings(for profile: KidProfile) -> ProfileSettings {
        guard let settings = decodeOrSetAside(ProfileSettings.self, at: profileSettingsFileURL(for: profile)) else {
            return .default
        }
        // Leave an imported board's settings (and its grid) alone.
        if loadImportedBoard(for: profile) != nil {
            return settings
        }
        let migrated = settings.migratingUnifiedLayout()
        if migrated != settings {
            saveProfileSettings(migrated, for: profile)
            // The built-in board keeps the message bar in its own file. Adopt the
            // thin bar once, but keep any Speak-on-tap choices already saved there.
            // Only do this during the one-time settings migration so a caregiver
            // who later switches back to the cream bar is not overwritten.
            let bar = loadMessageBarSettings(for: profile)
            if bar.hasFactoryStandardLook {
                var next = MessageBarSettings.compactBlue
                next.speakOnTap = bar.speakOnTap
                next.speakOnBarTap = bar.speakOnBarTap
                next.showDeleteLast = bar.showDeleteLast
                if bar.clearAfterSpeak { next.clearAfterSpeak = true }
                if next != bar {
                    saveMessageBarSettings(next, for: profile)
                }
            }
        }
        return migrated
    }

    func profileSettingsFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("settings-\(profile.fileKey).json", isDirectory: false)
    }

    /// Every on-disk file and folder that belongs only to this profile.
    func profileOwnedURLs(for profile: KidProfile) -> [URL] {
        let needle = "-" + profile.fileKey
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else { return [] }
        return items.filter { url in
            let name = url.lastPathComponent
            return name.hasSuffix(needle + ".json")
                || name.hasSuffix(needle + ".txt")
                || name.hasSuffix(needle + ".jpg")
                || name == "import-images" + needle
                || name.hasSuffix(needle)
        }
    }

    func copyProfileFiles(from source: KidProfile, to dest: KidProfile) {
        let src = "-" + source.fileKey
        let dst = "-" + dest.fileKey
        for url in profileOwnedURLs(for: source) {
            let target = root.appendingPathComponent(url.lastPathComponent.replacingOccurrences(of: src, with: dst))
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.copyItem(at: url, to: target)
        }
    }

    func removeProfileFiles(for profile: KidProfile) {
        for url in profileOwnedURLs(for: profile) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func profilePhotoFileURL(for profile: KidProfile) -> URL {
        root.appendingPathComponent("photo-\(profile.fileKey).jpg", isDirectory: false)
    }

    func loadProfilePhoto(for profile: KidProfile) -> Data? {
        try? Data(contentsOf: profilePhotoFileURL(for: profile))
    }

    func saveProfilePhoto(_ data: Data, for profile: KidProfile) {
        try? data.write(to: profilePhotoFileURL(for: profile), options: .atomic)
        noteChange(profile)
    }

    func removeProfilePhoto(for profile: KidProfile) {
        try? FileManager.default.removeItem(at: profilePhotoFileURL(for: profile))
        noteChange(profile)
    }

    /// Copy a private import image into the on-device cache. The source path is never uploaded.
    @discardableResult
    /// Copy a picture from an import bundle into the cache and mark it on-device only.
    /// Safe off the main thread, and meant to run there (see `CardStore.importBoard`).
    /// A PNG is copied byte for byte; JPEG, HEIC, and WebP are decoded and stored as PNG.
    /// Does not notify sync; call `noteImportedImages()` once the batch is done.
    nonisolated func importLocalImageFile(from source: URL, for slug: String) -> Bool {
        defer { FileFacts.shared.invalidate() }
        guard let reader = CGImageSourceCreateWithURL(source as CFURL, nil),
              CGImageSourceGetCount(reader) > 0,
              CGImageSourceGetStatus(reader) == .statusComplete else { return false }
        let data: Data
        if (CGImageSourceGetType(reader) as String?) == UTType.png.identifier,
           let bytes = try? Data(contentsOf: source) {
            data = bytes
        } else if let image = UIImage(contentsOfFile: source.path), let png = image.pngData() {
            data = png
        } else {
            return false
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: directory(for: slug), withIntermediateDirectories: true)
        do {
            try data.write(to: imageURL(for: slug), options: .atomic)
            try Data("local".utf8).write(to: localImageMarkerURL(for: slug), options: .atomic)
            return true
        } catch {
            print("BestWishes: failed to import image for \(slug): \(error)")
            return false
        }
    }

    /// Tell sync that imported pictures were written (one push for the whole import).
    func noteImportedImages() {
        noteChange(nil)
    }
}

/// A word added while offline: made into a real button (picture + voice) when the server is back.
struct PendingPicture: Codable, Equatable, Sendable {
    let word: String
    let folderId: String?
}
