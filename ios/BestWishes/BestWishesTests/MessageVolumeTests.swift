import XCTest
@testable import BestWishes

final class MessageVolumeTests: XCTestCase {
    func testSoftIsQuieterThanNormalAndLoudIsTheCap() {
        XCTAssertLessThan(MessageVolumeLevel.soft.output, MessageVolumeLevel.normal.output)
        XCTAssertLessThan(MessageVolumeLevel.normal.output, MessageVolumeLevel.loud.output)
        XCTAssertEqual(MessageVolumeLevel.loud.output, MessageVolumeLevel.hearingCap)
        XCTAssertEqual(MessageVolumeLevel.hearingCap, 1.0)
    }

    func testClampNeverExceedsTheHearingCap() {
        XCTAssertEqual(MessageVolumeLevel.clamped(1.5), 1.0)
        XCTAssertEqual(MessageVolumeLevel.clamped(-0.2), 0)
        XCTAssertEqual(MessageVolumeLevel.clamped(0.55), 0.55)
    }

    func testPlainLanguageNamesAndSymbols() {
        XCTAssertEqual(MessageVolumeLevel.soft.title, "Soft")
        XCTAssertEqual(MessageVolumeLevel.normal.title, "Normal")
        XCTAssertEqual(MessageVolumeLevel.loud.title, "Loud")
        XCTAssertEqual(MessageVolumeLevel.allCases.count, 3)
        XCTAssertTrue(MessageVolumeLevel.soft.symbol.contains("speaker"))
        XCTAssertTrue(MessageVolumeLevel.loud.symbol.contains("3"))
    }

    func testDefaultProfileHidesTheControl() {
        XCTAssertFalse(ProfileSettings.default.showsMessageVolume)
    }
}
