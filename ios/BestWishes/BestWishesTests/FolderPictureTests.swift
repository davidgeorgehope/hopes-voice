import XCTest
import SwiftUI
import UIKit
@testable import BestWishes

/// Folder pictures must fill the picture well on a phone-sized cell, including when the
/// title wraps to two lines (issue #133). Word buttons already do this; folders must match.
@MainActor
final class FolderPictureTests: XCTestCase {
    func testTwoLineFolderPictureFillsAPhoneCell() {
        let size = CGSize(width: 62, height: 118)
        let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 402, columnCount: 6)
        let folderShot = render(
            FolderCell(
                folder: BoardFolder(id: "topic-1", name: "Topic 1", parentId: nil, memberSlugs: []),
                label: "Topic 1",
                image: Self.swatch
            )
            .environment(\.boardChrome, chrome)
            .environment(\.boardCellExpands, true),
            size: size
        )
        let wordShot = render(
            CardCell(
                card: Card(word: "help", slug: "help", imageURL: "", audioURL: ""),
                label: "help",
                image: Self.swatch,
                remoteURL: nil,
                revision: 0,
                highlighted: false
            )
            .environment(\.boardChrome, chrome)
            .environment(\.boardCellExpands, true),
            size: size
        )
        let folderShare = colorfulShare(of: folderShot)
        let wordShare = colorfulShare(of: wordShot)
        XCTAssertGreaterThan(wordShare, 0.12, "word button is the baseline (share \(wordShare))")
        XCTAssertGreaterThan(folderShare, 0.12, "two-line folder picture should fill the well, not sit as a ~20 pt tile (share \(folderShare))")
        XCTAssertGreaterThan(folderShare, wordShare * 0.6, "folder picture should be in the same range as a word button (\(folderShare) vs \(wordShare))")
    }

    func testOneLineFolderPictureStillFillsTheWell() {
        let size = CGSize(width: 62, height: 118)
        let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 402, columnCount: 6)
        let shot = render(
            FolderCell(
                folder: BoardFolder(id: "eat", name: "Eat", parentId: nil, memberSlugs: []),
                label: "Eat",
                image: Self.swatch
            )
            .environment(\.boardChrome, chrome)
            .environment(\.boardCellExpands, true),
            size: size
        )
        XCTAssertGreaterThan(colorfulShare(of: shot), 0.12, "one-line folder titles must keep a full-size picture")
    }

    func testFolderPictureOnAnIPadCellStaysLarge() {
        let size = CGSize(width: 160, height: 180)
        let chrome = BoardChrome.make(horizontalSizeClass: .regular, availableWidth: 1024, columnCount: 6)
        let shot = render(
            FolderCell(
                folder: BoardFolder(id: "topic-1", name: "Topic 1", parentId: nil, memberSlugs: []),
                label: "Topic 1",
                image: Self.swatch
            )
            .environment(\.boardChrome, chrome)
            .environment(\.boardCellExpands, true),
            size: size
        )
        XCTAssertGreaterThan(colorfulShare(of: shot), 0.15, "iPad folder pictures must stay large")
    }

    // MARK: - title never covers the picture (issue #135)

    private struct Case {
        let name: String
        let size: CGSize
        let chrome: BoardChrome
        let titles: [String]
    }

    private var cases: [Case] {
        [
            Case(
                name: "iPhone",
                size: CGSize(width: 62, height: 118),
                chrome: BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 402, columnCount: 6),
                titles: ["Topic 1", "Eat"]
            ),
            Case(
                name: "iPad",
                size: CGSize(width: 130, height: 150),
                chrome: BoardChrome.make(horizontalSizeClass: .regular, availableWidth: 834, columnCount: 6),
                titles: ["Social Skills", "Eat"]
            ),
        ]
    }

    private func display(wordAbove: Bool) -> ButtonDisplay {
        var value = ButtonDisplay.default
        value.wordAbovePicture = wordAbove
        return value
    }

    private func layout(for c: Case, wordAbove: Bool) -> FolderCellLayout {
        FolderCellLayout.make(
            size: c.size,
            titleSize: c.chrome.cellTitleSize,
            compact: c.chrome.isCompact,
            lineWidth: c.chrome.isCompact ? 3 : 5,
            showsPicture: true,
            showsWord: true,
            wordAbovePicture: wordAbove
        )
    }

    func testFolderTitleBandAndPictureWellNeverOverlap() {
        for c in cases {
            for wordAbove in [true, false] {
                let l = layout(for: c, wordAbove: wordAbove)
                XCTAssertFalse(l.labelFrame.intersects(l.pictureFrame), "\(c.name) wordAbove=\(wordAbove): title \(l.labelFrame) overlaps picture \(l.pictureFrame)")
                XCTAssertGreaterThanOrEqual(l.labelFrame.minY, l.topInset, "\(c.name): title must sit below the tab")
                XCTAssertGreaterThanOrEqual(l.pictureFrame.minY, l.topInset, "\(c.name): picture must sit below the tab")
                XCTAssertLessThanOrEqual(l.labelFrame.maxY, c.size.height + 0.5)
                XCTAssertLessThanOrEqual(l.pictureFrame.maxY, c.size.height + 0.5)
                // Two lines of the title fit without scaling below ~90 percent.
                let need = FolderCellLayout.twoLineLabelHeight(titleSize: c.chrome.cellTitleSize, compact: c.chrome.isCompact)
                XCTAssertGreaterThanOrEqual(l.labelFrame.height, need * 0.9, "\(c.name): a two-line title would be cropped (\(l.labelFrame.height) < \(need))")
            }
        }
    }

    func testFolderPictureSitsUnderTheTitleWhenWordIsAbove() {
        for c in cases {
            let above = layout(for: c, wordAbove: true)
            let below = layout(for: c, wordAbove: false)
            XCTAssertLessThanOrEqual(above.labelFrame.maxY, above.pictureFrame.minY + 0.01, "\(c.name): title above must end before the picture starts")
            XCTAssertLessThanOrEqual(below.pictureFrame.maxY, below.labelFrame.minY + 0.01, "\(c.name): title below must start after the picture ends")
            XCTAssertEqual(above.pictureFrame.height, below.pictureFrame.height, accuracy: 0.01, "\(c.name): the picture is the same size either way")
        }
    }

    func testRenderedFolderTitleDoesNotDrawOverThePicture() {
        for c in cases {
            for wordAbove in [true, false] {
                let l = layout(for: c, wordAbove: wordAbove)
                for title in c.titles {
                    let shot = render(
                        FolderCell(
                            folder: BoardFolder(id: "f", name: title, parentId: nil, memberSlugs: []),
                            label: title,
                            image: Self.swatch
                        )
                        .environment(\.boardChrome, c.chrome)
                        .environment(\.boardCellExpands, true)
                        .environment(\.buttonDisplay, display(wordAbove: wordAbove)),
                        size: c.size
                    )
                    // Inside the cell, away from the stroke and the rounded corners.
                    func band(_ r: CGRect) -> CGRect {
                        r.insetBy(dx: c.size.width * 0.12, dy: 0)
                    }
                    let label = band(l.labelFrame.insetBy(dx: 0, dy: 2))
                    let well = band(l.pictureFrame.insetBy(dx: 0, dy: 8))
                    let where_ = "\(c.name) \"\(title)\" wordAbove=\(wordAbove)"
                    XCTAssertLessThan(share(of: shot, in: label, size: c.size, dark: false), 0.01, "\(where_): picture colour inside the title band")
                    XCTAssertGreaterThan(share(of: shot, in: label, size: c.size, dark: true), 0.02, "\(where_): title ink missing from its band")
                    XCTAssertLessThan(share(of: shot, in: well, size: c.size, dark: true), 0.01, "\(where_): title ink inside the picture well")
                    XCTAssertGreaterThan(share(of: shot, in: well, size: c.size, dark: false), 0.12, "\(where_): picture should still fill its well")
                }
            }
        }
    }

    func testTwoLineFolderPictureStillFillsWhenWordIsAbove() {
        let size = CGSize(width: 62, height: 118)
        let chrome = BoardChrome.make(horizontalSizeClass: .compact, availableWidth: 402, columnCount: 6)
        let shot = render(
            FolderCell(
                folder: BoardFolder(id: "topic-1", name: "Topic 1", parentId: nil, memberSlugs: []),
                label: "Topic 1",
                image: Self.swatch
            )
            .environment(\.boardChrome, chrome)
            .environment(\.boardCellExpands, true)
            .environment(\.buttonDisplay, display(wordAbove: true)),
            size: size
        )
        let fill = colorfulShare(of: shot)
        print("FOLDER PIC wordAbove twoLine iPhone cell share=\(fill)")
        XCTAssertGreaterThan(fill, 0.08, "two-line folder picture should keep filling its well (share \(fill))")
    }

    // MARK: - helpers

    private static let swatch: UIImage = {
        let side: CGFloat = 320
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor(hue: 0.55, saturation: 0.9, brightness: 0.9, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 16, y: 16, width: side - 32, height: side - 32))
        }
    }()

    private func render(_ view: some View, size: CGSize) -> UIImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.uiImage else {
            XCTFail("could not render cell")
            return UIImage()
        }
        return image
    }

    /// Share of strongly colored pixels. A full-bleed picture scores high; a tiny tile in the
    /// middle of a white card scores near zero.
    private func colorfulShare(of image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = 64, h = 64
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var colorful = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if max(r, g, b) - min(r, g, b) > 80 { colorful += 1 }
        }
        return Double(colorful) / Double(w * h)
    }

    /// Share of pixels in `rect` (cell points) that are picture colour, or title ink if `dark`.
    private func share(of image: UIImage, in rect: CGRect, size: CGSize, dark: Bool) -> Double {
        guard let cg = image.cgImage, rect.width > 0, rect.height > 0 else { return 0 }
        let scale = CGFloat(cg.width) / size.width
        let crop = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
            .integral
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !crop.isEmpty, let part = cg.cropping(to: crop) else { return 0 }
        let w = 48, h = 48
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        var hits = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            if dark {
                if max(r, g, b) < 110, max(r, g, b) - min(r, g, b) < 60 { hits += 1 }
            } else if max(r, g, b) - min(r, g, b) > 80 {
                hits += 1
            }
        }
        return Double(hits) / Double(w * h)
    }
}
