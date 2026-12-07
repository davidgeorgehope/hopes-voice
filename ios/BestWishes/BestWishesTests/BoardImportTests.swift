import XCTest
import UIKit
import SwiftUI
@testable import BestWishes

final class BoardImportTests: XCTestCase {
    private func sampleURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sample.board.json")
    }

    private func sampleData() throws -> Data {
        try Data(contentsOf: sampleURL())
    }

    private func sample() throws -> BoardImportDocument {
        try BoardImport.decode(from: sampleURL())
    }

    func testSampleFixtureIsValidAndLoadsExpectedBoards() throws {
        let document = try sample()
        let report = BoardImport.validate(document)
        XCTAssertEqual(report.errors, [])
        XCTAssertTrue(report.isValid)
        XCTAssertEqual(document.format, BoardImport.formatVersion)
        XCTAssertEqual(document.profile.displayName, "Child 1")
        XCTAssertEqual(document.profile.homeBoard, "home")
        XCTAssertEqual(document.profile.grid.rows, 4)
        XCTAssertEqual(document.profile.grid.cols, 6)
        XCTAssertEqual(document.profile.messageBar.style, "compactBlue")
        XCTAssertEqual(document.profile.messageBar.background, "#0000CB")
        XCTAssertEqual(document.profile.background, "#000000")
        XCTAssertEqual(document.profile.colorMode, "border")
        XCTAssertTrue(document.profile.folderBehavior.returnHomeAfterSelection)
        XCTAssertEqual(document.boards.map(\.id), ["home", "food"])
        XCTAssertEqual(document.boards[0].rows, 6)
        XCTAssertEqual(document.boards[0].cells.count, 4)
        XCTAssertEqual(document.boards[0].cells[0].id, "want")
        XCTAssertEqual(document.boards[0].cells[0].type, "folder")
        XCTAssertEqual(document.boards[0].cells[0].target, "food")
        XCTAssertEqual(document.boards[0].cells[0].addToMessage, true)
        XCTAssertEqual(document.boards[1].cells[0].id, "water")
        XCTAssertEqual(document.boards[1].cells[0].row, 0)
        XCTAssertEqual(document.boards[1].cells[0].col, 1)
    }

    func testUnknownFieldsArePreservedInExtra() throws {
        let document = try sample()
        XCTAssertEqual(document.extra["transcriptNote"], .string("public sample — no family data"))
    }

    func testWrongFormatIsRejected() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        object["format"] = "bestwishes.board/v0"
        let data = try JSONSerialization.data(withJSONObject: object)
        let document = try BoardImport.decode(data)
        let report = BoardImport.validate(document)
        XCTAssertTrue(report.errors.contains { $0.contains("format must be") })
    }

    func testDuplicateCellIdsAreListed() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var cells = boards[1]["cells"] as! [[String: Any]]
        cells[0]["id"] = "help"
        boards[1]["cells"] = cells
        object["boards"] = boards
        let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
        let report = BoardImport.validate(document)
        XCTAssertTrue(report.errors.contains { $0.contains("Duplicate cell id") && $0.contains("help") })
        XCTAssertFalse(report.isValid)
    }

    func testOverlappingPositionsAreListed() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var cells = boards[0]["cells"] as! [[String: Any]]
        var copy = cells[0]
        copy["id"] = "want-copy"
        cells.append(copy)
        boards[0]["cells"] = cells
        object["boards"] = boards
        let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
        let report = BoardImport.validate(document)
        XCTAssertTrue(report.errors.contains { $0.contains("two cells at row 0, column 0") })
    }

    func testMissingFolderTargetIsListed() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var cells = boards[0]["cells"] as! [[String: Any]]
        cells[0]["target"] = "missing-board"
        boards[0]["cells"] = cells
        object["boards"] = boards
        let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
        let report = BoardImport.validate(document)
        XCTAssertTrue(report.errors.contains { $0.contains("missing board") && $0.contains("missing-board") })
    }

    func testCellOutsideGridIsListed() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var cells = boards[0]["cells"] as! [[String: Any]]
        cells[0]["row"] = 99
        boards[0]["cells"] = cells
        object["boards"] = boards
        let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
        let report = BoardImport.validate(document)
        XCTAssertTrue(report.errors.contains { $0.contains("does not fit board") })
    }

    func testInvalidFileCollectsEveryErrorAndIsNotValid() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var homeCells = boards[0]["cells"] as! [[String: Any]]
        homeCells[0]["target"] = "missing-board"
        homeCells[1]["id"] = "want"
        boards[0]["cells"] = homeCells
        var foodCells = boards[1]["cells"] as! [[String: Any]]
        foodCells[0]["row"] = 40
        boards[1]["cells"] = foodCells
        object["boards"] = boards
        let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
        let report = BoardImport.validate(document)
        XCTAssertGreaterThanOrEqual(report.errors.count, 3)
        XCTAssertFalse(report.isValid)
    }

    func testFolderAddToMessageHonorsFlagAndWordClass() {
        let flagged = BoardImportCell(
            id: "want", row: 0, col: 0, type: "folder", label: "I want",
            speak: nil, pos: nil, bg: nil, border: nil, image: nil,
            target: "food", action: nil, addToMessage: true, hidden: false, extra: [:]
        )
        let category = BoardImportCell(
            id: "people", row: 0, col: 1, type: "folder", label: "People",
            speak: nil, pos: nil, bg: nil, border: nil, image: nil,
            target: "people", action: nil, addToMessage: nil, hidden: false, extra: [:]
        )
        let grammar = BoardImportCell(
            id: "i", row: 0, col: 2, type: "folder", label: "I",
            speak: nil, pos: nil, bg: nil, border: nil, image: nil,
            target: "i", action: nil, addToMessage: nil, hidden: false,
            extra: ["sourceWordClass": .int(0)]
        )
        let olderGrammar = BoardImportCell(
            id: "i2", row: 0, col: 3, type: "folder", label: "I",
            speak: nil, pos: nil, bg: nil, border: nil, image: nil,
            target: "i", action: nil, addToMessage: nil, hidden: false,
            extra: [BoardImport.sourceWordClassKeys[1]: .int(0)]
        )
        let behavior = BoardImportFolderBehavior.default
        XCTAssertTrue(BoardImport.folderAddsToMessage(flagged, behavior: behavior))
        XCTAssertFalse(BoardImport.folderAddsToMessage(category, behavior: behavior))
        XCTAssertTrue(BoardImport.folderAddsToMessage(grammar, behavior: behavior))
        XCTAssertTrue(BoardImport.folderAddsToMessage(olderGrammar, behavior: behavior), "older key still read")
        XCTAssertTrue(BoardImport.wordAddsToMessage(BoardImportCell(
            id: "help", row: 0, col: 3, type: "word", label: "help",
            speak: nil, pos: nil, bg: nil, border: nil, image: nil,
            target: nil, action: nil, addToMessage: nil, hidden: false, extra: [:]
        )))
    }

    @MainActor
    func testImportingTheSamplePlacesCellsAndAppliesSettings() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())

        try await store.importBoard(from: sampleURL())

        XCTAssertTrue(store.hasImportedBoard)
        XCTAssertEqual(store.settings.viewportRows, 4)
        XCTAssertEqual(store.settings.viewportCols, 6)
        XCTAssertEqual(store.settings.backgroundHex, "000000")
        XCTAssertEqual(store.settings.colorMode, "border")
        XCTAssertEqual(store.messageBar.style, "compactBlue")
        XCTAssertEqual(store.messageBar.backgroundHex, "0000CB")
        XCTAssertTrue(store.settings.returnHomeAfterSelection)
        XCTAssertFalse(store.settings.showCoreRow)
        XCTAssertEqual(store.importedBoardRows, 6)
        XCTAssertEqual(store.importedPageCount, 2)

        let slots = store.slots(rows: 6, columns: 6, editing: false)
        XCTAssertEqual(slots.count, 36)
        XCTAssertEqual(slots.first(where: { $0.coord == GridCoord(row: 0, col: 0) })?.item?.id, "folder:want")
        XCTAssertEqual(slots.first(where: { $0.coord == GridCoord(row: 0, col: 1) })?.item?.id, "help")
        XCTAssertTrue(slots.contains { $0.coord == GridCoord(row: 0, col: 2) && $0.isEmpty })
        XCTAssertEqual(slots.first(where: { $0.coord == GridCoord(row: 3, col: 0) })?.item?.id, "clear")
        // Two folder buttons can share a target without stealing each other's seats.
        XCTAssertEqual(slots.first(where: { $0.coord == GridCoord(row: 1, col: 2) })?.item?.id, "folder:things")
    }

    @MainActor
    func testInvalidImportLeavesTheBoardUnchanged() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-bad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
        let want = Card(word: "want", slug: "want", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [want], folders: [])
        XCTAssertEqual(store.currentWordSlugs, ["want"])

        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var boards = object["boards"] as! [[String: Any]]
        var cells = boards[0]["cells"] as! [[String: Any]]
        cells[0]["target"] = "does-not-exist"
        boards[0]["cells"] = cells
        object["boards"] = boards
        let bad = root.appendingPathComponent("bad.board.json")
        try JSONSerialization.data(withJSONObject: object).write(to: bad)

        do {
            try await store.importBoard(from: bad)
            XCTFail("an invalid board must not import")
        } catch {}
        XCTAssertFalse(store.hasImportedBoard)
        XCTAssertEqual(store.currentWordSlugs, ["want"])
        XCTAssertEqual(store.settings.colorMode, ProfileSettings.default.colorMode)
    }

    /// tests/shared/cases/voice-settings.json: an imported rate and pitch are clamped to the
    /// Settings ranges and snapped to 0.05, the same data Android checks (#1).
    func testSharedVoiceCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/voice-settings.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let rate = shared["rate"] as! [String: Double], pitch = shared["pitch"] as! [String: Double]
        XCTAssertEqual(BoardImportVoice.rateRange, rate["min"]!...rate["max"]!)
        XCTAssertEqual(BoardImportVoice.pitchRange, pitch["min"]!...pitch["max"]!)
        XCTAssertEqual(BoardImportVoice.step, shared["step"] as! Double)
        let byDefault = shared["default"] as! [String: Double]
        XCTAssertEqual(BoardImportVoice.default.rate, byDefault["rate"])
        XCTAssertEqual(BoardImportVoice.default.pitch, byDefault["pitch"])
        let cases = shared["cases"] as! [[String: Any]]
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let id = c["id"] as! String
            let expect = c["expect"] as! [String: Double]
            var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
            var profile = object["profile"] as! [String: Any]
            var voice = profile["voice"] as? [String: Any] ?? [:]
            voice["rate"] = c["rate"]
            voice["pitch"] = c["pitch"]
            profile["voice"] = voice
            object["profile"] = profile
            let document = try BoardImport.decode(JSONSerialization.data(withJSONObject: object))
            let settings = ProfileSettings.fromImport(document.profile)
            XCTAssertEqual(settings.voice.rate, expect["rate"]!, accuracy: 1e-9, id)
            XCTAssertEqual(settings.voice.pitch, expect["pitch"]!, accuracy: 1e-9, id)
        }
    }

    /// tests/shared/cases/file-safe-names.json: picture names for cell ids with ':' (#178), the same data Android checks.
    func testSharedFileSafeNameCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/file-safe-names.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let names = shared["names"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(names.count, 5)
        for c in names {
            let id = c["id"] as! String
            XCTAssertEqual(BoardImportFiles.fileSafeName(id), c["expect"] as? String, id)
        }
        let cases = shared["resolve"] as! [[String: Any]]
        XCTAssertGreaterThanOrEqual(cases.count, 7)
        for c in cases {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            for f in c["files"] as! [String] {
                let file = dir.appendingPathComponent(f)
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data([1]).write(to: file)
            }
            let found = BoardImportFiles.resolveGeneratedImage(cellID: c["cell"] as! String, bundle: dir, subdirectories: [])
            let relative = found.map { String($0.path.dropFirst(dir.path.count + 1)) }
            XCTAssertEqual(relative, c["expect"] as? String, c["id"] as? String ?? "")
        }
    }

    func testOmittedBarStyleIsInferredFromMessageBarLook() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var profile = object["profile"] as! [String: Any]
        var bar = profile["messageBar"] as! [String: Any]
        bar.removeValue(forKey: "style")
        bar.removeValue(forKey: "background")
        bar.removeValue(forKey: "textAboveImage")
        profile["messageBar"] = bar
        profile["messageBarLook"] = "solid blue #0000CB with a delete-last X on the right"
        profile["textBelowImages"] = false
        object["profile"] = profile
        let data = try JSONSerialization.data(withJSONObject: object)
        let document = try BoardImport.decode(data)
        let settings = ProfileSettings.fromImport(document.profile)
        XCTAssertEqual(settings.messageBar.style, "compactBlue")
        XCTAssertEqual(settings.messageBar.backgroundHex, "0000CB")
        XCTAssertTrue(settings.messageBar.textAboveImage)
    }

    func testProprietarySystemVoiceIsMappedToSamantha() throws {
        var object = try JSONSerialization.jsonObject(with: sampleData()) as! [String: Any]
        var profile = object["profile"] as! [String: Any]
        profile["voice"] = ["engine": "system", "voiceId": "proprietary.voice.bvcu", "rate": 1.0, "pitch": 1.0]
        object["profile"] = profile
        let data = try JSONSerialization.data(withJSONObject: object)
        let document = try BoardImport.decode(data)
        let settings = ProfileSettings.fromImport(document.profile)
        XCTAssertEqual(settings.voice.voiceId, "com.apple.voice.compact.en-US.Samantha")
        XCTAssertEqual(settings.voice.rate, 1.0, accuracy: 0.001)
    }

    @MainActor
    func testImportedFolderAndWordStylesUseTheCellId() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-style-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
        try await store.importBoard(from: sampleURL())

        let help = store.slots(rows: 6, columns: 6, editing: false)
            .compactMap(\.item)
            .first { $0.id == "help" }
        let want = store.slots(rows: 6, columns: 6, editing: false)
            .compactMap(\.item)
            .first { $0.id == "want" || $0.id == "folder:want" }
        XCTAssertEqual(store.style(for: help!).backgroundHex, "FFE5E6")
        XCTAssertEqual(store.style(for: help!).borderHex, "CB0001")
        XCTAssertNotNil(want)
        XCTAssertEqual(store.style(for: want!).borderHex, "66D866")
        XCTAssertEqual(store.style(for: want!).backgroundHex, "FFFFFF")
    }

    @MainActor
    func testGenerateCellPicksUpALocalOriginalNextToTheFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-pic-\(UUID().uuidString)", isDirectory: true)
        let bundle = root.appendingPathComponent("bundle", isDirectory: true)
        let generated = bundle.appendingPathComponent("generated", isDirectory: true)
        try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)
        let dest = bundle.appendingPathComponent("sample.board.json")
        try Data(contentsOf: sampleURL()).write(to: dest)

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let png = generated.appendingPathComponent("help.png")
        try image.pngData()!.write(to: png)

        let store = CardStore(cache: AssetCache(root: root.appendingPathComponent("cache")), player: SpeechPlayer())
        try await store.importBoard(from: dest)
        XCTAssertTrue(store.cache.hasImage("help"), "the local original should be cached under the cell id")
        XCTAssertNotNil(
            store.thumbnails.loadSynchronously(store.cache.imageURL(for: "help")),
            "and it should decode to a thumbnail"
        )
    }

    @MainActor
    func testOpenFolderResolvesAnImportTarget() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-open-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
        try await store.importBoard(from: sampleURL())

        store.openFolder(id: "want")
        XCTAssertEqual(store.folderPath, ["food"])
        XCTAssertTrue(store.currentItems.contains(where: { $0.id == "water" }))

        store.goHome()
        store.openFolder(id: "food")
        store.openFolder(id: "food")
        XCTAssertEqual(store.folderPath, ["food"], "opening the same folder twice should not nest it")
    }


    /// Removing an import must bring back the default (server) board at once, not leave the
    /// imported buttons on screen until the server board changes.
    @MainActor
    func testRemovingAnImportPutsTheServerBoardBack() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-clear-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: cache, player: SpeechPlayer())
        let car = BoardPayloadItem(kind: .word, slug: "car", word: "car", imageURL: "/v1/cards/car/image", audioURL: "/v1/cards/car/audio", folderId: nil)
        let toys = BoardPayloadItem(kind: .folder, slug: "toys", word: "Toys", imageURL: "/system/folder.png", children: ["ball"], name: "Toys")
        let ball = BoardPayloadItem(kind: .word, slug: "ball", word: "ball", imageURL: "/v1/cards/ball/image", audioURL: "/v1/cards/ball/audio", folderId: "toys")
        store.applyBoard(BoardResponse(items: [car, toys], folderId: nil, count: 2))
        store.applyBoard(BoardResponse(items: [ball], folderId: "toys", count: 1))
        XCTAssertEqual(Set(store.currentItemIDs), ["car", "folder:toys"])

        try await store.importBoard(from: sampleURL())
        XCTAssertTrue(store.hasImportedBoard)
        XCTAssertFalse(store.cards.contains { $0.slug == "car" })

        store.clearImportedBoard()

        XCTAssertFalse(store.hasImportedBoard)
        XCTAssertTrue(store.isAtRoot)
        XCTAssertEqual(Set(store.currentItemIDs), ["car", "folder:toys"])
        XCTAssertEqual(Set(store.cards.map(\.slug)), ["car", "ball"])
        XCTAssertEqual(store.grouping.folders.map(\.id), ["toys"])
    }

    @MainActor
    func testImportedWordTapSpeaksWithDeviceVoiceWhenThereIsNoCachedAudio() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-speak-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let player = SpeechPlayer()
        let store = CardStore(cache: AssetCache(root: root), player: player)
        try await store.importBoard(from: sampleURL())

        XCTAssertTrue(store.messageBar.speakOnTap)
        let help = store.cards.first { $0.slug == "help" }
        XCTAssertNotNil(help)
        XCTAssertEqual(help?.audioURL, "")
        XCTAssertFalse(store.cache.hasAudio("help"))
        XCTAssertNil(APIClient(baseURL: APIClient.unreachableBaseURL).absoluteURL(for: help?.audioURL ?? ""))

        XCTAssertTrue(store.selectImported(.word(help!)))
        XCTAssertEqual(player.lastSpeakSequence, ["help"])
        XCTAssertEqual(player.lastSpeechRoute, .deviceUtterance)
    }

    @MainActor
    func testImportedSpeakBarSpeaksTheSentence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-import-bar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let player = SpeechPlayer()
        let store = CardStore(cache: AssetCache(root: root), player: player)
        try await store.importBoard(from: sampleURL())

        XCTAssertTrue(store.messageBar.speakOnBarTap)
        let help = store.cards.first { $0.slug == "help" }!
        XCTAssertTrue(store.selectImported(.word(help)))
        store.speakStrip()
        XCTAssertEqual(player.lastSpeakSequence, ["help"])
        XCTAssertEqual(player.lastSpeechRoute, .deviceUtterance)
    }

    // MARK: - Large multi-folder bundles (issue #114)

    /// A synthetic family-sized bundle: a home board of folder buttons, each opening its own
    /// board, with a picture for every cell in `generated/<cell id>.png`. Cell ids carry
    /// colons, like transcribed boards do. One subfolder cell uses a JPEG.
    private func makeLargeBundle(folders: Int, perFolder: Int, side: CGFloat) throws -> (file: URL, cellIDs: [String: [String]]) {
        let bundle = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-large-\(UUID().uuidString)", isDirectory: true)
        let generated = bundle.appendingPathComponent("generated", isDirectory: true)
        try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        func picture(_ id: String, hue: CGFloat, jpeg: Bool = false) throws {
            let image = renderer.image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
                UIColor(hue: hue, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8))
            }
            if jpeg {
                try image.jpegData(compressionQuality: 0.8)!.write(to: generated.appendingPathComponent("\(id).jpg"))
            } else {
                try image.pngData()!.write(to: generated.appendingPathComponent("\(id).png"))
            }
        }
        let cols = 6
        var homeCells: [[String: Any]] = []
        var boards: [[String: Any]] = []
        var ids: [String: [String]] = [:]
        for f in 0..<folders {
            let boardID = "topic-\(f + 1)"
            let homeID = "home:\(f / cols):\(f % cols)"
            homeCells.append([
                "id": homeID, "row": f / cols, "col": f % cols, "type": "folder",
                "label": "Topic \(f + 1)", "target": boardID,
                "image": ["source": "generate", "prompt": "topic"],
            ])
            try picture(homeID, hue: CGFloat(f) / CGFloat(folders))
            ids["home", default: []].append(homeID)
            var cells: [[String: Any]] = []
            for c in 0..<perFolder {
                let id = "\(boardID):\(c / cols):\(c % cols)"
                cells.append([
                    "id": id, "row": c / cols, "col": c % cols, "type": "word",
                    "label": "word \(f + 1)-\(c + 1)",
                    "image": ["source": "generate", "prompt": "word"],
                ])
                try picture(id, hue: CGFloat(c) / CGFloat(perFolder), jpeg: f == folders - 1 && c == 0)
                ids[boardID, default: []].append(id)
            }
            boards.append(["id": boardID, "title": "Topic \(f + 1)", "rows": (perFolder + cols - 1) / cols, "cols": cols, "cells": cells])
        }
        boards.insert(["id": "home", "title": "Home", "rows": (folders + cols - 1) / cols, "cols": cols, "cells": homeCells], at: 0)
        let document: [String: Any] = [
            "format": "bestwishes.board/v1",
            "source": "synthetic-large-test",
            "profile": [
                "displayName": "Child 1", "homeBoard": "home", "grid": ["rows": 4, "cols": cols],
                "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                "messageBar": ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
                "folderBehavior": ["returnHomeAfterSelection": false],
                "colorScheme": "custom", "colors": [String: String](), "coreRow": [String](),
            ],
            "boards": boards,
        ]
        let file = bundle.appendingPathComponent("large.bestwishes.json")
        try JSONSerialization.data(withJSONObject: document).write(to: file)
        return (file, ids)
    }

    @MainActor
    func testLargeMultiFolderImportCachesEverySubfolderPictureAndKeepsThemAfterRelaunch() async throws {
        let (file, ids) = try makeLargeBundle(folders: 39, perFolder: 16, side: 32)
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent("bw-large-cache-\(UUID().uuidString)")
        let store = CardStore(cache: AssetCache(root: cacheRoot), player: SpeechPlayer())

        try await store.importBoard(from: file)

        XCTAssertNil(store.importProgress, "progress clears when the import finishes")
        let all = ids.values.flatMap { $0 }
        XCTAssertEqual(all.count, 39 + 39 * 16)
        let missing = all.filter { !store.cache.hasImage($0) || !store.cache.isLocalImage($0) }
        XCTAssertEqual(missing, [], "every cell with a generated picture (home and subfolders) is cached")

        // A fresh store on the same disk (the app relaunched, offline): subfolder pictures still draw.
        let relaunched = CardStore(cache: AssetCache(root: cacheRoot), player: SpeechPlayer())
        relaunched.loadImportedBoardIfPresent()
        XCTAssertTrue(relaunched.hasImportedBoard)
        for board in ["topic-1", "topic-20", "topic-39"] {
            relaunched.folderPath = [board]
            let words = relaunched.slots(rows: 3, columns: 6, editing: false).compactMap(\.item)
            XCTAssertEqual(words.count, 16, board)
            for item in words {
                XCTAssertNotNil(
                    relaunched.thumbnails.loadSynchronously(relaunched.cache.imageURL(for: item.id)),
                    "\(board): \(item.id) should show its picture"
                )
            }
        }
    }

    @MainActor
    func testLargeImportLetsTheMainThreadRunWhilePicturesCopy() async throws {
        let (file, ids) = try makeLargeBundle(folders: 12, perFolder: 16, side: 256)
        let total = ids.values.reduce(0) { $0 + $1.count }
        let store = CardStore(
            cache: AssetCache(root: FileManager.default.temporaryDirectory.appendingPathComponent("bw-large-main-\(UUID().uuidString)")),
            player: SpeechPlayer()
        )
        let importing = Task { @MainActor in try await store.importBoard(from: file) }
        var seen: Set<Int> = []
        let deadline = Date().addingTimeInterval(120)
        // Spin on the main actor: each turn only runs if the import is not holding it.
        while (store.importProgress != nil || seen.isEmpty), Date() < deadline {
            if let progress = store.importProgress {
                XCTAssertTrue(progress.total == 0 || progress.total == total)
                seen.insert(progress.done)
            }
            await Task.yield()
        }
        try await importing.value
        XCTAssertTrue(store.hasImportedBoard)
        XCTAssertTrue(seen.contains { $0 > 0 && $0 < total }, "the main thread saw the import partway, so it was free to draw progress (saw \(seen.count) steps)")
    }

    @MainActor
    func testImportStoppedBeforeItFinishesLeavesThePreviousBoard() async throws {
        let (file, _) = try makeLargeBundle(folders: 4, perFolder: 6, side: 16)
        let store = CardStore(
            cache: AssetCache(root: FileManager.default.temporaryDirectory.appendingPathComponent("bw-large-stop-\(UUID().uuidString)")),
            player: SpeechPlayer()
        )
        let want = Card(word: "want", slug: "want", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [want], folders: [])
        let importing = Task { @MainActor in try await store.importBoard(from: file) }
        // While pictures are still copying, the board on screen (and on disk) is the old one.
        let deadline = Date().addingTimeInterval(60)
        var checked = false
        while !store.hasImportedBoard, Date() < deadline {
            if let progress = store.importProgress, progress.done > 0, progress.done < progress.total {
                XCTAssertFalse(store.hasImportedBoard)
                XCTAssertNil(store.cache.loadImportedBoard(for: store.activeProfile), "the board file is written last")
                XCTAssertEqual(store.currentWordSlugs, ["want"])
                checked = true
            }
            await Task.yield()
        }
        XCTAssertTrue(checked, "the import should be observable partway through")
        try await importing.value
        XCTAssertTrue(store.hasImportedBoard)
    }

    @MainActor
    func testSecondImportWhileOneIsRunningIsRefused() async throws {
        let (file, _) = try makeLargeBundle(folders: 6, perFolder: 16, side: 64)
        let store = CardStore(
            cache: AssetCache(root: FileManager.default.temporaryDirectory.appendingPathComponent("bw-large-twice-\(UUID().uuidString)")),
            player: SpeechPlayer()
        )
        let first = Task { @MainActor in try await store.importBoard(from: file) }
        let deadline = Date().addingTimeInterval(30)
        while store.importProgress == nil, Date() < deadline { await Task.yield() }
        do {
            try await store.importBoard(from: file)
            XCTFail("a second import must wait for the first")
        } catch {}
        try await first.value
        XCTAssertTrue(store.hasImportedBoard)
    }

    func testFilePlanFindsSubfolderPicturesWithColonIdsAndListsMissingFiles() throws {
        let (file, ids) = try makeLargeBundle(folders: 3, perFolder: 4, side: 8)
        let document = try BoardImport.decode(Data(contentsOf: file))
        let bundle = file.deletingLastPathComponent()
        let plan = BoardImportFiles.plan(for: document, bundle: bundle)
        XCTAssertEqual(plan.missing, [])
        XCTAssertEqual(Set(plan.jobs.map(\.slug)), Set(ids.values.flatMap { $0 }))
        XCTAssertEqual(plan.jobs.first { $0.slug == "topic-3:0:0" }?.source.pathExtension, "jpg")

        var broken = document
        broken.boards[1].cells[0].image = BoardImportImage(source: "file", prompt: nil, path: "images/nowhere.heic")
        let brokenPlan = BoardImportFiles.plan(for: broken, bundle: bundle)
        XCTAssertEqual(brokenPlan.missing.count, 1)
    }

    /// Synthetic copy of the reported Numbers layout: gaps, 20 where 16 belongs,
    /// 14 at the end, 2/8/16 missing, and generated pictures on every numeral.
    private func messyNumbersDocument() throws -> (document: BoardImportDocument, raw: Data) {
        let cells: [(Int, Int, String)] = [
            (0, 0, "Go back"),
            (0, 1, "1"),
            (0, 3, "3"),
            (0, 4, "4"),
            (0, 5, "5"),
            (1, 1, "6"),
            (1, 2, "7"),
            (1, 4, "9"),
            (1, 5, "10"),
            (2, 0, "12"),
            (2, 1, "13"),
            (2, 2, "20"),
            (2, 3, "15"),
            (2, 4, "17"),
            (2, 5, "14"),
            (3, 1, "19"),
            (3, 4, "18"),
            (4, 5, "11"),
        ]
        var cellJSON: [String] = []
        for (row, col, label) in cells {
            let id = "learning__numbers:\(row):\(col)"
            cellJSON.append("""
                    {"id": "\(id)", "row": \(row), "col": \(col), "type": "word", "label": "\(label)", "image": {"source": "generate", "prompt": "\(label)"}}
                """)
        }
        let json = """
        {
          "format": "bestwishes.board/v1",
          "source": "synthetic-test",
          "profile": {
            "displayName": "Child 1",
            "homeBoard": "home",
            "grid": { "rows": 5, "cols": 6 },
            "voice": { "engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0 },
            "messageBar": { "enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false },
            "folderBehavior": { "returnHomeAfterSelection": false },
            "colorScheme": "custom",
            "colors": {},
            "coreRow": []
          },
          "boards": [
            {
              "id": "home",
              "title": "Home",
              "rows": 2,
              "cols": 6,
              "cells": [
                {"id": "learning-numbers", "row": 0, "col": 0, "type": "folder", "label": "Numbers", "target": "learning__numbers", "image": {"source": "generate", "prompt": "Numbers"}}
              ]
            },
            {
              "id": "learning__numbers",
              "title": "Numbers",
              "rows": 5,
              "cols": 6,
              "cells": [
                \(cellJSON.joined(separator: ",\n"))
              ]
            }
          ]
        }
        """
        let data = Data(json.utf8)
        return (try BoardImport.decode(data), data)
    }

    private func numberLabels(in store: CardStore, rows: Int = 5, columns: Int = 6) -> [String] {
        store.folderPath = ["learning__numbers"]
        let slots = store.slots(rows: rows, columns: columns, editing: false)
        return slots.compactMap { slot in
            guard let item = slot.item else { return nil }
            let label = store.displayLabel(for: item)
            return label
        }
    }

    @MainActor
    func testNumbersBoardIsOrderedTextOnlyNumeralsWithNoGaps() throws {
        let (document, data) = try messyNumbersDocument()
        // The raw import still has the messy layout; this is the bug.
        let rawNumbers = document.boards.first { $0.id == "learning__numbers" }
        XCTAssertEqual(rawNumbers?.cells.first { $0.row == 2 && $0.col == 2 }?.label, "20")
        XCTAssertFalse(rawNumbers?.cells.contains { $0.label == "16" } ?? true)

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-numbers-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer(), profile: .child1)
        store.applyImportedDocument(document, raw: data)

        let expected = (1...20).map(String.init)
        let labels = numberLabels(in: store)
        XCTAssertEqual(
            labels.filter { Int($0) != nil },
            expected,
            "Numbers should read 1–20 in order with missing numerals filled in"
        )
        XCTAssertFalse(labels.contains("Go back"))

        store.folderPath = ["learning__numbers"]
        let slots = store.slots(rows: 5, columns: 6, editing: false)
        let firstTwenty = Array(slots.prefix(20))
        XCTAssertTrue(firstTwenty.allSatisfy { !$0.isEmpty }, "No empty gaps among 1–20")
        XCTAssertEqual(firstTwenty.map { store.displayLabel(for: $0.item!) }, expected)
        for slot in firstTwenty {
            let style = store.style(for: slot.item!)
            XCTAssertEqual(style.contentMode, .wordOnly, "\(store.displayLabel(for: slot.item!)) should be a large text numeral, not a picture")
        }

        let repaired = store.importedDocument?.boards.first { $0.id == "learning__numbers" }
        XCTAssertEqual(Set(repaired?.cells.compactMap { $0.image?.source } ?? []), ["none"])
        XCTAssertEqual(repaired?.cells.map(\.label).sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }, expected)
    }

    @MainActor
    func testExistingImportedNumbersBoardIsRepairedOnLoad() throws {
        let (_, data) = try messyNumbersDocument()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-numbers-load-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        cache.saveImportedBoard(data, for: .child1)

        let store = CardStore(cache: cache, player: SpeechPlayer(), profile: .child1)
        XCTAssertTrue(store.hasImportedBoard)
        let expected = (1...20).map(String.init)
        XCTAssertEqual(numberLabels(in: store).filter { Int($0) != nil }, expected)

        store.folderPath = ["learning__numbers"]
        let firstTwenty = Array(store.slots(rows: 5, columns: 6, editing: false).prefix(20))
        XCTAssertTrue(firstTwenty.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(firstTwenty.map { store.displayLabel(for: $0.item!) }, expected)
        for slot in firstTwenty {
            XCTAssertEqual(store.style(for: slot.item!).contentMode, .wordOnly)
        }
    }

    @MainActor
    func testNumeralLabelsPreferTextOnlyEvenWithoutAnImport() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-numeral-style-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer(), profile: .child1)
        let one = Card(word: "1", slug: "num-1", imageURL: "https://example.invalid/1.png", audioURL: "")
        XCTAssertEqual(store.style(for: .word(one)).contentMode, .wordOnly, "A numeral should not show a picture")
        let twelve = Card(word: "12", slug: "num-12", imageURL: "https://example.invalid/12.png", audioURL: "")
        XCTAssertEqual(store.style(for: .word(twelve)).contentMode, .wordOnly)
        let help = Card(word: "help", slug: "help", imageURL: "https://example.invalid/help.png", audioURL: "")
        XCTAssertNotEqual(store.style(for: .word(help)).contentMode, .wordOnly)
    }

    private func lettersAndArticleDocument(profileRows: Int = 5) throws -> (document: BoardImportDocument, raw: Data) {
        var letterCells: [String] = []
        for i in 0..<26 {
            let label = String(UnicodeScalar(65 + i)!)
            let index = i + 1 // leave 0,0 for Go Back
            let row = index / 6
            let col = index % 6
            letterCells.append("""
                {"id": "abcs:\(row):\(col)", "row": \(row), "col": \(col), "type": "word", "label": "\(label)", "image": {"source": "generate", "prompt": "\(label)"}}
                """)
        }
        let json = """
        {
          "format": "bestwishes.board/v1",
          "source": "synthetic-test",
          "profile": {
            "displayName": "Child 1",
            "homeBoard": "home",
            "grid": { "rows": \(profileRows), "cols": 6 },
            "voice": { "engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0 },
            "messageBar": { "enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false },
            "folderBehavior": { "returnHomeAfterSelection": false },
            "colorScheme": "custom",
            "colors": {},
            "coreRow": []
          },
          "boards": [
            {
              "id": "home",
              "title": "Home",
              "rows": 2,
              "cols": 6,
              "cells": [
                {"id": "folder-abcs", "row": 0, "col": 0, "type": "folder", "label": "ABCs", "target": "abcs", "image": {"source": "generate", "prompt": "ABCs"}},
                {"id": "folder-lunch", "row": 0, "col": 1, "type": "folder", "label": "Lunch", "target": "lunch", "image": {"source": "generate", "prompt": "Lunch"}},
                {"id": "home-i", "row": 1, "col": 0, "type": "word", "label": "I", "image": {"source": "generate", "prompt": "I"}}
              ]
            },
            {
              "id": "abcs",
              "title": "ABCs",
              "rows": 5,
              "cols": 6,
              "cells": [
                {"id": "abcs-back", "row": 0, "col": 0, "type": "action", "label": "Go Back", "action": "back", "image": {"source": "generate", "prompt": "Go Back"}},
                \(letterCells.joined(separator: ",\n"))
              ]
            },
            {
              "id": "lunch",
              "title": "Lunch",
              "rows": 2,
              "cols": 6,
              "cells": [
                {"id": "lunch-a", "row": 0, "col": 0, "type": "word", "label": "a", "image": {"source": "generate", "prompt": "a"}},
                {"id": "lunch-sandwich", "row": 0, "col": 1, "type": "word", "label": "sandwich", "image": {"source": "generate", "prompt": "sandwich"}}
              ]
            }
          ]
        }
        """
        let data = Data(json.utf8)
        return (try BoardImport.decode(data), data)
    }

    @MainActor
    func testAlphabetLettersAreTextOnlyButTheArticleAIsNot() throws {
        let (document, data) = try lettersAndArticleDocument()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-letters-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer(), profile: .child1)
        store.applyImportedDocument(document, raw: data)

        store.folderPath = ["abcs"]
        let letters = store.slots(rows: 5, columns: 6, editing: false)
            .compactMap { $0.item }
            .filter { store.displayLabel(for: $0).count == 1 }
        XCTAssertEqual(letters.count, 26)
        for item in letters {
            let label = store.displayLabel(for: item)
            XCTAssertEqual(store.style(for: item).contentMode, .wordOnly, "\(label) on ABCs should be a text-only letter")
        }
        let repaired = store.importedDocument?.boards.first { $0.id == "abcs" }
        let letterSources = Set((repaired?.cells ?? []).compactMap { cell -> String? in
            GlyphTile.isSingleLetter(cell.label) ? cell.image?.source : nil
        })
        XCTAssertEqual(letterSources, ["none"])

        store.folderPath = ["lunch"]
        let article = store.slots(rows: 2, columns: 6, editing: false)
            .compactMap(\.item)
            .first { store.displayLabel(for: $0) == "a" }
        XCTAssertNotNil(article)
        XCTAssertNotEqual(store.style(for: article!).contentMode, .wordOnly, "the article a on Lunch must keep its usual word tile")

        store.folderPath = []
        let pronoun = store.slots(rows: 2, columns: 6, editing: false)
            .compactMap(\.item)
            .first { store.displayLabel(for: $0) == "I" }
        XCTAssertNotNil(pronoun)
        XCTAssertNotEqual(store.style(for: pronoun!).contentMode, .wordOnly, "the pronoun I on Home keeps its picture")
    }

    /// The imported profile often keeps a 4-row viewport, so a 5-row ABCs board
    /// used to spill X–Y–Z onto a second page and leave a large empty band.
    @MainActor
    func testAlphabetBoardFitsOnOnePageWhenProfileViewportIsFourRows() throws {
        let (document, data) = try lettersAndArticleDocument(profileRows: 4)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-letters-onepage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer(), profile: .child1)
        store.applyImportedDocument(document, raw: data)

        XCTAssertEqual(store.settings.viewportRows, 4, "other boards keep the profile viewport")

        store.folderPath = ["abcs"]
        XCTAssertEqual(store.importedPageCount, 1, "ABCs plus Go Back must fit on one page")
        let rows = store.importedBoardRows ?? 0
        let cols = store.importedBoardCols ?? 0
        XCTAssertGreaterThanOrEqual(rows * cols, 27, "the packed alphabet grid seats Go Back and A–Z")
        let labels = store.slots(rows: rows, columns: cols, editing: false)
            .compactMap(\.item)
            .map { store.displayLabel(for: $0) }
        XCTAssertEqual(labels.filter { $0.count == 1 && $0.first!.isLetter }.count, 26)
        XCTAssertTrue(labels.contains { $0.caseInsensitiveCompare("Go Back") == .orderedSame })

        store.folderPath = []
        // Home is a short pictured board; the 4-row viewport must not grow for it.
        XCTAssertEqual(store.settings.viewportRows, 4)
        XCTAssertLessThanOrEqual(store.importedBoardRows ?? 0, 4)
    }

    func testAlphabetPageGridFillsIPhoneAndIPadBoardAreaOnOnePage() {
        // Board area under the nav and compact message bar, from typical device sizes.
        let phones: [(String, CGSize, BoardChrome)] = [
            ("iPhone", CGSize(width: 393, height: 640), BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 393, columnCount: 6, availableHeight: 852)),
            ("iPad", CGSize(width: 744, height: 1000), BoardChrome.make(horizontalSizeClass: .regular, availableWidth: 744, columnCount: 6, availableHeight: 1133)),
        ]
        for (name, available, chrome) in phones {
            let verticalPadding = chrome.gridPadding + chrome.highlightStroke
            let grid = LetterBoard.pageGrid(
                cellCount: 27,
                available: available,
                horizontalPadding: chrome.gridPadding,
                verticalPadding: verticalPadding,
                spacing: chrome.gridSpacing,
                preferredCols: 6
            )
            XCTAssertGreaterThanOrEqual(grid.rows * grid.cols, 27, "\(name): seats for Go Back and A–Z")
            XCTAssertEqual(
                BoardPaging.pageCount(totalRows: grid.rows, rowsPerPage: grid.rows),
                1,
                "\(name): the chosen grid is a single page"
            )
            let usedHeight = verticalPadding * 2
                + grid.cellHeight * CGFloat(grid.rows)
                + chrome.gridSpacing * CGFloat(max(grid.rows - 1, 0))
            XCTAssertLessThanOrEqual(usedHeight, available.height + 0.5, "\(name): rows must fit in the board area")
            XCTAssertGreaterThan(
                usedHeight / available.height,
                0.85,
                "\(name): the alphabet grid should fill the leftover band, not leave a large empty region (used \(usedHeight) of \(available.height))"
            )
            let usedWidth = chrome.gridPadding * 2
                + grid.cellWidth * CGFloat(grid.cols)
                + chrome.gridSpacing * CGFloat(max(grid.cols - 1, 0))
            XCTAssertGreaterThan(usedWidth / available.width, 0.85, "\(name): columns should span the board width")
            XCTAssertGreaterThan(grid.cellWidth, 40, "\(name): tiles stay tappable")
            XCTAssertGreaterThan(grid.cellHeight, 40, "\(name): tiles stay tappable")
        }
    }

    func testAlphabetPageGridDoesNotApplyToANormalPicturedBoardHeight() {
        // Pictured boards still use the 1.6 aspect cap, so a 4-row 6-col phone
        // board may leave unused height. That path must stay unchanged.
        let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 393, columnCount: 6, availableHeight: 852)
        let verticalPadding = chrome.gridPadding + chrome.highlightStroke
        let cellWidth = chrome.cellWidth(columns: 6)
        let capped = chrome.boardCellHeight(
            available: 640,
            rows: 4,
            cellWidth: cellWidth,
            verticalPadding: verticalPadding,
            spacing: chrome.gridSpacing
        )
        XCTAssertLessThanOrEqual(capped, cellWidth * BoardChrome.maximumCellAspect + 0.5)
        let used = verticalPadding * 2 + capped * 4 + chrome.gridSpacing * 3
        XCTAssertLessThan(used / 640, 0.85, "sanity: the old 4-row cap is what left wasted space")
    }

}


/// Tap-flow behavior of imported boards: what a tap adds to the message bar and which board
/// shows next. Covers word cells that open a board, speaking and silent folders, home/back
/// actions, the return-home jump after a leaf word, and nested folders.
final class ImportedFlowTests: XCTestCase {
    private static let doc = """
    {
      "format": "bestwishes.board/v1",
      "source": "synthetic-test",
      "profile": {
        "displayName": "Child 1",
        "homeBoard": "home",
        "grid": { "rows": 4, "cols": 6 },
        "voice": { "engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0 },
        "messageBar": { "enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": true },
        "folderBehavior": { "returnHomeAfterSelection": true }
      },
      "boards": [
        { "id": "home", "title": "Home", "cells": [
          { "id": "h-want", "row": 0, "col": 0, "type": "folder", "label": "I want", "target": "want", "addToMessage": true },
          { "id": "h-drink", "row": 0, "col": 1, "type": "folder", "label": "Drink", "speak": "Drink", "target": "drink", "addToMessage": true },
          { "id": "h-learn", "row": 0, "col": 2, "type": "folder", "label": "Learning", "target": "learning" },
          { "id": "h-help", "row": 0, "col": 3, "type": "word", "label": "help" },
          { "id": "h-actions", "row": 0, "col": 4, "type": "folder", "label": "Actions", "target": "actions" },
          { "id": "h-i", "row": 0, "col": 5, "type": "folder", "label": "I", "target": "pronoun", "addToMessage": true },
          { "id": "h-feel", "row": 1, "col": 0, "type": "folder", "label": "Feelings", "target": "feelings" }
        ]},
        { "id": "want", "title": "I want", "cells": [
          { "id": "w-eat", "row": 0, "col": 0, "type": "word", "label": "to eat", "target": "food" },
          { "id": "w-drink", "row": 0, "col": 1, "type": "folder", "label": "to drink", "target": "drink", "addToMessage": true },
          { "id": "w-go", "row": 0, "col": 2, "type": "folder", "label": "to go", "target": "places", "addToMessage": true },
          { "id": "w-play", "row": 0, "col": 3, "type": "folder", "label": "to play", "target": "toys", "addToMessage": true },
          { "id": "w-things", "row": 0, "col": 4, "type": "folder", "label": "Things", "target": "things" },
          { "id": "w-quiet", "row": 0, "col": 5, "type": "word", "label": "hush", "target": "toys", "addToMessage": false },
          { "id": "w-back", "row": 1, "col": 0, "type": "action", "label": "Go Back", "action": "back" }
        ]},
        { "id": "food", "title": "Food", "cells": [
          { "id": "f-chips", "row": 0, "col": 0, "type": "word", "label": "chips" },
          { "id": "f-snacks", "row": 0, "col": 1, "type": "folder", "label": "Snacks", "target": "snacks", "addToMessage": false },
          { "id": "f-home", "row": 0, "col": 2, "type": "action", "label": "Go Home", "action": "home" },
          { "id": "f-back", "row": 0, "col": 3, "type": "action", "label": "Go Back", "action": "back" }
        ]},
        { "id": "snacks", "title": "Snacks", "cells": [
          { "id": "s-pretzels", "row": 0, "col": 0, "type": "word", "label": "pretzels" },
          { "id": "s-home", "row": 0, "col": 1, "type": "action", "label": "Go Home", "action": "home" },
          { "id": "s-back", "row": 0, "col": 2, "type": "action", "label": "Go Back", "action": "back" }
        ]},
        { "id": "drink", "title": "Drink", "cells": [
          { "id": "d-milk", "row": 0, "col": 0, "type": "word", "label": "milk" },
          { "id": "d-water", "row": 0, "col": 1, "type": "word", "label": "water" },
          { "id": "d-juice", "row": 0, "col": 2, "type": "word", "label": "juice" }
        ]},
        { "id": "places", "title": "Places", "cells": [
          { "id": "p-outside", "row": 0, "col": 0, "type": "word", "label": "outside" }
        ]},
        { "id": "toys", "title": "Toys", "cells": [
          { "id": "t-dolls", "row": 0, "col": 0, "type": "word", "label": "dolls" }
        ]},
        { "id": "things", "title": "Things", "cells": [
          { "id": "th-ball", "row": 0, "col": 0, "type": "word", "label": "ball" }
        ]},
        { "id": "learning", "title": "Learning", "cells": [
          { "id": "l-shapes", "row": 0, "col": 0, "type": "folder", "label": "Shapes", "target": "shapes", "addToMessage": false,
            "extra": { "sourceWordClass": "noun" } },
          { "id": "l-colors", "row": 0, "col": 1, "type": "folder", "label": "Colors", "target": "colors",
            "extra": { "sourceWordClass": "adjective" } }
        ]},
        { "id": "shapes", "title": "Shapes", "cells": [
          { "id": "sh-circle", "row": 0, "col": 0, "type": "word", "label": "circle" }
        ]},
        { "id": "colors", "title": "Colors", "cells": [
          { "id": "c-red", "row": 0, "col": 0, "type": "word", "label": "red" }
        ]},
        { "id": "actions", "title": "Actions", "cells": [
          { "id": "a-go", "row": 0, "col": 0, "type": "folder", "label": "go ...", "speak": "go", "target": "places", "addToMessage": true },
          { "id": "a-see", "row": 0, "col": 1, "type": "word", "label": "see", "target": "toys" },
          { "id": "a-open", "row": 0, "col": 2, "type": "folder", "label": "open", "target": "things", "addToMessage": true },
          { "id": "a-jump", "row": 0, "col": 3, "type": "word", "label": "jump" }
        ]},
        { "id": "pronoun", "title": "I", "cells": [
          { "id": "i-want", "row": 0, "col": 0, "type": "word", "label": "want", "target": "want" },
          { "id": "i-need", "row": 0, "col": 1, "type": "folder", "label": "need", "target": "need", "addToMessage": true },
          { "id": "i-hear", "row": 0, "col": 2, "type": "folder", "label": "hear", "target": "hear", "addToMessage": true }
        ]},
        { "id": "need", "title": "need", "cells": [
          { "id": "n-eat", "row": 0, "col": 0, "type": "word", "label": "to eat", "target": "food" },
          { "id": "n-drink", "row": 0, "col": 1, "type": "folder", "label": "to drink", "target": "drink", "addToMessage": true },
          { "id": "n-things", "row": 0, "col": 2, "type": "folder", "label": "Things", "target": "things" }
        ]},
        { "id": "hear", "title": "hear", "cells": [
          { "id": "he-animals", "row": 0, "col": 0, "type": "folder", "label": "Animals", "target": "toys" },
          { "id": "he-things", "row": 0, "col": 1, "type": "folder", "label": "Things", "target": "things" }
        ]},
        { "id": "feelings", "title": "Feelings", "cells": [
          { "id": "fe-happy", "row": 0, "col": 0, "type": "word", "label": "happy" },
          { "id": "fe-home", "row": 0, "col": 1, "type": "action", "label": "Go Back", "action": "home" }
        ]}
      ]
    }
    """

    private var roots: [URL] = []

    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots = []
        super.tearDown()
    }

    @MainActor
    private func makeStore(_ json: String = ImportedFlowTests.doc) throws -> CardStore {
        let data = Data(json.utf8)
        let document = try BoardImport.decode(data)
        XCTAssertEqual(BoardImport.validate(document).errors, [])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        let store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
        store.applyImportedDocument(document, raw: data)
        return store
    }

    @MainActor
    private func tap(_ store: CardStore, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let item = store.currentItems.first(where: { store.displayLabel(for: $0) == label }) else {
            XCTFail("“\(label)” is not on board \(store.folderPath.last ?? "home")", file: file, line: line)
            return
        }
        store.select(item)
    }

    @MainActor
    private func bar(_ store: CardStore) -> [String] {
        store.strip.chips.map { store.chipLabel($0) }
    }

    @MainActor
    private func sentence(_ store: CardStore) -> String {
        store.strip.chips.map { $0.text ?? store.speakText(for: $0.card) }.joined(separator: " ")
    }

    // MARK: word cells that open a board

    @MainActor
    func testWordThatOpensABoardAddsTheWordAndStaysOnTheNewBoard() throws {
        let store = try makeStore()
        tap(store, "I want")
        XCTAssertEqual(store.folderPath, ["want"])
        tap(store, "to eat")
        XCTAssertEqual(store.folderPath, ["want", "food"], "a word with a target must not snap back home")
        XCTAssertEqual(bar(store), ["I want", "to eat"])
        tap(store, "chips")
        XCTAssertEqual(store.folderPath, [], "a plain word still returns home")
        XCTAssertEqual(sentence(store), "I want to eat chips")
    }

    @MainActor
    func testWordLinksChainAcrossBoards() throws {
        let store = try makeStore()
        tap(store, "I")
        tap(store, "want")
        XCTAssertEqual(store.folderPath, ["pronoun", "want"])
        tap(store, "to drink")
        tap(store, "juice")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(sentence(store), "I want to drink juice")
    }

    @MainActor
    func testWordLinkFromAnotherBoardReachesTheSameTarget() throws {
        let store = try makeStore()
        tap(store, "I")
        tap(store, "need")
        tap(store, "to eat")
        XCTAssertEqual(store.folderPath.last, "food")
        tap(store, "chips")
        XCTAssertEqual(sentence(store), "I need to eat chips")
    }

    @MainActor
    func testWordLinkInsideACategoryBoardOpensItsTarget() throws {
        let store = try makeStore()
        tap(store, "Actions")
        tap(store, "see")
        XCTAssertEqual(store.folderPath, ["actions", "toys"])
        XCTAssertEqual(bar(store), ["see"])
    }

    @MainActor
    func testWordLinkThatDoesNotAddStillOpensItsTarget() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "hush")
        XCTAssertEqual(store.folderPath, ["want", "toys"])
        XCTAssertEqual(bar(store), ["I want"])
    }

    func testWordLinkToAMissingBoardIsRejected() throws {
        let json = Self.doc.replacingOccurrences(of: #""label": "jump" }"#, with: #""label": "jump", "target": "nowhere" }"#)
        let report = BoardImport.validate(try BoardImport.decode(Data(json.utf8)))
        XCTAssertFalse(report.isValid)
        XCTAssertTrue(report.errors.contains { $0.contains("nowhere") })
    }

    // MARK: speaking and silent folders

    @MainActor
    func testSpeakingFolderAddsItsWord() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "to drink")
        XCTAssertEqual(bar(store), ["I want", "to drink"])
        tap(store, "milk")
        XCTAssertEqual(sentence(store), "I want to drink milk")
    }

    @MainActor
    func testSpeakingFolderOnASecondBoard() throws {
        let store = try makeStore()
        tap(store, "I")
        tap(store, "need")
        tap(store, "to drink")
        tap(store, "water")
        XCTAssertEqual(sentence(store), "I need to drink water")
    }

    @MainActor
    func testSpeakingFolderUsesItsSpeakText() throws {
        let store = try makeStore()
        tap(store, "Actions")
        tap(store, "go ...")
        tap(store, "outside")
        XCTAssertEqual(sentence(store), "go outside")
    }

    @MainActor
    func testSpeakingFolderOpenAddsItsLabel() throws {
        let store = try makeStore()
        tap(store, "Actions")
        tap(store, "open")
        tap(store, "ball")
        XCTAssertEqual(sentence(store), "open ball")
    }

    @MainActor
    func testFolderWithMatchingCaseSpeakTextKeepsItsCase() throws {
        let store = try makeStore()
        tap(store, "Drink")
        tap(store, "water")
        XCTAssertEqual(sentence(store), "Drink water")
        XCTAssertEqual(store.folderPath, [])
    }

    @MainActor
    func testExplicitFalseKeepsAWordClassFolderSilent() throws {
        let store = try makeStore()
        tap(store, "Learning")
        tap(store, "Shapes")
        XCTAssertEqual(bar(store), [], "addToMessage false wins over the word class")
        tap(store, "circle")
        XCTAssertEqual(sentence(store), "circle")
    }

    @MainActor
    func testWordClassFolderWithoutAFlagStillSpeaks() throws {
        let store = try makeStore()
        tap(store, "Learning")
        tap(store, "Colors")
        tap(store, "red")
        XCTAssertEqual(sentence(store), "Colors red")
    }

    @MainActor
    func testCategoryFolderAddsNothing() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "Things")
        tap(store, "ball")
        XCTAssertEqual(sentence(store), "I want ball")
    }

    @MainActor
    func testSharedBoardIsReachedFromEveryLink() throws {
        let store = try makeStore()
        for path in [["I", "need", "Things"], ["I", "hear", "Things"], ["I want", "Things"]] {
            store.goHome()
            store.clearStrip()
            for label in path { tap(store, label) }
            XCTAssertEqual(store.folderPath.last, "things", "\(path)")
        }
        tap(store, "ball")
        XCTAssertEqual(store.folderPath, [])
    }

    @MainActor
    func testSilentFolderOnASpeakingPath() throws {
        let store = try makeStore()
        tap(store, "I")
        tap(store, "hear")
        tap(store, "Animals")
        XCTAssertEqual(store.folderPath, ["pronoun", "hear", "toys"])
        XCTAssertEqual(bar(store), ["I", "hear"])
    }

    // MARK: home, back, and the return-home jump

    @MainActor
    func testHomeActionJumpsToTheRootFromANestedBoard() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "to eat")
        tap(store, "Snacks")
        XCTAssertEqual(store.folderPath, ["want", "food", "snacks"])
        tap(store, "Go Home")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(bar(store), ["I want", "to eat"], "navigation actions leave the bar alone")
    }

    @MainActor
    func testBackActionGoesUpOneLevel() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "to eat")
        tap(store, "Snacks")
        tap(store, "Go Back")
        XCTAssertEqual(store.folderPath, ["want", "food"])
        tap(store, "Go Back")
        XCTAssertEqual(store.folderPath, ["want"])
    }

    @MainActor
    func testHomeActionLabelledGoBackStillGoesHome() throws {
        let store = try makeStore()
        tap(store, "Feelings")
        tap(store, "Go Back")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(bar(store), [])
    }

    @MainActor
    func testLeafWordInANestedFolderReturnsHome() throws {
        let store = try makeStore()
        tap(store, "I want")
        tap(store, "to eat")
        tap(store, "Snacks")
        tap(store, "pretzels")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(sentence(store), "I want to eat pretzels")
    }

    @MainActor
    func testLeafWordOnACategoryBoardReturnsHome() throws {
        let store = try makeStore()
        tap(store, "Actions")
        tap(store, "jump")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(sentence(store), "jump")
    }

    @MainActor
    func testHomeWordSpeaksAndStaysHome() throws {
        let store = try makeStore()
        tap(store, "help")
        XCTAssertEqual(store.folderPath, [])
        XCTAssertEqual(sentence(store), "help")
    }

    @MainActor
    func testFoldersWithoutAFlagFollowTheProfileDefault() throws {
        let json = Self.doc.replacingOccurrences(of: #""folderBehavior": { "returnHomeAfterSelection": true }"#,
                                                 with: #""folderBehavior": { "returnHomeAfterSelection": true, "addFolderWordToBar": true }"#)
        let store = try makeStore(json)
        tap(store, "Learning")
        XCTAssertEqual(bar(store), ["Learning"], "an unflagged folder follows the profile default")
        tap(store, "Shapes")
        XCTAssertEqual(bar(store), ["Learning"], "an explicit false still wins over the profile default")
        store.goHome()
        store.clearStrip()
        tap(store, "Actions")
        XCTAssertEqual(bar(store), ["Actions"])
    }
}
