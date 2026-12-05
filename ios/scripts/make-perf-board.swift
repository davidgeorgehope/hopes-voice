// Writes a synthetic family-sized board (39 folders x 16 words, a 512px picture each) for timing
// the app on a big board. The home page opens with one row of six everyday words, then the folders, like a real board (PERF_HOME_WORDS=0: folders only, the behavior gate board). No family data. usage: swift make-perf-board.swift OUT_DIR
import AppKit
import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let generated = out.appendingPathComponent("generated", isDirectory: true)
try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)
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
