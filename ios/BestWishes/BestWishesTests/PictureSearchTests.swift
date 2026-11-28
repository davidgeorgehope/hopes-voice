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
}
