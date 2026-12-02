import AVFoundation
import XCTest
@testable import BestWishes

final class SpeechPlanTests: XCTestCase {
    private func card(_ word: String, slug: String? = nil) -> Card {
        Card(word: word, slug: slug ?? word.lowercased(), imageURL: "", audioURL: "")
    }

    func testTypedWordsBecomeOneSentence() {
        let cards = [card("", slug: "typed:i"), card("", slug: "typed:love"), card("", slug: "typed:dogs")]
        let plan = SpeechPlayer.speechPlan(cards, spokenTexts: ["I", "love", "dogs"])
        XCTAssertEqual(plan, [.utterance("I love dogs")])
    }

    func testRecordingsStaySeparateBetweenTypedText() {
        let want = card("want")
        let cards = [card("", slug: "typed:i"), want, card("", slug: "typed:pizza"), card("", slug: "typed:please")]
        let plan = SpeechPlayer.speechPlan(cards, spokenTexts: ["I", "want", "pizza", "please"])
        XCTAssertEqual(plan, [.utterance("I"), .recording(want), .utterance("pizza please")])
    }

    func testRewordedButtonUsesItsNewWords() {
        let juice = card("juice")
        let plan = SpeechPlayer.speechPlan([juice], spokenTexts: ["apple juice"])
        XCTAssertEqual(plan, [.utterance("apple juice")])
    }

    func testNoTextsMeansRecordings() {
        let a = card("go"), b = card("stop")
        XCTAssertEqual(SpeechPlayer.speechPlan([a, b], spokenTexts: nil), [.recording(a), .recording(b)])
    }

    func testDeviceVoiceSpeaksTheWholeBarAsOneSentence() {
        let cards = [card("I"), card("want"), card("", slug: "typed:pizza"), card("juice")]
        let plan = SpeechPlayer.speechPlan(cards, spokenTexts: ["I", "want", "pizza", "apple juice"], deviceVoice: true)
        XCTAssertEqual(plan, [.utterance("I want pizza apple juice")])
    }

    func testPlaybackSessionUsesPlaybackCategory() throws {
        try SpeechPlayer.configurePlaybackSession()
        XCTAssertEqual(SpeechPlayer.playbackCategory, .playback)
        XCTAssertEqual(AVAudioSession.sharedInstance().category, .playback)
    }

    func testUtteranceVolumeIsAudibleAtEveryMessageLevel() {
        for level in MessageVolumeLevel.allCases {
            let utterance = SpeechPlayer.makeUtterance("help", settings: .default, volume: level.output)
            XCTAssertGreaterThan(utterance.volume, 0, "\(level.title) must be audible")
            XCTAssertEqual(utterance.volume, MessageVolumeLevel.clamped(level.output))
        }
        let defaultUtterance = SpeechPlayer.makeUtterance("help", settings: .default)
        XCTAssertGreaterThan(defaultUtterance.volume, 0)
        XCTAssertEqual(defaultUtterance.volume, 1)
    }

    func testUnknownVoiceIdentifierStillBuildsAnAudibleUtterance() {
        let settings = BoardImportVoice(
            engine: "system",
            voiceId: "com.apple.voice.does-not-exist.silence",
            rate: 1.0,
            pitch: 1.0
        )
        let utterance = SpeechPlayer.makeUtterance("help", settings: settings, volume: 1)
        XCTAssertGreaterThan(utterance.volume, 0)
        XCTAssertFalse(utterance.speechString.isEmpty)
    }

    func testEmptyAudioPathIsNotTreatedAsARemoteURL() {
        let api = APIClient(baseURL: APIClient.unreachableBaseURL)
        XCTAssertNil(api.absoluteURL(for: ""))
        XCTAssertNil(api.absoluteURL(for: "   "))
        XCTAssertNotNil(api.absoluteURL(for: "/v1/cards/help/audio"))
    }

    /// A lone capital "I" is the pronoun, not a letter to be spelled. Device voices
    /// announce a bare "I" as “capital I” unless the utterance carries pronunciation.
    func testLoneCapitalIUsesPronounPronunciationNotLetterName() {
        let utterance = SpeechPlayer.makeUtterance("I", settings: .default)
        XCTAssertEqual(utterance.speechString, "I")
        let ipa = utterance.attributedSpeechString.attribute(
            .accessibilitySpeechIPANotation,
            at: 0,
            effectiveRange: nil
        ) as? String
        XCTAssertEqual(
            ipa,
            "ˈaɪ",
            "A lone I must carry IPA so the voice says the pronoun, not “capital I”"
        )

        let padded = SpeechPlayer.makeUtterance("  I  ", settings: .default)
        let paddedIPA = padded.attributedSpeechString.attribute(
            .accessibilitySpeechIPANotation,
            at: 0,
            effectiveRange: nil
        ) as? String
        XCTAssertEqual(paddedIPA, "ˈaɪ")
        XCTAssertEqual(padded.speechString, "I")
    }

    func testSentenceContainingIIsLeftAsWritten() {
        let utterance = SpeechPlayer.makeUtterance("I want pizza", settings: .default)
        XCTAssertEqual(utterance.speechString, "I want pizza")
        let ipa = utterance.attributedSpeechString.attribute(
            .accessibilitySpeechIPANotation,
            at: 0,
            effectiveRange: nil
        )
        XCTAssertNil(ipa, "A full sentence already reads I as the pronoun")
    }
}
