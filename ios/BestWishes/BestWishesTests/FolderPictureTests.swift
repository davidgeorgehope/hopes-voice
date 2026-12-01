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
}
