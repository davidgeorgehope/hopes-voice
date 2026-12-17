import UIKit
import XCTest

/// The board must turn right way up when the device is held upside down (#204).
final class OrientationSupportTests: XCTestCase {
    private static let upsideDown = "UIInterfaceOrientationPortraitUpsideDown"
    private static let allFour = [
        "UIInterfaceOrientationPortrait",
        "UIInterfaceOrientationPortraitUpsideDown",
        "UIInterfaceOrientationLandscapeLeft",
        "UIInterfaceOrientationLandscapeRight",
    ]

    private func projectFile() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BestWishes.xcodeproj/project.pbxproj")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Every value of a generated-Info.plist orientation setting in the project file.
    private func orientationSettings(named key: String, in project: String) -> [[String]] {
        let pattern = NSRegularExpression.escapedPattern(for: key) + #" = "([^"]*)";"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(project.startIndex..., in: project)
        return regex.matches(in: project, range: range).compactMap { match in
            Range(match.range(at: 1), in: project).map { project[$0].split(separator: " ").map(String.init) }
        }
    }

    func testIPhoneSupportsUpsideDownPortraitInEveryConfiguration() throws {
        let project = try projectFile()
        let values = orientationSettings(named: "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone", in: project)
        XCTAssertGreaterThanOrEqual(values.count, 2, "expected the iPhone orientation list in Debug and Release")
        for list in values {
            XCTAssertTrue(list.contains(Self.upsideDown), "iPhone must allow upside-down portrait, got \(list)")
            for orientation in Self.allFour {
                XCTAssertTrue(list.contains(orientation), "iPhone lost \(orientation), got \(list)")
            }
        }
    }

    func testIPadKeepsUpsideDownPortrait() throws {
        let project = try projectFile()
        let values = orientationSettings(named: "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad", in: project)
        XCTAssertFalse(values.isEmpty)
        for list in values {
            XCTAssertTrue(list.contains(Self.upsideDown), "iPad must keep upside-down portrait, got \(list)")
        }
    }

    /// The running app's Info.plist must agree with the project file on this device.
    func testBuiltInfoPlistAllowsUpsideDownPortrait() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "~ipad" : "~iphone"
        let list = (info["UISupportedInterfaceOrientations" + idiom] as? [String])
            ?? (info["UISupportedInterfaceOrientations"] as? [String])
        guard let list else {
            throw XCTSkip("host app Info.plist has no orientation list")
        }
        XCTAssertTrue(list.contains(Self.upsideDown), "built app must allow upside-down portrait, got \(list)")
    }
}
