import XCTest
@testable import BestWishes

final class VoiceChoiceTests: XCTestCase {
    private func v(_ id: String, _ name: String, _ lang: String, _ q: VoiceChoice.Quality = .standard) -> VoiceChoice {
        VoiceChoice(id: id, name: name, language: lang, quality: q)
    }

    func testEnglishVoicesBestFirstThenUSThenName() {
        let all = [
            v("com.apple.voice.compact.en-US.Samantha", "Samantha", "en-US"),
            v("com.apple.voice.compact.fr-FR.Thomas", "Thomas", "fr-FR"),
            v("com.apple.voice.compact.en-GB.Daniel", "Daniel", "en-GB"),
            v("com.apple.voice.enhanced.en-GB.Serena", "Serena", "en-GB", .enhanced),
            v("com.apple.voice.premium.en-US.Ava", "Ava", "en-US", .premium),
            v("com.apple.speech.synthesis.voice.Bubbles", "Bubbles", "en-US"),
            v("com.apple.eloquence.en-US.Eddy", "Eddy", "en-US"),
            v("com.apple.voice.compact.en-US.Aaron", "Aaron", "en-US"),
        ]
        XCTAssertEqual(VoiceChoice.choices(from: all).map(\.name), ["Ava", "Serena", "Aaron", "Samantha", "Daniel"])
    }

    func testLabelsArePlain() {
        XCTAssertEqual(v("a", "Ava", "en-US", .premium).label, "Ava · US · Premium")
        XCTAssertEqual(v("b", "Daniel", "en-GB").label, "Daniel · UK")
        XCTAssertEqual(v("c", "Serena", "en-GB", .enhanced).label, "Serena · UK · Enhanced")
    }

    func testMissingSavedVoiceFallsBackToTheBestChoice() {
        let choices = [v("ava", "Ava", "en-US", .premium), v("sam", "Samantha", "en-US")]
        XCTAssertEqual(VoiceChoice.selection(saved: "sam", in: choices), "sam")
        XCTAssertEqual(VoiceChoice.selection(saved: "gone", in: choices), "ava")
    }

    func testOldSettingsWithoutTheButtonVoiceKeepRecordings() throws {
        let old = #"{"engine":"system","voiceId":"com.apple.voice.compact.en-US.Samantha","rate":1,"pitch":1}"#
        let voice = try JSONDecoder().decode(BoardImportVoice.self, from: Data(old.utf8))
        XCTAssertFalse(voice.speaksButtonsWithDevice, "existing boards keep their recorded voices")
    }

    func testDeviceHasAtLeastOneEnglishVoice() {
        XCTAssertFalse(VoiceChoice.installed.isEmpty)
    }
}
