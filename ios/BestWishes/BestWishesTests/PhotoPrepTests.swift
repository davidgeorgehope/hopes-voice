import XCTest
@testable import BestWishes

/// Camera and library photos become small, square, upright button pictures.
final class PhotoPrepTests: XCTestCase {
    private func landscape() -> UIImage { CameraAccess.mockPhoto() } // 1200 × 900, drawn, no people

    func testTheDefaultFrameIsTheCentredSquare() {
        let rect = PhotoPrep.cropRect(imageSize: CGSize(width: 1200, height: 900), crop: PhotoCrop())
        XCTAssertEqual(rect, CGRect(x: 150, y: 0, width: 900, height: 900))
    }

    func testZoomAndDragStayInsideThePhoto() {
        let size = CGSize(width: 1200, height: 900)
        let zoomed = PhotoPrep.cropRect(imageSize: size, crop: PhotoCrop(zoom: 2, offset: .zero))
        XCTAssertEqual(zoomed.width, 450, accuracy: 0.01)
        XCTAssertEqual(zoomed.midX, 600, accuracy: 0.01)
        // Dragging far right shows the left edge, but never past it.
        let dragged = PhotoPrep.cropRect(imageSize: size, crop: PhotoCrop(zoom: 1, offset: CGSize(width: 5, height: 5)))
        XCTAssertEqual(dragged.minX, 0, accuracy: 0.01)
        XCTAssertEqual(dragged.minY, 0, accuracy: 0.01)
        let tooFar = PhotoPrep.clamped(PhotoCrop(zoom: 40, offset: .zero), imageSize: size)
        XCTAssertEqual(tooFar.zoom, PhotoCrop.maxZoom)
        XCTAssertEqual(PhotoPrep.clamped(PhotoCrop(zoom: 0.2), imageSize: size).zoom, 1, "never smaller than filling the button")
    }

    func testTheSavedPictureIsASmallSquareJPEG() throws {
        let data = try XCTUnwrap(PhotoPrep.buttonPictureData(landscape(), crop: PhotoCrop()))
        XCTAssertEqual(Array(data.prefix(3)), [0xFF, 0xD8, 0xFF], "JPEG")
        XCTAssertLessThan(data.count, 150_000, "small enough to sync quickly")
        let image = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(image.size.width * image.scale, PhotoPrep.side)
        XCTAssertEqual(image.size.height * image.scale, PhotoPrep.side)
    }

    func testTheSquareShowsTheMiddleOfTheShot() throws {
        // The red ball sits in the middle of the mock photo; the centred square keeps it there.
        let square = PhotoPrep.square(landscape(), crop: PhotoCrop(), side: 64)
        let cg = try XCTUnwrap(square.cgImage)
        let pixel = try XCTUnwrap(rgb(cg, x: 40, y: 32))
        XCTAssertGreaterThan(pixel.r, 200)
        XCTAssertLessThan(pixel.g, 120)
    }

    func testABigSidewaysCameraShotIsShrunkAndStraightened() throws {
        let base = landscape()
        let cg = try XCTUnwrap(base.cgImage)
        let sideways = UIImage(cgImage: cg, scale: 1, orientation: .right) // how portrait shots arrive
        let taken = PhotoPrep.intake(sideways, maxSide: 600)
        XCTAssertEqual(taken.imageOrientation, .up)
        XCTAssertEqual(taken.size, CGSize(width: 450, height: 600), "portrait, long side capped")
    }

    func testTheButtonShowsWhatTheCameraGuideFramed() {
        // A landscape shot on a portrait phone: the preview fills the tall screen, so the guide
        // covers less than the photo's full height and the editor starts zoomed to match.
        let crop = CameraSheet.guideCrop(photo: CGSize(width: 1200, height: 900), view: CGSize(width: 375, height: 667))
        let fill = 667.0 / 900.0
        XCTAssertEqual(crop.zoom, 900 / (343 / fill), accuracy: 0.01)
        XCTAssertEqual(crop.offset, .zero, "the guide is centred")
        // On a wide iPad the guide is the photo's full height: no zoom.
        let wide = CameraSheet.guideCrop(photo: CGSize(width: 1200, height: 900), view: CGSize(width: 1366, height: 1024))
        XCTAssertGreaterThanOrEqual(wide.zoom, 1)
        XCTAssertLessThan(wide.zoom, 1.1)
    }

    private func rgb(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int)? {
        var bytes = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]))
    }
}
