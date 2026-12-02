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

    private static func makeBundle(titleAbovePicture: Bool = false) throws -> URL {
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
            // First row mixes one-line and two-line titles (two-line on both iPhone and iPad).
            let firstRow = ["Eat", "Social Skills", "Topic 3", "Go", "Water Games", "Weekend Plans"]
            let name = i < 6 ? firstRow[i] : "Topic \(i + 1)"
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
                "messageBar": titleAbovePicture
                    ? ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false,
                       "style": "compactBlue", "textAboveImage": true]
                    : ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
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

    /// Share of picture-coloured pixels in `frame`, or of dark title ink when `dark`.
    private func colorfulShare(of frame: CGRect, in shot: XCUIScreenshot, window: CGRect, dark: Bool = false) -> Double {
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
            if dark {
                if max(r, g, b) < 110, max(r, g, b) - min(r, g, b) < 60 { colorful += 1 }
            } else if max(r, g, b) - min(r, g, b) > 80 {
                colorful += 1
            }
        }
        return Double(colorful) / Double(w * h)
    }

    private func slice(_ frame: CGRect, y from: CGFloat, to: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX + frame.width * 0.12, y: frame.minY + frame.height * from,
            width: frame.width * 0.76, height: frame.height * (to - from)
        )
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

    /// Issue #135: with the title above the picture (the built-in blue-bar look), the title
    /// must sit clear of the picture for one-line and two-line folder names.
    func testHomeFolderTitlesStayClearOfThePictureWhenTitleIsAbove() throws {
        let file = try Self.makeBundle(titleAbovePicture: true)
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = ["-KidMode", "-ImportBoard", file.path, "-GoHome"]
        app.launch()
        let first = app.descendants(matching: .any)["folder-home:0:0"]
        XCTAssertTrue(first.waitForExistence(timeout: 30), "home board did not open")
        Thread.sleep(forTimeInterval: 2)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "folder-titles-above-home"
        attachment.lifetime = .keepAlways
        add(attachment)
        let window = app.windows.firstMatch.frame
        var checked = 0
        for col in 0..<6 {
            let folder = app.descendants(matching: .any)["folder-home:0:\(col)"]
            guard folder.exists, window.intersects(folder.frame) else { continue }
            let f = folder.frame
            // Title band: below the tab, above where the picture well starts (~45% down).
            let band = slice(f, y: 0.20, to: 0.38)
            let well = slice(f, y: 0.62, to: 0.90)
            let inBand = colorfulShare(of: band, in: shot, window: window)
            let ink = colorfulShare(of: band, in: shot, window: window, dark: true)
            let wellShare = colorfulShare(of: well, in: shot, window: window)
            let wellInk = colorfulShare(of: well, in: shot, window: window, dark: true)
            print("FOLDER TITLE above col=\(col) bandPicture=\(inBand) bandInk=\(ink) wellPicture=\(wellShare) wellInk=\(wellInk)")
            XCTAssertLessThan(inBand, 0.01, "folder \(col): picture colour inside the title band")
            XCTAssertGreaterThan(ink, 0.01, "folder \(col): title ink missing")
            XCTAssertGreaterThan(wellShare, 0.12, "folder \(col): picture should fill its well")
            XCTAssertLessThan(wellInk, 0.01, "folder \(col): title ink inside the picture well")
            checked += 1
        }
        XCTAssertEqual(checked, 6, "first row of folders should be on screen")
        // A word button of the same size, for comparison in the screenshot.
        first.tap()
        let word = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).firstMatch
        if word.waitForExistence(timeout: 10) {
            Thread.sleep(forTimeInterval: 1)
            let wordShot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            wordShot.name = "word-buttons-topic"
            wordShot.lifetime = .keepAlways
            add(wordShot)
        }
        app.terminate()
    }
}
