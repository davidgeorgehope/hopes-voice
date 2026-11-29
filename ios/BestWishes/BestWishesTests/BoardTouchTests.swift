import XCTest
@testable import BestWishes

final class BoardTouchTests: XCTestCase {
    func testDefaultSettingsKeepTheFastTapPath() {
        let settings = ProfileSettings.default
        XCTAssertEqual(settings.resolvedHoldToSelectSeconds, 0)
        XCTAssertFalse(settings.selectsOnRelease)
        XCTAssertEqual(settings.resolvedExtraAction, .hold)
        XCTAssertFalse(settings.usesCustomTouch)
        XCTAssertFalse(TouchSelectLogic(settings: settings).usesCustomGesture)
    }

    func testOldSettingsFilesStayOnDefaultTouch() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(ProfileSettings.default)) as? [String: Any])
        json.removeValue(forKey: "holdToSelectSeconds")
        json.removeValue(forKey: "selectOnRelease")
        json.removeValue(forKey: "extraActionGesture")
        let old = try JSONDecoder().decode(ProfileSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.holdToSelectSeconds)
        XCTAssertNil(old.selectOnRelease)
        XCTAssertNil(old.extraActionGesture)
        XCTAssertFalse(old.usesCustomTouch)
    }

    func testHoldCompletesOnlyWhileTheFingerStaysOnTheButton() {
        let logic = TouchSelectLogic(holdSeconds: 0.5, selectOnRelease: false, extra: .hold)
        XCTAssertEqual(logic.decisionOnHoldComplete(onTarget: true), .select)
        XCTAssertEqual(logic.decisionOnHoldComplete(onTarget: false), .none)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.2, onTarget: true, isSecondTap: false), .none)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.6, onTarget: true, isSecondTap: false), .none)
    }

    func testSelectOnReleasePicksTheButtonUnderTheFinger() {
        let logic = TouchSelectLogic(holdSeconds: 0, selectOnRelease: true, extra: .hold)
        XCTAssertTrue(logic.usesCustomGesture)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.05, onTarget: true, isSecondTap: false), .select)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.05, onTarget: false, isSecondTap: false), .none)
    }

    func testHoldPlusReleaseStillRequiresTheHold() {
        let logic = TouchSelectLogic(holdSeconds: 0.5, selectOnRelease: true, extra: .hold)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.2, onTarget: true, isSecondTap: false), .none)
        XCTAssertEqual(logic.decisionOnHoldComplete(onTarget: true), .select)
    }

    func testDoubleTapOpensWordFormsAndSingleTapStillSelects() {
        let logic = TouchSelectLogic(holdSeconds: 0, selectOnRelease: false, extra: .doubleTap)
        XCTAssertTrue(logic.usesCustomGesture)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.05, onTarget: true, isSecondTap: false), .select)
        XCTAssertEqual(logic.decisionOnRelease(elapsed: 0.05, onTarget: true, isSecondTap: true), .extra)
    }

    func testSessionPrefersTheSmallestFrameUnderThePoint() {
        let session = TouchSelectSession()
        session.updateFrame(id: "big", frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        session.updateFrame(id: "small", frame: CGRect(x: 10, y: 10, width: 40, height: 40))
        XCTAssertEqual(session.target(at: CGPoint(x: 20, y: 20)), "small")
        XCTAssertEqual(session.target(at: CGPoint(x: 180, y: 180)), "big")
        XCTAssertNil(session.target(at: CGPoint(x: 400, y: 400)))
    }
}
