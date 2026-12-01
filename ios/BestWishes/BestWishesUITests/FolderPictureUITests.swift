import XCTest
import UIKit

/// Issue #133: on iPhone, a folder title that wraps to two lines must not shrink the picture
/// to a tiny tile. Synthetic labels only ("Topic 1", "Eat") — no family data.
final class FolderPictureUITests: XCTestCase {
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

    private static func makeBundle() throws -> URL {
        let bundle = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hv-folder-pic-\(UUID().uuidString)", isDirectory: true)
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
        var homeCells: [[String: Any]] = []
        // Four occupied rows so the cells stretch like a real home board (a short
        // 2-row board caps cell height and hides the original bug).
        for i in 0..<24 {
            let id = "home:\(i / 6):\(i % 6)"
            let name = "Topic \(i + 1)"
            homeCells.append([
                "id": id, "row": i / 6, "col": i % 6,
                "type": "folder",
                "label": name,
                "target": "topic-1",
                "image": ["source": "generate", "prompt": name],
            ])
            try picture(id, hue: CGFloat(i) / 24)
        }
        var words: [[String: Any]] = []
        for c in 0..<6 {
            let id = "topic-1:0:\(c)"
            words.append([
                "id": id, "row": 0, "col": c, "type": "word", "label": "word \(c + 1)",
                "image": ["source": "generate", "prompt": "word"],
            ])
            try picture(id, hue: CGFloat(c) / 6)
        }
        let document: [String: Any] = [
            "format": "bestwishes.board/v1",
            "source": "synthetic-folder-picture-test",
            "profile": [
                "displayName": "Child 1", "homeBoard": "home", "grid": ["rows": 4, "cols": 6],
                "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                "messageBar": ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
                "folderBehavior": ["returnHomeAfterSelection": false],
                "colorScheme": "custom", "colors": [String: String](), "coreRow": [String](),
            ],
            "boards": [
                ["id": "home", "title": "Home", "rows": 4, "cols": 6, "cells": homeCells],
                ["id": "topic-1", "title": "Topic 1", "rows": 1, "cols": 6, "cells": words],
            ],
        ]
        let file = bundle.appendingPathComponent("folder-pictures.bestwishes.json")
        try JSONSerialization.data(withJSONObject: document).write(to: file)
        return file
    }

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

    func testHomeFolderPicturesFillTheCellOnATwoLineTitle() throws {
        let file = try Self.makeBundle()
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-KidMode", "-ImportBoard", file.path, "-GoHome"]
        app.launch()
        let first = app.descendants(matching: .any)["folder-home:0:0"]
        XCTAssertTrue(first.waitForExistence(timeout: 30), "home board did not open")
        Thread.sleep(forTimeInterval: 2)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "folder-pictures-home"
        attachment.lifetime = .keepAlways
        add(attachment)
        let window = app.windows.firstMatch.frame
        var twoLine: [Double] = []
        for col in 0..<6 {
            let folder = app.descendants(matching: .any)["folder-home:0:\(col)"]
            if folder.exists, window.intersects(folder.frame) {
                twoLine.append(colorfulShare(of: folder.frame, in: shot, window: window))
            }
        }
        XCTAssertEqual(twoLine.count, 6, "first row of two-line folders should be on screen")
        let folderShare = twoLine.min() ?? 0
        print("FOLDER PIC twoLine=\(twoLine)")
        // A ~20 pt tile in a phone cell scores ~0.02. A circular picture that fills
        // the well of a tabbed folder with a two-line title scores ~0.10 of the cell.
        XCTAssertGreaterThan(folderShare, 0.08, "two-line folder pictures should fill the picture well, not a tiny tile (min \(folderShare))")
        app.terminate()
    }
}
