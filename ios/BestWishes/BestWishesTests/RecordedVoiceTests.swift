import XCTest
@testable import BestWishes

@MainActor
final class RecordedVoiceTests: XCTestCase {
    private func card(_ word: String) -> Card {
        Card(word: word, slug: word.lowercased(), imageURL: "/v1/cards/\(word.lowercased())/image", audioURL: "/v1/cards/\(word.lowercased())/audio")
    }

    private func makeStore() throws -> (CardStore, SpeechPlayer, AssetCache) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-voice-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        let player = SpeechPlayer()
        return (CardStore(cache: cache, player: player), player, cache)
    }

    func testSilentWavIsAPlayableFile() throws {
        let data = RecordedVoice.silentWav()
        XCTAssertGreaterThan(data.count, 44)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
    }

    func testRecordingPlaysInsteadOfTheCachedVoiceAndCanBeRemoved() throws {
        let (store, player, cache) = try makeStore()
        store.seedLocalBoard(cards: [card("Mama")], folders: [])
        XCTAssertFalse(store.hasRecordedVoice("mama"))
        XCTAssertTrue(store.setRecordedVoice(RecordedVoice.silentWav(), for: "mama"))
        XCTAssertTrue(store.hasRecordedVoice("mama"))
        player.speak(card: card("Mama"), cache: cache, api: store.api)
        XCTAssertEqual(player.lastSpeakAudioURLs.first?.lastPathComponent, "voice.m4a")
        store.clearRecordedVoice(for: "mama")
        XCTAssertFalse(store.hasRecordedVoice("mama"))
        player.speak(card: card("Mama"), cache: cache, api: store.api)
        XCTAssertEqual(player.lastSpeakAudioURLs.first?.lastPathComponent, "audio.mp3")
    }

    func testEditorDraftSavesAndRemovesARecording() throws {
        let (store, _, _) = try makeStore()
        store.seedLocalBoard(cards: [card("Mama")], folders: [])
        var draft = store.draftForExisting(.word(card("Mama")), at: GridCoord(row: 0, col: 0))
        XCTAssertFalse(draft.hasRecordedVoice)
        draft.recordedVoiceData = RecordedVoice.silentWav()
        store.applyEditorMetadata(draft, itemID: "mama")
        XCTAssertTrue(store.hasRecordedVoice("mama"))
        draft = store.draftForExisting(.word(card("Mama")), at: GridCoord(row: 0, col: 0))
        XCTAssertTrue(draft.hasRecordedVoice)
        XCTAssertEqual(draft.recordedVoiceData, RecordedVoice.silentWav())
        draft.removeRecordedVoice = true
        draft.recordedVoiceData = nil
        store.applyEditorMetadata(draft, itemID: "mama")
        XCTAssertFalse(store.hasRecordedVoice("mama"))
    }

    func testRecordingSurvivesAReloadFromTheCache() throws {
        let (store, _, _) = try makeStore()
        store.seedLocalBoard(cards: [card("Mama")], folders: [])
        XCTAssertTrue(store.setRecordedVoice(RecordedVoice.silentWav(), for: "mama"))
        XCTAssertTrue(store.cache.hasRecordedVoice("mama"))
        XCTAssertEqual(store.cache.recordedVoiceSlugs(), ["mama"])
    }

    func testSnapshotAndBackupCarryARecordingToAFreshCache() throws {
        let (store, _, cache) = try makeStore()
        store.seedLocalBoard(cards: [card("Mama")], folders: [])
        let voice = RecordedVoice.silentWav()
        XCTAssertTrue(store.setRecordedVoice(voice, for: "mama"))
        var state = SyncState()
        let doc = SyncPlanner.snapshot(cache, .child1, state: &state)
        XCTAssertEqual(doc.overlays.recordings["mama"], SyncPlanner.hash(voice))

        let defaults = UserDefaults(suiteName: "bw-voice-\(UUID().uuidString)")!
        let backup = VocabularyBackupIO.make(cache: cache, defaults: defaults)
        XCTAssertEqual(backup.recordings[SyncPlanner.hash(voice)], voice)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-voice-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fresh = AssetCache(root: root)
        VocabularyBackupIO.writeFiles(backup, cache: fresh, defaults: defaults)
        XCTAssertTrue(fresh.hasRecordedVoice("mama"))
        XCTAssertEqual(fresh.loadRecordedVoice("mama"), voice)
    }

    func testSyncApplyWritesAndRemovesARecording() throws {
        let voice = RecordedVoice.silentWav()
        let sha = SyncPlanner.hash(voice)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-voice-apply-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        try voice.write(to: SyncPlanner.blobURL(cache, sha), options: .atomic)
        var incoming = SyncDoc()
        incoming.overlays.recordings = ["mama": sha]
        var state = SyncState()
        state.pending = incoming
        state.pendingLocalBase = SyncDoc.empty
        SyncPlanner.saveState(state, cache, .child1)
        let plan = try XCTUnwrap(SyncPlanner.makeApplyPlan(cache, .child1))
        XCTAssertTrue(cache.hasRecordedVoice("mama"))
        XCTAssertEqual(cache.loadRecordedVoice("mama"), voice)
        XCTAssertTrue(plan.changedImageSlugs.contains("mama"))

        var empty = SyncDoc()
        state = SyncPlanner.loadState(cache, .child1)
        state.pending = empty
        state.pendingLocalBase = incoming
        SyncPlanner.saveState(state, cache, .child1)
        let removed = try XCTUnwrap(SyncPlanner.makeApplyPlan(cache, .child1))
        XCTAssertFalse(cache.hasRecordedVoice("mama"))
        XCTAssertTrue(removed.changedImageSlugs.contains("mama"))
    }
}
