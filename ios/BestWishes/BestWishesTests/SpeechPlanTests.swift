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
        XCTAssertEqual(plan, [.utterance("eye"), .recording(want), .utterance("pizza please")])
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
    /// announce a bare "I" as “capital I”. Speak the phonetic substitute "eye"
    /// instead; a full sentence that already contains I is left as written.
    func testLoneCapitalIIsSpokenAsEyeOnEveryPath() {
        XCTAssertEqual(SpeechPlayer.spokenText(for: "I"), "eye")
        XCTAssertEqual(SpeechPlayer.spokenText(for: "  I  "), "eye")
        XCTAssertEqual(SpeechPlayer.spokenText(for: "I want pizza"), "I want pizza")
        XCTAssertEqual(SpeechPlayer.spokenText(for: "I'm"), "I'm")
        XCTAssertEqual(SpeechPlayer.spokenText(for: "i"), "i", "lowercase i is not the pronoun tile")

        let utterance = SpeechPlayer.makeUtterance("I", settings: .default)
        XCTAssertEqual(utterance.speechString, "eye", "the synthesizer must receive eye, not a bare I")
        XCTAssertNil(
            utterance.attributedSpeechString.attribute(
                .accessibilitySpeechIPANotation,
                at: 0,
                effectiveRange: nil
            ),
            "Do not rely on IPA; many device voices ignore it and still say “capital I”"
        )

        let padded = SpeechPlayer.makeUtterance("  I  ", settings: .default)
        XCTAssertEqual(padded.speechString, "eye")

        let lone = SpeechPlayer.speechPlan([card("I")], spokenTexts: ["I"], deviceVoice: true)
        XCTAssertEqual(lone, [.utterance("eye")])

        let sentence = SpeechPlayer.speechPlan(
            [card("I"), card("want"), card("pizza")],
            spokenTexts: ["I", "want", "pizza"],
            deviceVoice: true
        )
        XCTAssertEqual(sentence, [.utterance("I want pizza")])
    }

    func testSentenceContainingIIsLeftAsWritten() {
        let utterance = SpeechPlayer.makeUtterance("I want pizza", settings: .default)
        XCTAssertEqual(utterance.speechString, "I want pizza")
    }

    func testTileTapAndStripSpeakSendEyeToTheSynthesizer() async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-pronoun-i-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cache = AssetCache(root: root)
        // A leftover or starter MP3 for I must not be used; it can already say “capital I”.
        let i = card("I", slug: "i")
        try? FileManager.default.createDirectory(at: cache.directory(for: "i"), withIntermediateDirectories: true)
        try? Data("not-real-audio".utf8).write(to: cache.audioURL(for: "i"))
        XCTAssertTrue(cache.hasAudio("i"))

        let player = SpeechPlayer()
        let api = APIClient(baseURL: APIClient.unreachableBaseURL)
        player.speak(card: i, spokenText: "I", cache: cache, api: api)
        XCTAssertEqual(player.lastUtteranceSpeechString, "eye")
        XCTAssertEqual(player.lastSpeechRoute, .deviceUtterance)
        XCTAssertFalse(cache.hasAudio("i"), "the cached I clip must be invalidated")

        player.speakSequence([i], spokenTexts: ["I"], cache: cache, api: api)
        // Allow the async strip task to record the utterance text.
        let deadline = Date().addingTimeInterval(1)
        while player.lastUtteranceSpeechString != "eye", Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(player.lastUtteranceSpeechString, "eye")
        XCTAssertEqual(player.lastSpeechRoute, .deviceUtterance)
    }
}
