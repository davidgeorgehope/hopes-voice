import XCTest
import UIKit

/// Issue #114: a family-sized multi-folder import (600+ buttons, a picture for each in
/// `generated/`) must finish, and every button, inside subfolders too, must show its
/// picture, including after the app is relaunched. The bundle is synthetic: no family data.
final class LargeImportUITests: XCTestCase {
    private static let folders = 39
    private static let perFolder = 16

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-ClearImportedBoard"]
        app.launch()
        app.terminate()
    }

    /// Colored circles on white, one per cell, named `generated/<cell id>.png`.
    private static func makeBundle() throws -> URL {
        let bundle = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hv-large-import-\(UUID().uuidString)", isDirectory: true)
        let generated = bundle.appendingPathComponent("generated", isDirectory: true)
        try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)
        let side: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        func picture(_ id: String, hue: CGFloat) throws {
            let image = renderer.image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
                UIColor(hue: hue, saturation: 0.9, brightness: 0.9, alpha: 1).setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: 16, y: 16, width: side - 32, height: side - 32))
            }
            try image.pngData()!.write(to: generated.appendingPathComponent("\(id).png"))
        }
        let cols = 6
        var homeCells: [[String: Any]] = []
        var boards: [[String: Any]] = []
        for f in 0..<folders {
            let boardID = "topic-\(f + 1)"
            let homeID = "home:\(f / cols):\(f % cols)"
            homeCells.append([
                "id": homeID, "row": f / cols, "col": f % cols, "type": "folder",
                "label": "Topic \(f + 1)", "target": boardID,
                "image": ["source": "generate", "prompt": "topic"],
            ])
            try picture(homeID, hue: CGFloat(f) / CGFloat(folders))
            var cells: [[String: Any]] = []
            for c in 0..<perFolder {
                let id = "\(boardID):\(c / cols):\(c % cols)"
                cells.append([
                    "id": id, "row": c / cols, "col": c % cols, "type": "word",
                    "label": "word \(f + 1)-\(c + 1)",
                    "image": ["source": "generate", "prompt": "word"],
                ])
                try picture(id, hue: CGFloat(c) / CGFloat(perFolder))
            }
            boards.append(["id": boardID, "title": "Topic \(f + 1)", "rows": (perFolder + cols - 1) / cols, "cols": cols, "cells": cells])
        }
        boards.insert(["id": "home", "title": "Home", "rows": (folders + cols - 1) / cols, "cols": cols, "cells": homeCells], at: 0)
        let document: [String: Any] = [
            "format": "bestwishes.board/v1",
            "source": "synthetic-large-test",
            "profile": [
                "displayName": "Child 1", "homeBoard": "home", "grid": ["rows": 4, "cols": cols],
                "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                "messageBar": ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
                "folderBehavior": ["returnHomeAfterSelection": false],
                "colorScheme": "custom", "colors": [String: String](), "coreRow": [String](),
            ],
            "boards": boards,
        ]
        let file = bundle.appendingPathComponent("large.bestwishes.json")
        try JSONSerialization.data(withJSONObject: document).write(to: file)
        return file
    }

    /// Share of strongly colored pixels inside `frame` (points). A picture of a colored circle
    /// scores high; the empty-picture spinner and the label are gray or black and score ~0.
    private func colorfulShare(of frame: CGRect, in shot: XCUIScreenshot, window: CGRect) -> Double {
        guard let cg = shot.image.cgImage, window.width > 0 else { return 0 }
        let scale = CGFloat(cg.width) / window.width
        let crop = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
            .integral
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !crop.isEmpty, let part = cg.cropping(to: crop) else { return 0 }
        let w = 48, h = 48
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        var colorful = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if max(r, g, b) - min(r, g, b) > 80 { colorful += 1 }
        }
        return Double(colorful) / Double(w * h)
    }

    /// Every word button on the open board shows a picture.
    private func assertPictures(_ app: XCUIApplication, board: String, name: String) {
        let first = app.descendants(matching: .any)["card-\(board):0:0"]
        XCTAssertTrue(first.waitForExistence(timeout: 120), "\(name): \(board) did not open")
        // Thumbnails decode in the background; give them a moment to land.
        Thread.sleep(forTimeInterval: 2)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let window = app.windows.firstMatch.frame
        var checked = 0
        for c in 0..<Self.perFolder {
            let id = "card-\(board):\(c / 6):\(c % 6)"
            let card = app.descendants(matching: .any)[id]
            guard card.exists, window.contains(card.frame) else { continue }
            let share = colorfulShare(of: card.frame, in: shot, window: window)
            XCTAssertGreaterThan(share, 0.08, "\(name): \(id) shows no picture (colored share \(share))")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 6, "\(name): too few buttons on screen to check")
    }

    func testLargeImportShowsSubfolderPicturesAndKeepsThemAfterRelaunch() throws {
        let file = try Self.makeBundle()
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-KidMode", "-ImportBoard", file.path, "-OpenFolder", "topic-30"]
        app.launch()
        assertPictures(app, board: "topic-30", name: "large-import-topic-30")
        XCTAssertFalse(app.otherElements["importProgress"].exists, "progress banner clears when done")
        app.terminate()

        // Relaunch without the bundle: pictures come from the on-device cache (works offline).
        app.launchArguments = ["-KidMode", "-OpenFolder", "topic-39"]
        app.launch()
        assertPictures(app, board: "topic-39", name: "large-import-relaunch-topic-39")
        app.terminate()
    }
}
