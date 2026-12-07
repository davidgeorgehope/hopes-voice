import XCTest
@testable import BestWishes

@MainActor
final class CaregiverHelpTests: XCTestCase {
    private var suites: [String] = []

    override func tearDown() {
        suites.forEach { UserDefaults().removePersistentDomain(forName: $0) }
    }

    private func help() -> CaregiverHelp {
        let suite = "bw-help-\(UUID().uuidString)"
        suites.append(suite)
        return CaregiverHelp(defaults: UserDefaults(suiteName: suite)!)
    }

    func testChecklistStartsEmptyAndTicksPersist() {
        let suite = "bw-help-\(UUID().uuidString)"
        suites.append(suite)
        let defaults = UserDefaults(suiteName: suite)!
        let first = CaregiverHelp(defaults: defaults)
        XCTAssertFalse(first.checklistDismissed)
        XCTAssertFalse(first.isComplete(.addWord))
        first.toggle(.addWord)
        first.toggle(.addPicture)
        XCTAssertTrue(first.isComplete(.addWord))
        first.toggle(.addWord)
        XCTAssertFalse(first.isComplete(.addWord))
        first.mark(.addWord)
        first.dismissForGood()

        let second = CaregiverHelp(defaults: defaults)
        XCTAssertTrue(second.checklistDismissed)
        XCTAssertTrue(second.isComplete(.addWord))
        XCTAssertTrue(second.isComplete(.addPicture))
        XCTAssertFalse(second.allItemsComplete)
    }

    func testDismissForGoodStopsOfferingTheChecklist() {
        let suite = "bw-help-\(UUID().uuidString)"
        suites.append(suite)
        let defaults = UserDefaults(suiteName: suite)!
        let help = CaregiverHelp(defaults: defaults)
        help.offerChecklistIfNeeded(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertTrue(help.showingChecklist)
        help.skipForNow()
        XCTAssertFalse(help.showingChecklist)
        help.offerChecklistIfNeeded(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertFalse(help.showingChecklist, "Skip for now should not reopen in the same session")
        help.dismissForGood()
        let again = CaregiverHelp(defaults: defaults)
        again.offerChecklistIfNeeded(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertFalse(again.showingChecklist)
    }

    func testChecklistIsNeverOfferedInKidMode() {
        let help = help()
        help.offerChecklistIfNeeded(isCaregiver: false, isKidMode: true, force: true)
        XCTAssertFalse(help.showingChecklist)
        help.offerNextHint(isCaregiver: false, isKidMode: true, force: true)
        XCTAssertNil(help.activeHint)
    }

    func testHintsAreOfferedOnceAndCanBeSuppressed() {
        let help = help()
        help.offerNextHint(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertEqual(help.activeHint, .wordForms)
        help.suppressHint(.wordForms)
        help.offerNextHint(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertEqual(help.activeHint, .hideWord)
        help.dismissHint()
        help.offerNextHint(isCaregiver: true, isKidMode: false, force: true)
        XCTAssertEqual(help.activeHint, .shareFolder)
    }

    func testHelpTopicsCoverTheGettingStartedJobs() {
        let ids = HelpTopics.all.map(\.id)
        XCTAssertEqual(ids, ["unlock", "hide", "picture", "photo", "backup", "sync"])
        for topic in HelpTopics.all {
            XCTAssertEqual(topic.steps.count, 3, "\(topic.title) should have 3 short steps")
            XCTAssertFalse(topic.symbol.isEmpty)
        }
        XCTAssertNotNil(CaregiverHelp.supportURL)
        XCTAssertTrue(CaregiverHelp.gettingStartedURL.absoluteString.contains("getting-started.md"))
    }


    /// tests/shared/cases/kiosk-guidance.json (#170): the same shape Android's KioskGuidanceTest checks.
    func testGuidedAccessGuidanceMatchesSharedCases() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/shared/cases/kiosk-guidance.json")
        let shared = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let mine = shared["ios"] as! [String: Any]
        XCTAssertEqual(GuidedAccessGuidance.title, shared["title"] as? String)
        XCTAssertGreaterThanOrEqual(GuidedAccessGuidance.steps.count, shared["minSteps"] as! Int)
        XCTAssertTrue(GuidedAccessGuidance.intro.contains(mine["feature"] as! String))
        XCTAssertTrue(GuidedAccessGuidance.steps.last!.contains(mine["lastStepMentions"] as! String))
        for word in shared["forbidden"] as! [String] {
            XCTAssertFalse(([GuidedAccessGuidance.intro] + GuidedAccessGuidance.steps).contains { $0.localizedCaseInsensitiveContains(word) }, word)
        }
        XCTAssertEqual(mine["hasStartControl"] as? Bool, false, "an app cannot start Guided Access, so iOS shows steps only")
    }
}
