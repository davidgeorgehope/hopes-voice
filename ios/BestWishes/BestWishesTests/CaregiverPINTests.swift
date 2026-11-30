import XCTest
@testable import BestWishes

@MainActor
final class CaregiverPINTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var pinStore: MemoryPINStore!
    private var now: Date = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() {
        super.setUp()
        suiteName = "bw-pin-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        pinStore = MemoryPINStore()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        pinStore = nil
        super.tearDown()
    }

    private func makeMode(owner: DeviceOwnerUnlocking = StubDeviceOwnerUnlock(succeeds: true)) -> CaregiverMode {
        CaregiverMode(defaults: defaults, pinStore: pinStore, ownerUnlock: owner, now: { [unowned self] in self.now })
    }

    func testMissingKeysKeepTodaysKidChrome() {
        let mode = makeMode()
        XCTAssertFalse(mode.hasPIN)
        XCTAssertTrue(mode.kidShowsKeyboard)
        XCTAssertTrue(mode.kidShowsPhrases)
        XCTAssertFalse(mode.kidShowsHistorySearch)
        XCTAssertTrue(mode.kidShowsHome)
        XCTAssertTrue(mode.kidShowsSettingsAccess)
        XCTAssertEqual(mode.autoLockInterval, 0)
        XCTAssertTrue(mode.showsKeyboard)
        XCTAssertTrue(mode.showsPhrases)
        XCTAssertFalse(mode.showsHistory)
        XCTAssertFalse(mode.showsSearchChrome)
        XCTAssertTrue(mode.showsHomeButton)
        XCTAssertTrue(mode.showsEditLock)
        XCTAssertFalse(mode.showsSettingsButton)
        XCTAssertFalse(mode.showsAddChrome)
    }

    func testEverythingOffLeavesOnlyBoardAndBar() {
        let mode = makeMode()
        mode.kidShowsKeyboard = false
        mode.kidShowsPhrases = false
        mode.kidShowsHistorySearch = false
        mode.kidShowsHome = false
        mode.kidShowsSettingsAccess = false

        XCTAssertFalse(mode.showsKeyboard)
        XCTAssertFalse(mode.showsPhrases)
        XCTAssertFalse(mode.showsHistory)
        XCTAssertFalse(mode.showsSearchChrome)
        XCTAssertFalse(mode.showsHomeButton)
        XCTAssertFalse(mode.showsEditLock)
        XCTAssertFalse(mode.showsSettingsButton)
        XCTAssertFalse(mode.showsAddChrome)
        XCTAssertFalse(mode.showsProfileSwitcher)
        XCTAssertFalse(mode.showsVoiceChrome)
    }

    func testCaregiverStillSeesEveryToolWhenKidChromeIsOff() {
        let mode = makeMode()
        mode.kidShowsKeyboard = false
        mode.kidShowsPhrases = false
        mode.kidShowsHistorySearch = false
        mode.kidShowsHome = false
        mode.kidShowsSettingsAccess = false
        mode.unlock()

        XCTAssertTrue(mode.showsKeyboard)
        XCTAssertTrue(mode.showsPhrases)
        XCTAssertTrue(mode.showsHistory)
        XCTAssertTrue(mode.showsSearchChrome)
        XCTAssertTrue(mode.showsHomeButton)
        XCTAssertTrue(mode.showsEditLock)
        XCTAssertTrue(mode.showsSettingsButton)
        XCTAssertTrue(mode.showsAddChrome)
    }

    func testKidChromeRoundTripsThroughUserDefaults() {
        let mode = makeMode()
        mode.kidShowsKeyboard = false
        mode.kidShowsHistorySearch = true
        mode.autoLockMinutes = 5

        let reopened = makeMode()
        XCTAssertFalse(reopened.kidShowsKeyboard)
        XCTAssertTrue(reopened.kidShowsHistorySearch)
        XCTAssertEqual(reopened.autoLockMinutes, 5)
        XCTAssertEqual(reopened.autoLockInterval, 300)
    }

    func testSetAndVerifyPIN() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("1234"), .ok)
        XCTAssertTrue(mode.hasPIN)
        XCTAssertEqual(mode.verifyPIN("1234"), .ok)
        XCTAssertEqual(mode.verifyPIN("0000"), .wrong(remaining: 4))
        XCTAssertEqual(mode.verifyPIN("9999"), .wrong(remaining: 3))
        XCTAssertEqual(mode.verifyPIN("1234"), .ok, "a correct PIN resets the try count")
        XCTAssertEqual(mode.failedAttempts, 0)
    }

    func testInvalidPINIsRejected() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("12"), .wrong(remaining: 5))
        XCTAssertFalse(mode.hasPIN)
        XCTAssertEqual(mode.setPIN("abcd"), .wrong(remaining: 5))
        XCTAssertFalse(mode.hasPIN)
        XCTAssertTrue(CaregiverPIN.isValid("0000"))
        XCTAssertFalse(CaregiverPIN.isValid("000"))
        XCTAssertFalse(CaregiverPIN.isValid("00000"))
        XCTAssertFalse(CaregiverPIN.isValid("00a0"))
    }

    func testFiveWrongTriesLockThePIN() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("2468"), .ok)
        for leftover in [4, 3, 2, 1] {
            XCTAssertEqual(mode.verifyPIN("0000"), .wrong(remaining: leftover))
        }
        XCTAssertEqual(mode.verifyPIN("0000"), .lockedOut)
        XCTAssertEqual(mode.verifyPIN("2468"), .lockedOut, "the right PIN is ignored after too many tries")
        XCTAssertTrue(mode.isPINLockedOut)
    }

    func testPINPersistsInTheStore() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("1357"), .ok)
        let reopened = makeMode()
        XCTAssertTrue(reopened.hasPIN)
        XCTAssertEqual(reopened.verifyPIN("1357"), .ok)
        reopened.clearPIN()
        XCTAssertFalse(reopened.hasPIN)
        let empty = makeMode()
        XCTAssertFalse(empty.hasPIN)
    }

    func testRequestUnlockWithoutPINUnlocksAtOnce() {
        let mode = makeMode()
        XCTAssertEqual(mode.requestUnlock(enterEdit: true), .unlocked)
        XCTAssertTrue(mode.isCaregiver)
        XCTAssertTrue(mode.isEditing)
        XCTAssertNil(mode.pinChallenge)
    }

    func testRequestUnlockWithPINAsksFirst() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("1234"), .ok)
        XCTAssertEqual(mode.requestUnlock(enterEdit: true), .needsPIN)
        XCTAssertFalse(mode.isCaregiver)
        XCTAssertEqual(mode.pinChallenge, .unlock)

        XCTAssertEqual(mode.submitPIN("0000"), .wrong(remaining: 4))
        XCTAssertFalse(mode.isCaregiver)

        XCTAssertEqual(mode.submitPIN("1234"), .ok)
        XCTAssertTrue(mode.isCaregiver)
        XCTAssertTrue(mode.isEditing)
        XCTAssertNil(mode.pinChallenge)
    }

    func testForgotPINClearsItAndUnlocks() async {
        let mode = makeMode(owner: StubDeviceOwnerUnlock(succeeds: true))
        XCTAssertEqual(mode.setPIN("1234"), .ok)
        _ = mode.requestUnlock(enterEdit: true)
        let ok = await mode.forgotPIN()
        XCTAssertTrue(ok)
        XCTAssertFalse(mode.hasPIN)
        XCTAssertTrue(mode.isCaregiver)
        XCTAssertTrue(mode.isEditing)
        XCTAssertTrue(mode.forgotPINSucceeded)
    }

    func testForgotPINDoesNothingWhenDeviceOwnerRefuses() async {
        let mode = makeMode(owner: StubDeviceOwnerUnlock(succeeds: false))
        XCTAssertEqual(mode.setPIN("1234"), .ok)
        _ = mode.requestUnlock(enterEdit: false)
        let ok = await mode.forgotPIN()
        XCTAssertFalse(ok)
        XCTAssertTrue(mode.hasPIN)
        XCTAssertFalse(mode.isCaregiver)
    }

    func testAutoLockAfterIdle() {
        let mode = makeMode()
        mode.unlock()
        mode.autoLockInterval = 60
        mode.noteInteraction(at: now)
        XCTAssertFalse(mode.shouldAutoLock(at: now.addingTimeInterval(59)))
        XCTAssertTrue(mode.shouldAutoLock(at: now.addingTimeInterval(60)))
        mode.noteInteraction(at: now.addingTimeInterval(50))
        XCTAssertFalse(mode.shouldAutoLock(at: now.addingTimeInterval(100)))
        XCTAssertTrue(mode.shouldAutoLock(at: now.addingTimeInterval(110)))
    }

    func testAutoLockOffNeverFires() {
        let mode = makeMode()
        mode.unlock()
        mode.autoLockInterval = 0
        XCTAssertFalse(mode.shouldAutoLock(at: now.addingTimeInterval(10_000)))
    }

    func testAutoLockIgnoredInKidMode() {
        let mode = makeMode()
        mode.autoLockInterval = 1
        XCTAssertFalse(mode.shouldAutoLock(at: now.addingTimeInterval(10)))
    }

    func testLaunchArgsSetPINAndKidChromeThenUnlock() {
        let mode = makeMode()
        mode.applyLaunchArguments([
            "-SetCaregiverPIN", "9876",
            "-KidShowsKeyboard", "0",
            "-KidShowsHistorySearch", "1",
            "-AutoLockMinutes", "2",
            "-CaregiverMode",
        ])
        XCTAssertTrue(mode.hasPIN)
        XCTAssertEqual(mode.verifyPIN("9876"), .ok)
        XCTAssertFalse(mode.kidShowsKeyboard)
        XCTAssertTrue(mode.kidShowsHistorySearch)
        XCTAssertEqual(mode.autoLockMinutes, 2)
        XCTAssertTrue(mode.isCaregiver)
    }

    func testLaunchArgsResetLeftoverKidChrome() {
        let mode = makeMode()
        mode.kidShowsKeyboard = false
        mode.kidShowsSettingsAccess = false
        mode.autoLockMinutes = 5
        mode.applyLaunchArguments(["-KidMode"])
        XCTAssertTrue(mode.kidShowsKeyboard)
        XCTAssertTrue(mode.kidShowsSettingsAccess)
        XCTAssertEqual(mode.autoLockInterval, 0)
        XCTAssertFalse(mode.isCaregiver)
    }

    func testCaregiverModeLaunchArgStillBypassesPIN() {
        let mode = makeMode()
        mode.applyLaunchArguments(["-SetCaregiverPIN", "1234", "-CaregiverMode"])
        XCTAssertTrue(mode.isCaregiver)
        XCTAssertTrue(mode.hasPIN)
        XCTAssertEqual(mode.verifyPIN("1234"), .ok)
        XCTAssertNil(mode.pinChallenge)
    }

    func testHashIsSaltedSoTheSamePINLooksDifferent() {
        let a = CaregiverPIN.Record.make(pin: "1234")
        let b = CaregiverPIN.Record.make(pin: "1234")
        XCTAssertNotEqual(a.salt, b.salt)
        XCTAssertNotEqual(a.hash, b.hash)
        XCTAssertTrue(a.matches("1234"))
        XCTAssertTrue(b.matches("1234"))
        XCTAssertFalse(a.matches("1235"))
    }

    // MARK: Hold to edit (issue #122)

    func testEditButtonHoldIsThreeSecondsAndTitleHoldIsUnchanged() {
        XCTAssertEqual(CaregiverMode.editButtonHoldDuration, 3)
        XCTAssertEqual(CaregiverMode.unlockHoldDuration, 1.5)
    }

    func testCountdownShowsThreeTwoOneThenCompletes() {
        let start = Date(timeIntervalSince1970: 1_000)
        var countdown = HoldToEditCountdown()
        XCTAssertFalse(countdown.isHolding)
        XCTAssertEqual(countdown.secondsLeft(at: start), 0)

        countdown.begin(at: start)
        XCTAssertTrue(countdown.isHolding)
        XCTAssertEqual(countdown.secondsLeft(at: start), 3)
        XCTAssertEqual(countdown.progress(at: start), 0)
        XCTAssertEqual(countdown.secondsLeft(at: start.addingTimeInterval(0.4)), 3)
        XCTAssertEqual(countdown.secondsLeft(at: start.addingTimeInterval(1.2)), 2)
        XCTAssertEqual(countdown.secondsLeft(at: start.addingTimeInterval(2.5)), 1)
        XCTAssertEqual(countdown.progress(at: start.addingTimeInterval(1.5)), 0.5, accuracy: 0.0001)
        XCTAssertFalse(countdown.isComplete(at: start.addingTimeInterval(2.99)))
        XCTAssertTrue(countdown.isComplete(at: start.addingTimeInterval(3)))
        XCTAssertEqual(countdown.secondsLeft(at: start.addingTimeInterval(3)), 0)
        XCTAssertEqual(countdown.progress(at: start.addingTimeInterval(9)), 1)
    }

    func testQuickTapOrEarlyReleaseShowsHintAndFullHoldUnlocks() {
        let start = Date(timeIntervalSince1970: 1_000)
        var countdown = HoldToEditCountdown()

        countdown.begin(at: start)
        XCTAssertEqual(countdown.end(at: start.addingTimeInterval(0.08)), .showHint, "a quick tap explains how to edit")
        XCTAssertFalse(countdown.isHolding)

        countdown.begin(at: start)
        XCTAssertEqual(countdown.end(at: start.addingTimeInterval(2.2)), .showHint, "letting go at 1 still explains")

        countdown.begin(at: start)
        XCTAssertEqual(countdown.end(at: start.addingTimeInterval(3.1)), .unlock)

        XCTAssertEqual(countdown.end(at: start), .ignore, "a release with no hold does nothing")

        countdown.begin(at: start)
        countdown.cancel()
        XCTAssertEqual(countdown.end(at: start.addingTimeInterval(0.1)), .ignore, "after the hold unlocked, no hint")
    }

    func testHintMentionsThreeSecondsAndThePINWhenOneIsSet() {
        XCTAssertEqual(HoldToEditCountdown.hint(hasPIN: false), "Hold for 3 seconds to edit")
        XCTAssertEqual(HoldToEditCountdown.hint(hasPIN: true), "Hold Edit for 3 seconds, then enter the PIN")
    }

    func testFinishedHoldWithoutPINGoesStraightToEdit() {
        let mode = makeMode()
        mode.lock()
        XCTAssertEqual(mode.requestUnlock(enterEdit: true), .unlocked)
        XCTAssertTrue(mode.showsEditChrome)
        XCTAssertNil(mode.pinChallenge)
    }

    func testPINSetFromEditModeGatesTheNextHold() {
        let mode = makeMode()
        mode.unlockAndEdit()
        XCTAssertFalse(mode.hasPIN)
        XCTAssertEqual(mode.setPIN("2468"), .ok, "Edit mode can add an optional PIN")
        mode.lock()

        XCTAssertEqual(mode.requestUnlock(enterEdit: true), .needsPIN)
        XCTAssertEqual(mode.pinChallenge, .unlock)
        XCTAssertFalse(mode.isCaregiver)
        XCTAssertEqual(mode.submitPIN("1111"), .wrong(remaining: CaregiverPIN.maxAttempts - 1))
        XCTAssertFalse(mode.isCaregiver)
        XCTAssertEqual(mode.submitPIN("2468"), .ok)
        XCTAssertTrue(mode.showsEditChrome, "the right PIN after the hold opens Edit")
    }

    func testTurningPINOffFromEditModeRemovesTheGate() {
        let mode = makeMode()
        XCTAssertEqual(mode.setPIN("2468"), .ok)
        mode.unlockAndEdit()
        mode.beginPINChallenge(.remove)
        XCTAssertEqual(mode.submitPIN("2468", for: .remove), .ok)
        XCTAssertFalse(mode.hasPIN)
        mode.lock()
        XCTAssertEqual(mode.requestUnlock(enterEdit: true), .unlocked)
        XCTAssertTrue(mode.showsEditChrome)
    }
}
