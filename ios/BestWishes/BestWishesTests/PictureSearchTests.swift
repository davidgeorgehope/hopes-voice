import XCTest
@testable import BestWishes

final class PictureSearchTests: XCTestCase {
    private func card(_ word: String, image: Bool = true) -> Card {
        Card(word: word, slug: word.lowercased().replacingOccurrences(of: " ", with: "-"),
             imageURL: image ? "/assets/\(word)/image.png" : "", audioURL: "")
    }

    func testExactThenPrefixThenWordThenContains() {
        let cards = [card("ice cream"), card("cream"), card("creamy"), card("scream"), card("car")]
        XCTAssertEqual(PictureSearch.matches(cards, query: " Cream ").map(\.word), ["cream", "creamy", "ice cream", "scream"])
    }

    func testEmptyQueryListsEverythingAlphabetically() {
        let cards = [card("dog"), card("apple"), card("cat")]
        XCTAssertEqual(PictureSearch.matches(cards, query: "").map(\.word), ["apple", "cat", "dog"])
    }

    func testCardsWithoutPicturesAndDuplicatesAreLeftOut() {
        let cards = [card("dog"), card("dog"), card("dot", image: false)]
        XCTAssertEqual(PictureSearch.matches(cards, query: "do").map(\.word), ["dog"])
    }

    /// tests/shared/cases/editor-pictures.json (#167), the same data Android EditorPicturesTest checks.
    func testSharedEditorPictureCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/editor-pictures.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        XCTAssertEqual(PhotoCrop.maxZoom, CGFloat(shared["max_zoom"] as! Double))
        XCTAssertEqual(PhotoPrep.side, CGFloat(shared["side"] as! Double))
        let search = shared["search"] as! [[String: Any]]
        XCTAssertEqual(search.count, 3)
        for c in search {
            let cards = (c["words"] as! [String]).map { card($0) } + ((c["no_picture"] as? [String]) ?? []).map { card($0, image: false) }
            XCTAssertEqual(PictureSearch.matches(cards, query: c["query"] as! String).map(\.word), c["expect"] as! [String], c["id"] as! String)
        }
        let crop = shared["crop"] as! [[String: Any]]
        XCTAssertEqual(crop.count, 5)
        for c in crop {
            let photo = (c["photo"] as! [NSNumber]).map { CGFloat(truncating: $0) }
            let offset = (c["offset"] as! [NSNumber]).map { CGFloat(truncating: $0) }
            let r = PhotoPrep.cropRect(imageSize: CGSize(width: photo[0], height: photo[1]),
                                       crop: PhotoCrop(zoom: CGFloat(truncating: c["zoom"] as! NSNumber), offset: CGSize(width: offset[0], height: offset[1])))
            let expect = (c["expect"] as! [NSNumber]).map { CGFloat(truncating: $0) }
            let id = c["id"] as! String
            XCTAssertEqual(r.minX, expect[0], accuracy: 0.01, id)
            XCTAssertEqual(r.minY, expect[1], accuracy: 0.01, id)
            XCTAssertEqual(r.width, expect[2], accuracy: 0.01, id)
            XCTAssertEqual(r.width, r.height, id)
        }
    }
}
