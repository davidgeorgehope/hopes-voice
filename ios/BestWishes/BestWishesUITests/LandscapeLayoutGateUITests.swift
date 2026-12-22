import XCTest

/// Landscape layout gate: opens every folder of a board in landscape, saves a screenshot of each
/// and records where every board button sits. ios/scripts/landscape-layout-gate.py runs it on
/// each target simulator (iPhone 17, iPhone 16 Pro Max, iPad, iPhone Duo folded and unfolded)
/// and fails when a folder's buttons are off screen or a folder shows as an empty black screen.
/// Regression for #213: after PR #215, "I want" in landscape showed only its empty top rows.
/// Skipped unless HV_LANDSCAPE_GATE=1.
final class LandscapeLayoutGateUITests: XCTestCase {
    private var out: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HV_LANDSCAPE_GATE"] == "1", "landscape layout gate only")
        continueAfterFailure = true
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private func rect(_ r: CGRect) -> [String: Double] {
        ["x": Double(r.minX), "y": Double(r.minY), "w": Double(r.width), "h": Double(r.height)]
    }

    private func safeName(_ id: String) -> String {
        String(id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
    }

    private func writeJSON(_ object: Any, _ name: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        try? data.write(to: out.appendingPathComponent(name))
    }

    /// Folder ids to open: home plus every folder a cell links to.
    private func folderIDs(board path: String) -> [String] {
        guard let data = FileManager.default.contents(atPath: path),
              let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let boards = doc["boards"] as? [[String: Any]] else { return [] }
        let ids = Set(boards.compactMap { $0["id"] as? String })
        var targets: [String] = []
        for board in boards {
            for cell in board["cells"] as? [[String: Any]] ?? [] where (cell["type"] as? String) == "folder" {
                if let t = cell["target"] as? String, ids.contains(t), !targets.contains(t) { targets.append(t) }
            }
        }
        let home = ((doc["profile"] as? [String: Any])?["homeBoard"] as? String) ?? "home"
        return [home] + targets.filter { $0 != home }.sorted()
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication.hopesVoice()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// Waits until the board is showing and no picture import is still running.
    private func settle(_ app: XCUIApplication) {
        _ = app.scrollViews["boardScroll"].waitForExistence(timeout: 60)
        let importing = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Adding pictures'"))
        let deadline = Date().addingTimeInterval(240)
        while importing.count > 0 && Date() < deadline { pause(1) }
        pause(2)
    }

    private func record(_ app: XCUIApplication, folder: String, orientation: String) {
        let shot = XCUIScreen.main.screenshot()
        let base = "\(orientation)--\(safeName(folder))"
        try? shot.pngRepresentation.write(to: out.appendingPathComponent(base + ".png"))
        let window = app.windows.firstMatch.frame
        let scroll = app.scrollViews["boardScroll"]
        var cells: [[String: Any]] = []
        var frames: [String: CGRect] = [:]
        // One snapshot of the whole tree: walking elements one by one fails when the board
        // changes between queries ("No matches found for Element at index").
        if let root = try? app.snapshot() {
            var stack: [XCUIElementSnapshot] = [root]
            while let node = stack.popLast() {
                stack.append(contentsOf: node.children)
                let id = node.identifier
                guard id.hasPrefix("card-") || id.hasPrefix("folder-"), !node.frame.isEmpty else { continue }
                frames[id] = frames[id].map { $0.union(node.frame) } ?? node.frame
            }
        }
        for (id, f) in frames { cells.append(["id": id, "frame": rect(f)]) }
        let title = app.staticTexts["currentFolderName"]
        let dump: [String: Any] = [
            "folder": folder,
            "orientation": orientation,
            "title": title.exists ? title.label : "",
            "window": rect(window),
            "board": scroll.exists ? rect(scroll.frame) : NSNull(),
            "cells": cells,
            "screenshot": base + ".png",
            "screenshotPixels": ["w": Double(shot.image.size.width * shot.image.scale),
                                 "h": Double(shot.image.size.height * shot.image.scale)],
        ]
        writeJSON(dump, base + ".json")
    }

    func testEveryFolderInLandscapeAndPortrait() throws {
        let env = ProcessInfo.processInfo.environment
        let board = env["HV_GATE_BOARD"] ?? ""
        let outPath = env["HV_GATE_OUT"] ?? ""
        try XCTSkipUnless(board.hasPrefix("/") && FileManager.default.fileExists(atPath: board), "set HV_GATE_BOARD to an absolute bestwishes.json path")
        try XCTSkipUnless(!outPath.isEmpty, "set HV_GATE_OUT")
        out = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let folders = folderIDs(board: board)
        XCTAssertFalse(folders.isEmpty, "no folders found in \(board)")
        writeJSON(["folders": folders], "folders.json")

        // Fresh copy of the board, imported once.
        var app = launch(["-ClearImportedBoard"])
        pause(2)
        app.terminate()
        app = launch(["-KidMode", "-ImportBoard", board])
        settle(app)
        app.terminate()

        var orientations: [(String, UIDeviceOrientation)] = [("landscape", .landscapeLeft)]
        if env["HV_GATE_PORTRAIT"] == "1" { orientations.append(("portrait", .portrait)) }
        for (name, orientation) in orientations {
            for folder in folders {
                XCUIDevice.shared.orientation = orientation
                app = launch(["-KidMode", "-OpenFolder", folder])
                settle(app)
                XCUIDevice.shared.orientation = orientation
                pause(1.5)
                record(app, folder: folder, orientation: name)
                app.terminate()
            }
        }
        writeJSON(["done": true, "folders": folders.count], "done.json")
    }
}
