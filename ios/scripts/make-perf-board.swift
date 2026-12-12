// Writes a synthetic family-sized board (39 folders x 16 words, a 512px picture each) for timing
// the app on a big board. The home page opens with one row of six everyday words, then the folders, like a real board (PERF_HOME_WORDS=0: folders only, the behavior gate board). No family data. usage: swift make-perf-board.swift OUT_DIR
import AppKit
import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let generated = out.appendingPathComponent("generated", isDirectory: true)
try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)

// PERF_SHAPE=typical: the size and shape of a real everyday board, from anonymous counts only (no family data):
// 50 boards, 924 buttons in all; home is 6 columns x 9 rows with 34 buttons (16 words then 18 folders); folders are 6 columns
// wide, median 18 buttons (4 rows), a few up to 44; about 340 pictures of roughly 1100 px and 0.4-0.6 MB each, the rest
// of the buttons without a picture file (as in the real board).
if ProcessInfo.processInfo.environment["PERF_SHAPE"] == "typical" {
    let cols = 6
    var rng = SystemRandomNumberGenerator()
    var seed: UInt64 = 0x9E3779B97F4A7C15
    func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
    _ = rng.next()
    let side = 1100
    func picture(_ id: String) throws {
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        for _ in 0..<1300 {
            let c = NSColor(hue: CGFloat(next()), saturation: 0.35 + 0.65 * CGFloat(next()), brightness: 0.55 + 0.45 * CGFloat(next()), alpha: 1)
                .usingColorSpace(.deviceRGB)!
            ctx.setFillColor(c.cgColor)
            let w = 20 + next() * 260, h = 20 + next() * 260
            ctx.fillEllipse(in: CGRect(x: 120 + next() * 700, y: 120 + next() * 700, width: w, height: h))
        }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try rep.representation(using: .png, properties: [:])!.write(to: generated.appendingPathComponent("\(id).png"))
    }
    var counts = [18, 6, 10, 12, 14, 16, 18, 18, 20, 22, 24, 26, 30, 44]
    var boardCounts: [Int] = []
    while boardCounts.count < 49 { boardCounts.append(counts[boardCounts.count % counts.count]) }
    counts = []
    let homeWordCount = 16, homeFolderCount = 18
    var picturesLeft = 340
    var homeCells: [[String: Any]] = []
    var boards: [[String: Any]] = []
    func cell(_ id: String, _ index: Int, _ label: String, folderTo target: String?) throws -> [String: Any] {
        var c: [String: Any] = ["id": id, "row": index / cols, "col": index % cols, "type": target == nil ? "word" : "folder", "label": label,
                                "image": ["source": "generate", "prompt": "x"]]
        if let target { c["target"] = target }
        if picturesLeft > 0 { try picture(id); picturesLeft -= 1 }
        return c
    }
    for w in 0..<homeWordCount { homeCells.append(try cell("home:\(w / cols):\(w % cols)", w, ["I", "want", "to", "go", "more", "eat", "help", "like", "see", "look", "play", "stop", "yes", "no", "please", "all done"][w], folderTo: nil)) }
    for f in 0..<homeFolderCount {
        let slot = homeWordCount + f
        homeCells.append(try cell("home:\(slot / cols):\(slot % cols)", slot, "Topic \(f + 1)", folderTo: "topic-\(f + 1)"))
    }
    for b in 0..<49 {
        let n = boardCounts[b]; let boardID = "topic-\(b + 1)"
        var cells: [[String: Any]] = []
        for c in 0..<n { cells.append(try cell("\(boardID):\(c / cols):\(c % cols)", c, "word \(b + 1)-\(c + 1)", folderTo: nil)) }
        boards.append(["id": boardID, "title": "Topic \(b + 1)", "rows": (n + cols - 1) / cols, "cols": cols, "cells": cells])
    }
    boards.insert(["id": "home", "title": "Home", "rows": 9, "cols": cols, "cells": homeCells], at: 0)
    let document: [String: Any] = [
        "format": "bestwishes.board/v1", "source": "synthetic-typical-board",
        "profile": ["displayName": "Child 1", "homeBoard": "home", "grid": ["rows": 4, "cols": cols],
                    "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                    "messageBar": ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
                    "folderBehavior": ["returnHomeAfterSelection": false],
                    "colorScheme": "custom", "colors": [String: String](), "coreRow": [String]()],
        "boards": boards]
    try JSONSerialization.data(withJSONObject: document).write(to: out.appendingPathComponent("perf.bestwishes.json"))
    print("wrote typical board \(out.path): \(boards.count) boards, \(boards.reduce(0) { $0 + ($1["cells"] as? [Any])?.count ?? 0 }) buttons")
    exit(0)
}
let side = 512
func picture(_ id: String, hue: CGFloat) throws {
    let space = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let color = NSColor(hue: hue, saturation: 0.9, brightness: 0.9, alpha: 1).usingColorSpace(.deviceRGB)!
    ctx.setFillColor(color.cgColor); ctx.fillEllipse(in: CGRect(x: 16, y: 16, width: side - 32, height: side - 32))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: generated.appendingPathComponent("\(id).png"))
}
let folders = 39, perFolder = 16, cols = 6
var homeCells: [[String: Any]] = []
var boards: [[String: Any]] = []
let homeWords = ProcessInfo.processInfo.environment["PERF_HOME_WORDS"] == "0" ? [] : ["I", "want", "to", "go", "more", "eat"]
for (w, label) in homeWords.enumerated() {
    let id = "home:\(w / cols):\(w % cols)"
    homeCells.append(["id": id, "row": w / cols, "col": w % cols, "type": "word", "label": label,
                      "image": ["source": "generate", "prompt": "word"]])
    try picture(id, hue: CGFloat(w) / CGFloat(homeWords.count))
}
for f in 0..<folders {
    let slot = f + homeWords.count
    let boardID = "topic-\(f + 1)", homeID = "home:\(slot / cols):\(slot % cols)"
    homeCells.append(["id": homeID, "row": slot / cols, "col": slot % cols, "type": "folder", "label": "Topic \(f + 1)",
                      "target": boardID, "image": ["source": "generate", "prompt": "topic"]])
    try picture(homeID, hue: CGFloat(f) / CGFloat(folders))
    var cells: [[String: Any]] = []
    for c in 0..<perFolder {
        let id = "\(boardID):\(c / cols):\(c % cols)"
        cells.append(["id": id, "row": c / cols, "col": c % cols, "type": "word", "label": "word \(f + 1)-\(c + 1)",
                      "image": ["source": "generate", "prompt": "word"]])
        try picture(id, hue: CGFloat(c) / CGFloat(perFolder))
    }
    boards.append(["id": boardID, "title": "Topic \(f + 1)", "rows": (perFolder + cols - 1) / cols, "cols": cols, "cells": cells])
}
boards.insert(["id": "home", "title": "Home", "rows": (folders + homeWords.count + cols - 1) / cols, "cols": cols, "cells": homeCells], at: 0)
let document: [String: Any] = [
    "format": "bestwishes.board/v1", "source": "synthetic-perf-board",
    "profile": ["displayName": "Child 1", "homeBoard": "home", "grid": ["rows": 4, "cols": cols],
                "voice": ["engine": "system", "voiceId": "com.apple.voice.compact.en-US.Samantha", "rate": 1.0, "pitch": 1.0],
                "messageBar": ["enabled": true, "speakOnTap": true, "speakOnBarTap": true, "clearAfterSpeak": false],
                "folderBehavior": ["returnHomeAfterSelection": false],
                "colorScheme": "custom", "colors": [String: String](), "coreRow": [String]()],
    "boards": boards]
try JSONSerialization.data(withJSONObject: document).write(to: out.appendingPathComponent("perf.bestwishes.json"))
print("wrote \(out.path)")
