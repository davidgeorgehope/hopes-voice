import XCTest
@testable import BestWishes

@MainActor
final class SettingsPersistenceTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var cacheRoot: URL!
    private var cache: AssetCache!
    private var store: CardStore!
    private var grid: GridLayout!
    private var profiles: ProfileStore!

    override func setUp() {
        super.setUp()
        suiteName = "bw-settings-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        cacheRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-settings-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        cache = AssetCache(root: cacheRoot)
        profiles = ProfileStore(defaults: defaults)
        store = CardStore(cache: cache, player: SpeechPlayer(), profile: profiles.active)
        grid = GridLayout(defaults: defaults, profile: profiles.active)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        if let cacheRoot {
            try? FileManager.default.removeItem(at: cacheRoot)
        }
        cacheRoot = nil
        super.tearDown()
    }

    private func sampleURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sample.board.json")
    }

    private func relaunch(profile: KidProfile) -> (store: CardStore, grid: GridLayout, profiles: ProfileStore) {
        let profiles = ProfileStore(defaults: defaults)
        let grid = GridLayout(defaults: defaults, profile: profile)
        let store = CardStore(cache: cache, player: SpeechPlayer(), profile: profile)
        return (store, grid, profiles)
    }

    func testSaveHelperPersistsEverySettingAcrossRelaunch() {
        grid.setColumnCount(4)
        grid.setRowCount(6)
        var draft = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        draft.viewportRows = 5
        draft.viewportCols = 3
        draft.backgroundHex = "112233"
        draft.colorMode = "border"
        draft.showCoreRow = false
        draft.showRecents = false
        draft.returnHomeAfterSelection = true
        draft.addFolderWordToBar = true
        draft.messageBar.style = "compactBlue"
        draft.messageBar.speakOnTap = false
        draft.messageBar.speakOnBarTap = false
        draft.messageBar.clearAfterSpeak = true
        draft.messageBar.textAboveImage = true
        draft.messageBar.showDeleteLast = false
        draft.messageBar.backgroundHex = "0000CB"
        draft.voice.engine = "server"
        draft.voice.rate = 0.75
        draft.voice.pitch = 1.25
        draft.voice.voiceId = "com.apple.voice.enhanced.en-GB.Serena"
        draft.voice.buttonsUseDeviceVoice = true
        draft.buttonContent = .pictureOnly
        draft.buttonWordAbove = true
        draft.buttonTextSize = .large
        draft.buttonFont = .plain

        BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: profiles, displayName: "Star")

        let revived = relaunch(profile: .child1)
        XCTAssertEqual(revived.grid.rowCount, 5)
        XCTAssertEqual(revived.grid.columnCount, 3)
        XCTAssertEqual(revived.store.settings, draft)
        XCTAssertEqual(revived.store.settings.backgroundHex, "112233")
        XCTAssertEqual(revived.store.settings.colorMode, "border")
        XCTAssertFalse(revived.store.settings.showCoreRow)
        XCTAssertFalse(revived.store.settings.showRecents)
        XCTAssertTrue(revived.store.settings.returnHomeAfterSelection)
        XCTAssertEqual(revived.store.settings.messageBar.style, "compactBlue")
        XCTAssertFalse(revived.store.settings.messageBar.speakOnTap)
        XCTAssertFalse(revived.store.settings.messageBar.speakOnBarTap)
        XCTAssertTrue(revived.store.settings.messageBar.clearAfterSpeak)
        XCTAssertTrue(revived.store.settings.messageBar.textAboveImage)
        XCTAssertFalse(revived.store.settings.messageBar.showDeleteLast)
        XCTAssertEqual(revived.store.messageBar, draft.messageBar)
        XCTAssertEqual(revived.store.settings.voice.engine, "server")
        XCTAssertEqual(revived.store.settings.voice.rate, 0.75, accuracy: 0.001)
        XCTAssertEqual(revived.store.settings.voice.pitch, 1.25, accuracy: 0.001)
        XCTAssertEqual(revived.store.settings.voice.voiceId, "com.apple.voice.enhanced.en-GB.Serena")
        XCTAssertTrue(revived.store.settings.voice.speaksButtonsWithDevice)
        XCTAssertEqual(revived.store.settings.resolvedButtonContent, .pictureOnly)
        XCTAssertTrue(revived.store.settings.resolvedButtonWordAbove)
        XCTAssertEqual(revived.store.settings.resolvedButtonTextSize, .large)
        XCTAssertEqual(revived.store.settings.resolvedButtonFont, .plain)
        XCTAssertFalse(revived.store.hasImportedBoard)
        XCTAssertEqual(revived.profiles.displayName(for: .child1), "Star")
    }

    func testChildProfilesKeepSeparateSettingsAndNames() {
        var child1 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child1.viewportRows = 5
        child1.viewportCols = 3
        child1.backgroundHex = "111111"
        child1.colorMode = "fill"
        child1.showCoreRow = false
        child1.showRecents = false
        child1.returnHomeAfterSelection = true
        child1.messageBar.style = "compactBlue"
        child1.messageBar.speakOnTap = false
        child1.voice.engine = "server"
        child1.voice.rate = 0.75
        child1.voice.pitch = 1.25
        BoardSettingsSheet.apply(child1, store: store, grid: grid, profiles: profiles, displayName: "Star")

        profiles.switchTo(.child2, overlay: store, grid: grid)
        var child2 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child2.viewportRows = 8
        child2.viewportCols = 2
        child2.backgroundHex = "AAAAAA"
        child2.colorMode = "border"
        child2.showCoreRow = true
        child2.showRecents = true
        child2.returnHomeAfterSelection = false
        child2.messageBar.style = "standard"
        child2.messageBar.speakOnTap = true
        child2.voice.engine = "system"
        child2.voice.rate = 1.25
        child2.voice.pitch = 0.75
        BoardSettingsSheet.apply(child2, store: store, grid: grid, profiles: profiles, displayName: "Blue Team")

        let names = ProfileStore(defaults: defaults)
        XCTAssertEqual(names.displayName(for: .child1), "Star")
        XCTAssertEqual(names.displayName(for: .child2), "Blue Team")
        XCTAssertEqual(names.active, .child2)
        XCTAssertEqual(defaults.string(forKey: ProfileStore.defaultsKey), "Child 2")

        let revived1 = relaunch(profile: .child1)
        XCTAssertEqual(revived1.store.settings.backgroundHex, "111111")
        XCTAssertEqual(revived1.store.settings.colorMode, "fill")
        XCTAssertFalse(revived1.store.settings.showCoreRow)
        XCTAssertFalse(revived1.store.settings.showRecents)
        XCTAssertTrue(revived1.store.settings.returnHomeAfterSelection)
        XCTAssertEqual(revived1.store.settings.messageBar.style, "compactBlue")
        XCTAssertFalse(revived1.store.settings.messageBar.speakOnTap)
        XCTAssertEqual(revived1.store.settings.voice.engine, "server")
        XCTAssertEqual(revived1.grid.rowCount, 5)
        XCTAssertEqual(revived1.grid.columnCount, 3)

        let revived2 = relaunch(profile: .child2)
        XCTAssertEqual(revived2.store.settings.backgroundHex, "AAAAAA")
        XCTAssertEqual(revived2.store.settings.colorMode, "border")
        XCTAssertTrue(revived2.store.settings.showCoreRow)
        XCTAssertTrue(revived2.store.settings.showRecents)
        XCTAssertFalse(revived2.store.settings.returnHomeAfterSelection)
        XCTAssertEqual(revived2.store.settings.messageBar.style, "standard")
        XCTAssertTrue(revived2.store.settings.messageBar.speakOnTap)
        XCTAssertEqual(revived2.store.settings.voice.engine, "system")
        XCTAssertEqual(revived2.store.settings.voice.rate, 1.25, accuracy: 0.001)
        XCTAssertEqual(revived2.store.settings.voice.pitch, 0.75, accuracy: 0.001)
        XCTAssertEqual(revived2.grid.rowCount, 8)
        XCTAssertEqual(revived2.grid.columnCount, 2)
        XCTAssertNotEqual(revived1.store.settings, revived2.store.settings)
    }

    func testDisplayNameTrimsCapsResetsAndLeavesIdentity() {
        XCTAssertEqual(profiles.displayName(for: .child1), "Child 1")
        XCTAssertEqual(profiles.displayName(for: .child2), "Child 2")
        XCTAssertEqual(profiles.activeName, "Child 1")
        XCTAssertNil(defaults.string(forKey: "bestwishes.profileName.child1"))
        XCTAssertNil(defaults.string(forKey: "bestwishes.profileName.child2"))

        profiles.setDisplayName("  Star  \n", for: .child1)
        XCTAssertEqual(profiles.displayName(for: .child1), "Star")
        XCTAssertEqual(profiles.activeName, "Star")
        XCTAssertEqual(defaults.string(forKey: "bestwishes.profileName.child1"), "Star")

        let tooLong = String(repeating: "A", count: 30)
        profiles.setDisplayName("  \(tooLong)\n", for: .child2)
        let capped = String(repeating: "A", count: 24)
        XCTAssertEqual(profiles.displayName(for: .child2), capped)
        XCTAssertEqual(defaults.string(forKey: "bestwishes.profileName.child2"), capped)
        XCTAssertEqual(capped.count, ProfileStore.maxDisplayNameLength)

        let revived = ProfileStore(defaults: defaults)
        XCTAssertEqual(revived.displayName(for: .child1), "Star")
        XCTAssertEqual(revived.activeName, "Star")
        XCTAssertEqual(revived.displayName(for: .child2), capped)

        profiles.setDisplayName("   \n\t", for: .child1)
        XCTAssertNil(defaults.string(forKey: "bestwishes.profileName.child1"))
        XCTAssertEqual(profiles.displayName(for: .child1), "Child 1")
        XCTAssertEqual(profiles.activeName, "Child 1")
        let afterBlank = ProfileStore(defaults: defaults)
        XCTAssertEqual(afterBlank.displayName(for: .child1), "Child 1")
        XCTAssertEqual(afterBlank.activeName, "Child 1")

        profiles.setDisplayName("Blue Team", for: .child2)
        XCTAssertEqual(KidProfile.child1.rawValue, "Child 1")
        XCTAssertEqual(KidProfile.child2.rawValue, "Child 2")
        XCTAssertEqual(KidProfile(rawValue: "Child 2"), .child2)
        XCTAssertNil(KidProfile(rawValue: "Blue Team"))

        profiles.applyLaunchArguments(["-Profile", "Child 2"], overlay: store, grid: grid)
        XCTAssertEqual(profiles.active, .child2)
        XCTAssertEqual(defaults.string(forKey: ProfileStore.defaultsKey), "Child 2")
        XCTAssertEqual(profiles.activeName, "Blue Team")
        XCTAssertEqual(store.activeProfile, .child2)
    }

    func testNonImportedDraftUsesGridAndSaveDoesNotForceSixColumns() {
        XCTAssertEqual(store.settings.viewportCols, 6)
        XCTAssertEqual(store.settings.viewportRows, 4)
        grid.setColumnCount(4)
        grid.setRowCount(6)

        let draft = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        XCTAssertEqual(draft.viewportCols, 4)
        XCTAssertEqual(draft.viewportRows, 6)
        XCTAssertEqual(BoardSettingsSheet.visibleRowRange(hasImportedBoard: false), GridLayout.allowedRowRange)
        XCTAssertEqual(BoardSettingsSheet.visibleRowRange(hasImportedBoard: false), 2...8)
        XCTAssertEqual(BoardSettingsSheet.visibleRowRange(hasImportedBoard: true), 2...12)

        BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: profiles, displayName: "")
        XCTAssertEqual(grid.columnCount, 4)
        XCTAssertEqual(grid.rowCount, 6)
        XCTAssertEqual(store.settings.viewportCols, 4)
        XCTAssertEqual(store.settings.viewportRows, 6)
        XCTAssertEqual(profiles.displayName(for: .child1), "Child 1")
        XCTAssertNil(defaults.string(forKey: "bestwishes.profileName.child1"))

        let revived = relaunch(profile: .child1)
        XCTAssertEqual(revived.grid.columnCount, 4)
        XCTAssertEqual(revived.grid.rowCount, 6)
    }

    func testImportedDraftKeepsViewportAndSaveDoesNotResizeGrid() async throws {
        try await store.importBoard(from: sampleURL())
        grid.setColumnCount(2)
        grid.setRowCount(8)
        XCTAssertEqual(store.settings.viewportRows, 4)
        XCTAssertEqual(store.settings.viewportCols, 6)

        let draft = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        XCTAssertEqual(draft.viewportRows, 4)
        XCTAssertEqual(draft.viewportCols, 6)

        BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: nil, displayName: "Star")
        XCTAssertEqual(grid.columnCount, 2)
        XCTAssertEqual(grid.rowCount, 8)
        XCTAssertEqual(profiles.displayName(for: .child1), "Child 1")
    }

    func testPerBoardSizeOverrideSurvivesRelaunch() async throws {
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: sampleURL())) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        boards[1]["rows"] = 7
        boards[1]["cols"] = 3
        object["boards"] = boards
        let url = cacheRoot.appendingPathComponent("override.board.json")
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        try await store.importBoard(from: url)
        XCTAssertEqual(store.importedDocument?.profile.grid.rows, 4)
        XCTAssertEqual(store.importedDocument?.profile.grid.cols, 6)
        XCTAssertEqual(store.importedBoardRows, 6)
        XCTAssertEqual(store.importedBoardCols, 6)

        store.openFolder(id: "want")
        XCTAssertEqual(store.folderPath, ["food"])
        XCTAssertEqual(store.importedBoardRows, 7)
        XCTAssertEqual(store.importedBoardCols, 3)

        let revived = relaunch(profile: .child1)
        XCTAssertTrue(revived.store.hasImportedBoard)
        XCTAssertEqual(revived.store.folderPath, ["food"])
        XCTAssertEqual(revived.store.importedBoardRows, 7)
        XCTAssertEqual(revived.store.importedBoardCols, 3)
        XCTAssertEqual(revived.store.importedDocument?.profile.grid.rows, 4)
        XCTAssertEqual(revived.store.importedDocument?.profile.grid.cols, 6)
    }

    func testOldSettingsDropBuiltInCoreAndRecentsRowsOnce() {
        var stale = ProfileSettings.default
        stale.showCoreRow = true
        stale.showRecents = true
        stale.chromeLayoutVersion = nil
        let migrated = stale.migratingChromeDefaults()
        XCTAssertFalse(migrated.showCoreRow)
        XCTAssertFalse(migrated.showRecents)
        XCTAssertEqual(migrated.chromeLayoutVersion, 1)

        var kept = ProfileSettings.default
        kept.showCoreRow = true
        kept.showRecents = true
        kept.chromeLayoutVersion = 1
        XCTAssertTrue(kept.migratingChromeDefaults().showCoreRow)
        XCTAssertTrue(kept.migratingChromeDefaults().showRecents)
    }

    func testOldBuiltInSettingsAdoptTheThinBarLayoutOnce() {
        var stale = ProfileSettings.default
        stale.messageBar = .standard
        stale.backgroundHex = ProfileSettings.legacyBoardBackgroundHex
        stale.colorMode = "custom"
        stale.chromeLayoutVersion = 1
        let migrated = stale.migratingUnifiedLayout()
        XCTAssertEqual(migrated.messageBar.style, "compactBlue")
        XCTAssertEqual(migrated.messageBar.backgroundHex, "0000CB")
        XCTAssertTrue(migrated.messageBar.textAboveImage)
        XCTAssertTrue(migrated.messageBar.clearAfterSpeak)
        XCTAssertEqual(migrated.backgroundHex, ProfileSettings.unifiedBoardBackgroundHex)
        XCTAssertEqual(migrated.colorMode, "border")
        XCTAssertEqual(migrated.chromeLayoutVersion, ProfileSettings.currentChromeLayoutVersion)

        var customized = stale
        customized.backgroundHex = "112233"
        customized.messageBar = .compactBlue
        customized.colorMode = "fill"
        let kept = customized.migratingUnifiedLayout()
        XCTAssertEqual(kept.backgroundHex, "112233")
        XCTAssertEqual(kept.colorMode, "fill")
        XCTAssertEqual(kept.messageBar, .compactBlue)
        XCTAssertEqual(kept.chromeLayoutVersion, ProfileSettings.currentChromeLayoutVersion)

        var already = ProfileSettings.default
        already.messageBar = .standard
        already.backgroundHex = ProfileSettings.legacyBoardBackgroundHex
        already.colorMode = "custom"
        already.chromeLayoutVersion = ProfileSettings.currentChromeLayoutVersion
        XCTAssertEqual(already.migratingUnifiedLayout().messageBar.style, "standard")
        XCTAssertEqual(already.migratingUnifiedLayout().backgroundHex, ProfileSettings.legacyBoardBackgroundHex)
    }

    func testLoadingOldBuiltInSettingsMigratesTheMessageBarFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-unify-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        var stale = ProfileSettings.default
        stale.messageBar = .standard
        stale.backgroundHex = ProfileSettings.legacyBoardBackgroundHex
        stale.colorMode = "custom"
        stale.chromeLayoutVersion = 1
        cache.saveProfileSettings(stale, for: .child1)
        cache.saveMessageBarSettings(.standard, for: .child1)

        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: cache, player: SpeechPlayer(), profile: .child1)
        XCTAssertEqual(store.settings.backgroundHex, ProfileSettings.unifiedBoardBackgroundHex)
        XCTAssertEqual(store.settings.colorMode, "border")
        XCTAssertEqual(store.messageBar.style, "compactBlue")
        XCTAssertEqual(store.settings.chromeLayoutVersion, ProfileSettings.currentChromeLayoutVersion)
        XCTAssertEqual(cache.loadMessageBarSettings(for: .child1).style, "compactBlue")
    }

    func testBackgroundPaletteHexesAreValidAndDistinct() {
        let hexes = BoardBackgroundPalette.swatches.map(\.hex)
        XCTAssertEqual(Set(hexes).count, hexes.count)
        XCTAssertTrue(hexes.contains(ProfileSettings.unifiedBoardBackgroundHex), "the default canvas is one of the swatches")
        for hex in hexes {
            XCTAssertEqual(BoardBackgroundPalette.normalized(hex), hex)
        }
        XCTAssertEqual(BoardBackgroundPalette.normalized(" #e8f1fb "), "E8F1FB")
        XCTAssertNil(BoardBackgroundPalette.normalized("blue"))
        XCTAssertNil(BoardBackgroundPalette.normalized("12345"))
        XCTAssertNil(BoardBackgroundPalette.normalized(""))
    }

    func testPickedBackgroundSwatchSurvivesRelaunchPerProfile() {
        var child1 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child1.backgroundHex = BoardBackgroundPalette.swatches.first { $0.name == "Light blue" }!.hex
        BoardSettingsSheet.apply(child1, store: store, grid: grid, profiles: profiles, displayName: "")

        profiles.switchTo(.child2, overlay: store, grid: grid)
        var child2 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child2.backgroundHex = "#fff6d6"
        BoardSettingsSheet.apply(child2, store: store, grid: grid, profiles: profiles, displayName: "")

        XCTAssertEqual(relaunch(profile: .child1).store.settings.backgroundHex, "E8F1FB")
        XCTAssertEqual(relaunch(profile: .child2).store.settings.backgroundHex, "FFF6D6")
    }

    func testTypoInBackgroundKeepsThePreviousColor() {
        var draft = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        draft.backgroundHex = "F2F2F2"
        BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: profiles, displayName: "")
        draft.backgroundHex = "F2F2"
        BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: profiles, displayName: "")
        XCTAssertEqual(relaunch(profile: .child1).store.settings.backgroundHex, "F2F2F2")
    }
    func testWordTypeColorSurvivesRelaunchPerProfileAndColorsTheBoard() {
        let want = Card(word: "want", slug: "want", imageURL: "", audioURL: "")
        var child1 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child1.colorScheme = ProfileSettings.fitzgeraldScheme
        child1.colors = WordTypeColors.setting("#12ab34", for: .verb, in: child1.colors)
        BoardSettingsSheet.apply(child1, store: store, grid: grid, profiles: profiles, displayName: "")
        XCTAssertEqual(store.wordClassFill(for: want), "12AB34", "an action word takes the picked color right away")

        profiles.switchTo(.child2, overlay: store, grid: grid)
        var child2 = BoardSettingsSheet.initialDraft(store: store, grid: grid)
        child2.colorScheme = ProfileSettings.fitzgeraldScheme
        BoardSettingsSheet.apply(child2, store: store, grid: grid, profiles: profiles, displayName: "")

        let again1 = relaunch(profile: .child1).store
        XCTAssertEqual(again1.settings.colors["verb"], "12AB34")
        XCTAssertEqual(again1.wordClassFill(for: want), "12AB34", "the picked color survives a relaunch")
        XCTAssertEqual(WordTypeColors.hex(for: .noun, in: again1.settings.colors), WordClass.noun.defaultHex)
        let again2 = relaunch(profile: .child2).store
        XCTAssertNil(again2.settings.colors["verb"], "the other profile keeps the standard colors")
        XCTAssertEqual(again2.wordClassFill(for: want), WordClass.verb.defaultHex)
    }

    func testStandardWordTypeColorsClearOnlyWordTypeEntries() {
        var colors = ["verb": "112233", "noun": "445566", "special": "ABCDEF"]
        XCTAssertEqual(WordTypeColors.setting(WordClass.verb.defaultHex, for: .verb, in: colors)["verb"], nil,
                       "picking the standard color is not saved as a custom one")
        XCTAssertEqual(WordTypeColors.setting("not a color", for: .verb, in: colors), colors, "a typo changes nothing")
        XCTAssertTrue(WordTypeColors.hasCustomColors(colors))
        colors = WordTypeColors.standard(colors)
        XCTAssertEqual(colors, ["special": "ABCDEF"])
        XCTAssertFalse(WordTypeColors.hasCustomColors(colors))
        XCTAssertEqual(WordTypeColors.hex(for: .verb, in: colors), WordClass.verb.defaultHex)
    }

    private func sharedCases(_ name: String) throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/\(name).json")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    /// tests/shared/cases/word-type-colors.json (#1), the same data Android WordTypeColorsTest checks.
    func testSharedWordTypeColorCases() throws {
        let shared = try sharedCases("word-type-colors")
        let standard = shared["standard"] as! [String: String]
        XCTAssertEqual(standard, Dictionary(uniqueKeysWithValues: WordClass.allCases.map { ($0.rawValue, $0.defaultHex) }))
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(cases.count, 8)
        for c in cases {
            let id = c["id"] as! String
            let colors = c["colors"] as! [String: String]
            let type = (c["type"] as? String).flatMap { WordClass(rawValue: $0) }
            switch c["op"] as! String {
            case "set": XCTAssertEqual(WordTypeColors.setting(c["value"] as! String, for: type!, in: colors), c["expect"] as! [String: String], id)
            case "standard": XCTAssertEqual(WordTypeColors.standard(colors), c["expect"] as! [String: String], id)
            case "has_custom": XCTAssertEqual(WordTypeColors.hasCustomColors(colors), c["expect_bool"] as! Bool, id)
            case "hex": XCTAssertEqual(WordTypeColors.hex(for: type!, in: colors), c["expect_hex"] as! String, id)
            default: XCTFail("unknown op in \(id)")
            }
        }
    }

    /// tests/shared/cases/board-look.json (#169), the same data Android BoardLookTest checks.
    func testSharedBoardLookCases() throws {
        let shared = try sharedCases("board-look")
        let swatches = (shared["swatches"] as! [[String: String]]).map { BoardBackgroundPalette.Swatch(hex: $0["hex"]!, name: $0["name"]!) }
        XCTAssertEqual(BoardBackgroundPalette.swatches, swatches)
        for c in shared["normalize"] as! [[String: Any]] {
            let raw = c["raw"] as! String
            XCTAssertEqual(BoardBackgroundPalette.normalized(raw), c["expect"] as? String, raw)
        }
        let defaults = shared["defaults"] as! [String: String]
        XCTAssertEqual(ProfileSettings.default.backgroundHex, defaults["background"])
        XCTAssertEqual(ProfileSettings.default.messageBar.style, defaults["bar"])
        XCTAssertEqual(shared["bar_styles"] as! [String], ["standard", ProfileSettings.default.messageBar.style])
        XCTAssertEqual(ProfileSettings.default.messageBar.backgroundHex?.uppercased(), shared["compact_bar_hex"] as? String)

        let base = try Data(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/fixtures/folders.bestwishes.json"))
        for c in shared["import"] as! [[String: Any]] {
            let id = c["id"] as! String
            var doc = try JSONSerialization.jsonObject(with: base) as! [String: Any]
            var profile = doc["profile"] as! [String: Any]
            let look = c["profile"] as! [String: Any]
            if let background = look["background"] { profile["background"] = background }
            if let bar = look["messageBar"] as? [String: Any] {
                var merged = profile["messageBar"] as! [String: Any]
                for (key, value) in bar { merged[key] = value }
                profile["messageBar"] = merged
            }
            if let extra = look["extra"] { profile["extra"] = extra }
            doc["profile"] = profile
            let imported = ProfileSettings.fromImport(try BoardImport.decode(JSONSerialization.data(withJSONObject: doc)).profile)
            let expect = c["expect"] as! [String: String]
            XCTAssertEqual(imported.backgroundHex.uppercased(), expect["background"], id)
            XCTAssertEqual(imported.messageBar.style, expect["bar"], id)
        }
    }

    /// tests/shared/cases/settings-persistence.json (#1): caregiver settings changed in Settings, then a relaunch
    /// with fresh stores over the same saved state. The same data Android SettingsPersistenceCasesTest checks.
    func testSharedSettingsPersistenceCases() throws {
        let shared = try sharedCases("settings-persistence")
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertFalse(cases.isEmpty)
        let profilesById: [String: KidProfile] = ["child1": .child1, "child2": .child2]
        for c in cases {
            let id = c["id"] as! String
            DeferredWrites.flush()
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: cacheRoot)
            try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
            cache = AssetCache(root: cacheRoot)
            profiles = ProfileStore(defaults: defaults)
            store = CardStore(cache: cache, player: SpeechPlayer(), profile: profiles.active)
            grid = GridLayout(defaults: defaults, profile: profiles.active)
            let byProfile = c["profiles"] as! [String: [String: Any]]

            for (pid, entry) in byProfile.sorted(by: { $0.key < $1.key }) {
                let profile = profilesById[pid]!
                if profiles.active != profile {
                    profiles.switchTo(profile, overlay: store, grid: grid)
                }
                XCTAssertEqual(store.activeProfile, profile, id)
                let set = entry["set"] as! [String: Any]
                var draft = BoardSettingsSheet.initialDraft(store: store, grid: grid)
                if let v = set["gridColumns"] as? Int { draft.viewportCols = v }
                if let v = set["gridRows"] as? Int { draft.viewportRows = v }
                if let v = set["background"] as? String { draft.backgroundHex = v }
                if let w = set["wordTypeColor"] as? [String: String] {
                    draft.colors = WordTypeColors.setting(w["hex"]!, for: WordClass(importName: w["type"]!)!, in: draft.colors)
                }
                if let v = set["voiceRate"] as? Double { draft.voice.rate = v }
                if let v = set["voicePitch"] as? Double { draft.voice.pitch = v }
                if let m = set["messageBar"] as? [String: Bool] {
                    if let v = m["speakOnTap"] { draft.messageBar.speakOnTap = v }
                    if let v = m["speakOnBarTap"] { draft.messageBar.speakOnBarTap = v }
                    if let v = m["clearAfterSpeak"] { draft.messageBar.clearAfterSpeak = v }
                }
                let name = (set["displayName"] as? String) ?? profiles.displayName(for: profile)
                BoardSettingsSheet.apply(draft, store: store, grid: grid, profiles: profiles, displayName: name)
            }

            for (pid, entry) in byProfile.sorted(by: { $0.key < $1.key }) {
                let profile = profilesById[pid]!
                let again = relaunch(profile: profile)
                let expect = entry["expect"] as! [String: Any]
                let tag = "\(id) \(pid)"
                for (key, want) in expect {
                    switch key {
                    case "gridColumns":
                        XCTAssertEqual(again.grid.columnCount, want as! Int, "\(tag) gridColumns")
                    case "gridRows":
                        XCTAssertEqual(again.grid.rowCount, want as! Int, "\(tag) gridRows")
                    case "background":
                        XCTAssertEqual(again.store.settings.backgroundHex, want as! String, "\(tag) background")
                    case "wordTypeColor", "wordTypeStandard":
                        let w = want as! [String: String]
                        XCTAssertEqual(
                            WordTypeColors.hex(for: WordClass(importName: w["type"]!)!, in: again.store.settings.colors),
                            w["hex"]!, "\(tag) \(key)"
                        )
                    case "voiceRate":
                        XCTAssertEqual(again.store.settings.voice.rate, want as! Double, accuracy: 0.0001, "\(tag) voiceRate")
                    case "voicePitch":
                        XCTAssertEqual(again.store.settings.voice.pitch, want as! Double, accuracy: 0.0001, "\(tag) voicePitch")
                    case "messageBar":
                        let m = want as! [String: Bool]
                        let bar = again.store.settings.messageBar
                        XCTAssertEqual(bar.speakOnTap, m["speakOnTap"]!, "\(tag) speakOnTap")
                        XCTAssertEqual(bar.speakOnBarTap, m["speakOnBarTap"]!, "\(tag) speakOnBarTap")
                        XCTAssertEqual(bar.clearAfterSpeak, m["clearAfterSpeak"]!, "\(tag) clearAfterSpeak")
                    case "displayName":
                        XCTAssertEqual(again.profiles.displayName(for: profile), want as! String, "\(tag) displayName")
                    default:
                        XCTFail("unknown expect key \(key) in \(tag)")
                    }
                }
            }
        }
    }
}
