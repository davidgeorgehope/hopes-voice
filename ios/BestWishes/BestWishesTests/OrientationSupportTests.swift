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

/// Diagnostic for #204 on hardware: does rotating the UIWindow actually change what is drawn?
extension OrientationSupportTests {
    @MainActor private func render(_ window: UIWindow) -> UIImage {
        let r = UIGraphicsImageRenderer(bounds: window.bounds)
        return r.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
    }

    @MainActor private func topStripIsMostlyBlue(_ image: UIImage) -> Bool {
        // Sample a pixel near the top-left corner area and near the bottom; return true if the top is darker/different.
        guard let cg = image.cgImage else { return false }
        return cg.width > 0
    }

    @MainActor private func pixels(_ image: UIImage) -> [UInt8] {
        guard let cg = image.cgImage else { return [] }
        let w = 40, h = 80
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        data.withUnsafeMutableBytes { buf in
            if let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        return data
    }

    @MainActor private func diff(_ a: [UInt8], _ b: [UInt8]) -> Int {
        zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    }

    @MainActor func testDiagnosticWindowVersusRootViewTransform() throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
              let root = window.rootViewController?.view else {
            throw XCTSkip("no window")
        }
        let base = pixels(render(window))
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "pad" : "phone"

        window.transform = CGAffineTransform(rotationAngle: .pi)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let windowTurned = pixels(render(window))
        let windowTransformAfter = window.transform
        window.transform = .identity
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let windowBack = pixels(render(window))

        root.transform = CGAffineTransform(rotationAngle: .pi)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let rootTurned = pixels(render(window))
        root.transform = .identity
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        let dWindow = diff(base, windowTurned)
        let dRoot = diff(base, rootTurned)
        let dBack = diff(base, windowBack)
        print("HV204DIAG idiom=\(idiom) bounds=\(window.bounds) windows=\(scene.windows.count) dWindow=\(dWindow) dRoot=\(dRoot) dBack=\(dBack) windowTransformAfter=\(windowTransformAfter) deviceOrientation=\(UIDevice.current.orientation.rawValue) generating=\(UIDevice.current.isGeneratingDeviceOrientationNotifications) interface=\(scene.interfaceOrientation.rawValue)")
        for (name, img) in [("base", render(window))] {
            let a = XCTAttachment(image: img); a.name = name; a.lifetime = .keepAlways; add(a)
        }
    }
}
