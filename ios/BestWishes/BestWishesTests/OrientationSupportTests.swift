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

    /// Upside-down portrait comes from the Info.plist alone, as in the apps that rotate
    /// correctly on the real foldable iPhone (#204). No app code may rotate windows or views,
    /// or restrict the orientations a view controller supports.
    func testNoCodeRotatesOrRestrictsOrientation() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BestWishes")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        XCTAssertFalse(files.isEmpty, "no app sources found at \(sources.path)")
        let banned = ["supportedInterfaceOrientations", "window.transform", ".transform = CGAffineTransform(rotationAngle"]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for needle in banned {
                XCTAssertFalse(text.contains(needle), "\(file.lastPathComponent) contains \(needle); orientation must be left to the Info.plist")
            }
        }
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: sources.appendingPathComponent("UpsideDownPortrait.swift").path),
            "the window-rotation workaround must stay removed"
        )
    }

    /// The unfolded inner screen of the foldable iPhone behaves like iPad, where
    /// UIRequiresFullScreen applies; the apps that rotate upside down there leave it off (#204).
    func testBuiltInfoPlistDoesNotRequireFullScreen() {
        let value = Bundle.main.infoDictionary?["UIRequiresFullScreen"]
        if let flag = value as? Bool {
            XCTAssertFalse(flag, "built app must not require full screen")
        } else if let number = value as? NSNumber {
            XCTAssertFalse(number.boolValue, "built app must not require full screen")
        }
    }

    func testProjectDoesNotRequireFullScreenInEveryConfiguration() throws {
        let project = try projectFile()
        let regex = try NSRegularExpression(pattern: #"INFOPLIST_KEY_UIRequiresFullScreen = (\w+);"#)
        let range = NSRange(project.startIndex..., in: project)
        let values = regex.matches(in: project, range: range).compactMap { match in
            Range(match.range(at: 1), in: project).map { String(project[$0]) }
        }
        for value in values {
            XCTAssertEqual(value, "NO", "UIRequiresFullScreen must be NO, got \(value)")
        }
    }

}
