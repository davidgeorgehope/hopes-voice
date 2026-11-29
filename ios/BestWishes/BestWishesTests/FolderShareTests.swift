import UIKit
import XCTest
@testable import BestWishes

/// Sharing one folder must use its own format, check every picture, and add the folder
/// without replacing the rest of the board.
@MainActor
final class FolderShareTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        roots.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func store() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-folder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        return CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
    }

    private func photo(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            color.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    private func seedFood(_ store: CardStore, family: Bool = true, appPicture: Bool = true, recording: Bool = true) {
        let apple = Card(word: "apple", slug: "apple", imageURL: "", audioURL: "")
        let juice = Card(word: "juice", slug: "juice", imageURL: "", audioURL: "")
        let snacks = BoardFolder(id: "snacks", name: "Snacks", parentId: "food", memberSlugs: ["juice"])
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["apple"])
        store.seedLocalBoard(cards: [apple, juice], folders: [food, snacks])
        store.setDisplayLabel("red apple", for: "apple")
        if family {
            XCTAssertTrue(store.cache.saveLocalImage(photo(.red), for: "apple"))
        }
        if appPicture {
            XCTAssertTrue(store.cache.writeImageData(photo(.blue).pngData()!, for: "juice", familyPhoto: false))
        }
        if recording {
            XCTAssertTrue(store.cache.writeRecordedVoice(RecordedVoice.silentWav(), for: "apple"))
        }
    }

    func testMakeShareIncludesNestedFolderCardsPicturesAndKinds() throws {
        let store = try store()
        seedFood(store)
        let share = try store.makeFolderShare(folderId: "food")
        XCTAssertEqual(share.format, FolderShare.format)
        XCTAssertEqual(share.folderName, "Food")
        XCTAssertEqual(Set(share.folders.map(\.id)), ["food", "snacks"])
        XCTAssertNil(share.folders.first?.parentId, "shared root has no parent in the file")
        XCTAssertEqual(Set(share.cards.map(\.slug)), ["apple", "juice"])
        XCTAssertEqual(share.labels["apple"], "red apple")
        XCTAssertEqual(share.pictureKinds["apple"], .familyPhoto)
        XCTAssertEqual(share.pictureKinds["juice"], .appPicture)
        XCTAssertEqual(share.pictureKinds["apple"]?.title, "Family photo")
        XCTAssertEqual(share.pictureKinds["juice"]?.title, "Made by the app")
        XCTAssertFalse(share.pictureSHA.isEmpty)
        XCTAssertTrue(share.recordingSHA.keys.contains("apple"))
        let preview = FolderShareIO.preview(share)
        XCTAssertEqual(preview.buttonCount, 2)
        XCTAssertEqual(preview.nestedFolderCount, 1)
        XCTAssertEqual(preview.familyPhotoCount, 1)
        XCTAssertEqual(preview.appPictureCount, 1)
        XCTAssertEqual(preview.recordingCount, 1)
        XCTAssertTrue(preview.summary.contains("2 buttons"))
        XCTAssertTrue(preview.summary.contains("family photo"))
        XCTAssertTrue(preview.summary.contains("made by the app"))
    }

    func testExcludingFamilyPhotosOmitsTheirBytesButKeepsTheKindLabel() throws {
        let store = try store()
        seedFood(store)
        let share = try store.makeFolderShare(folderId: "food", includeFamilyPhotos: false, includeAppPictures: true, includeRecordings: false)
        XCTAssertEqual(share.pictureKinds["apple"], .familyPhoto)
        XCTAssertNil(share.pictureSHA["apple"])
        XCTAssertNotNil(share.pictureSHA["juice"])
        XCTAssertTrue(share.recordingSHA.isEmpty)
    }

    func testDecodeRejectsABadPictureHash() throws {
        let store = try store()
        seedFood(store)
        var share = try store.makeFolderShare(folderId: "food")
        let data = try FolderShareIO.encode(share)
        let decoded = try FolderShareIO.decode(data)
        XCTAssertEqual(decoded.folderName, "Food")

        if let slug = share.pictureSHA.keys.first, let sha = share.pictureSHA[slug] {
            share.pictures[sha] = Data("not-the-picture".utf8)
        } else {
            return XCTFail("expected a picture hash to break")
        }
        XCTAssertThrowsError(try FolderShareIO.validate(share)) { error in
            guard let shareError = error as? FolderShareError else {
                return XCTFail("expected FolderShareError, got \(error)")
            }
            if case .pictureHashMismatch = shareError { return }
            XCTFail("expected picture hash mismatch, got \(shareError)")
        }
    }

    func testDecodeRejectsAFullBackupFile() throws {
        let backup = """
        {"format":"hopesvoice.backup/v1","createdAt":"2026-11-29T14:00:00Z","profiles":[]}
        """
        XCTAssertThrowsError(try FolderShareIO.decode(Data(backup.utf8))) { error in
            XCTAssertEqual(error as? FolderShareError, .notAFolderShare)
        }
    }

    func testImportIsAdditiveAndRemapsFolderIds() throws {
        let source = try store()
        seedFood(source)
        let share = try source.makeFolderShare(folderId: "food")

        let dest = try store()
        let existing = Card(word: "hello", slug: "hello", imageURL: "", audioURL: "")
        dest.seedLocalBoard(cards: [existing], folders: [BoardFolder(id: "home", name: "Home", memberSlugs: ["hello"])])
        XCTAssertTrue(dest.cache.saveLocalImage(photo(.green), for: "hello"))

        let newId = try dest.applyFolderShare(share)
        XCTAssertNotEqual(newId, "food")
        XCTAssertNil(dest.grouping.folder(id: "food"), "original ids must not land on the destination board")
        XCTAssertEqual(dest.grouping.folder(id: newId)?.name, "Food")
        XCTAssertEqual(dest.grouping.folder(id: newId)?.parentId, nil)
        XCTAssertTrue(dest.cards.contains(where: { $0.slug == "hello" }))
        XCTAssertTrue(dest.cards.contains(where: { $0.slug == "apple" }))
        XCTAssertTrue(dest.cards.contains(where: { $0.slug == "juice" }))
        XCTAssertTrue(dest.cache.isLocalImage("apple"))
        XCTAssertFalse(dest.cache.isLocalImage("juice"), "app pictures stay unmarked as family photos")
        XCTAssertTrue(dest.cache.isLocalImage("hello"), "existing family photo is left alone")
        XCTAssertTrue(dest.cache.hasRecordedVoice("apple"))
        XCTAssertEqual(dest.labelOverlays["apple"], "red apple")
        let nested = dest.grouping.folders.filter { $0.parentId == newId }
        XCTAssertEqual(nested.map(\.name), ["Snacks"])
    }

    func testImportingTwiceAddsASecondCopy() throws {
        let source = try store()
        seedFood(source)
        let share = try source.makeFolderShare(folderId: "food")
        let dest = try store()
        dest.seedLocalBoard(cards: [], folders: [])
        let first = try dest.applyFolderShare(share)
        let second = try dest.applyFolderShare(share)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(dest.grouping.folders.filter { $0.name == "Food" }.count, 2)
        XCTAssertEqual(dest.cards.filter { $0.slug == "apple" }.count, 1, "existing cards are linked, not duplicated")
    }

    func testDamagedFileLeavesTheBoardUnchanged() throws {
        let dest = try store()
        dest.seedLocalBoard(
            cards: [Card(word: "hello", slug: "hello", imageURL: "", audioURL: "")],
            folders: [BoardFolder(id: "home", name: "Home", memberSlugs: ["hello"])]
        )
        let beforeCards = dest.cards
        let beforeFolders = dest.grouping.folders
        XCTAssertThrowsError(try FolderShareIO.decode(Data("{\"format\":\"hopesvoice.folder/v1\"}".utf8)))
        XCTAssertEqual(dest.cards, beforeCards)
        XCTAssertEqual(dest.grouping.folders, beforeFolders)
    }

    func testFileNameUsesTheFolderName() {
        XCTAssertEqual(FolderShareIO.fileName(for: "Food"), "HopesVoice-Food.json")
        XCTAssertEqual(FolderShareIO.fileName(for: "Mom's snacks!"), "HopesVoice-Mom-s-snacks.json")
    }

    func testServerRefreshKeepsAnAddedFolder() throws {
        let source = try store()
        seedFood(source)
        let share = try source.makeFolderShare(folderId: "food")
        let dest = try store()
        dest.seedLocalBoard(
            cards: [Card(word: "hello", slug: "hello", imageURL: "", audioURL: "")],
            folders: [BoardFolder(id: "home", name: "Home", memberSlugs: ["hello"])]
        )
        let newId = try dest.applyFolderShare(share)
        dest.applyBoard(
            BoardResponse(
                items: [
                    BoardPayloadItem(kind: .folder, slug: "home", word: "Home", imageURL: ""),
                    BoardPayloadItem(kind: .word, slug: "hello", word: "hello", imageURL: "")
                ],
                folderId: nil,
                count: 2
            )
        )
        XCTAssertEqual(dest.grouping.folder(id: newId)?.name, "Food")
        XCTAssertTrue(dest.cards.contains(where: { $0.slug == "hello" }))
        XCTAssertTrue(dest.cards.contains(where: { $0.slug == "apple" }))
        let nested = dest.grouping.folders.filter { $0.parentId == newId }
        XCTAssertEqual(nested.map(\.name), ["Snacks"])
    }

    func testUnknownFolderThrows() throws {
        let store = try store()
        store.seedLocalBoard(cards: [], folders: [])
        XCTAssertThrowsError(try store.makeFolderShare(folderId: "missing")) { error in
            XCTAssertEqual(error as? FolderShareError, .folderNotFound)
        }
    }
}
