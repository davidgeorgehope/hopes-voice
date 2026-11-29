import XCTest
@testable import BestWishes

final class TypingSpeakTests: XCTestCase {
    private let off = TypingSpeak.Settings(letters: false, words: false, sentences: false, punctuation: false, bigKeys: true)
    private let defaults = TypingSpeak.Settings.default

    func testDefaultSpeaksTheSentenceWhenAPeriodIsTyped() {
        XCTAssertEqual(TypingSpeak.speech(before: "The cat sat", addition: ".", settings: defaults), "The cat sat.")
        XCTAssertNil(TypingSpeak.speech(before: "ca", addition: "t", settings: defaults))
        XCTAssertNil(TypingSpeak.speech(before: "cat", addition: " ", settings: defaults))
    }

    func testLettersSpeaksTheNewLetter() {
        let settings = TypingSpeak.Settings(letters: true, words: false, sentences: false, punctuation: false, bigKeys: true)
        XCTAssertEqual(TypingSpeak.speech(before: "ca", addition: "t", settings: settings), "t")
        XCTAssertNil(TypingSpeak.speech(before: "cat", addition: " ", settings: settings))
    }

    func testWordsSpeaksTheWordOnSpace() {
        let settings = TypingSpeak.Settings(letters: false, words: true, sentences: false, punctuation: false, bigKeys: true)
        XCTAssertEqual(TypingSpeak.speech(before: "the cat", addition: " ", settings: settings), "cat")
        XCTAssertNil(TypingSpeak.speech(before: "", addition: " ", settings: settings))
    }

    func testSentenceTakesPriorityOverTheWordOnAPeriod() {
        let settings = TypingSpeak.Settings(letters: false, words: true, sentences: true, punctuation: false, bigKeys: true)
        XCTAssertEqual(
            TypingSpeak.utterances(before: "The cat sat", addition: ".", settings: settings),
            ["The cat sat."]
        )
    }

    func testPunctuationSaysTheMarkName() {
        let settings = TypingSpeak.Settings(letters: false, words: false, sentences: false, punctuation: true, bigKeys: true)
        XCTAssertEqual(TypingSpeak.speech(before: "Hi", addition: ".", settings: settings), "period")
        XCTAssertEqual(TypingSpeak.speech(before: "Hi", addition: "?", settings: settings), "question mark")
        XCTAssertEqual(TypingSpeak.speech(before: "Hi", addition: "!", settings: settings), "exclamation mark")
        XCTAssertEqual(TypingSpeak.speech(before: "Hi", addition: ",", settings: settings), "comma")
    }

    func testPunctuationThenSentence() {
        let settings = TypingSpeak.Settings(letters: false, words: false, sentences: true, punctuation: true, bigKeys: true)
        XCTAssertEqual(
            TypingSpeak.speech(before: "The cat sat", addition: ".", settings: settings),
            "period. The cat sat."
        )
    }

    func testSecondSentenceStartsAfterTheLastEnder() {
        XCTAssertEqual(
            TypingSpeak.speech(before: "Hi. The cat sat", addition: ".", settings: defaults),
            "The cat sat."
        )
    }

    func testALonelyPeriodIsSilentForSentences() {
        XCTAssertNil(TypingSpeak.speech(before: "  ", addition: ".", settings: defaults))
        XCTAssertNil(TypingSpeak.speech(before: "", addition: ".", settings: defaults))
    }

    func testApostropheDoesNotFinishAWord() {
        let settings = TypingSpeak.Settings(letters: false, words: true, sentences: false, punctuation: false, bigKeys: true)
        XCTAssertNil(TypingSpeak.speech(before: "don", addition: "'", settings: settings))
        XCTAssertEqual(TypingSpeak.speech(before: "don't", addition: " ", settings: settings), "don't")
    }

    func testQuestionAndExclamationEndASentence() {
        XCTAssertEqual(TypingSpeak.speech(before: "Want juice", addition: "?", settings: defaults), "Want juice?")
        XCTAssertEqual(TypingSpeak.speech(before: "Yes", addition: "!", settings: defaults), "Yes!")
    }

    func testNothingIsSpokenWhenEverythingIsOff() {
        XCTAssertNil(TypingSpeak.speech(before: "The cat sat", addition: ".", settings: off))
        XCTAssertNil(TypingSpeak.speech(before: "c", addition: "a", settings: off))
    }

    func testPunctuationNameIsPlainLanguage() {
        XCTAssertEqual(TypingSpeak.punctuationName("."), "period")
        XCTAssertEqual(TypingSpeak.punctuationName("?"), "question mark")
        XCTAssertNil(TypingSpeak.punctuationName("a"))
    }
}
