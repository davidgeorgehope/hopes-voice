import UIKit

/// How a caregiver framed a photo in the square button: zoom (1 = the largest square that fits)
/// and how far the picture was dragged, in fractions of the visible square's side.
struct PhotoCrop: Equatable {
    var zoom: CGFloat = 1
    var offset: CGSize = .zero

    static let maxZoom: CGFloat = 4
}

/// Turns a camera or library photo into a small square button picture.
enum PhotoPrep {
    /// Button pictures are drawn at most about 250 pt wide, so 512 px is sharp on every screen.
    static let side: CGFloat = 512
    static let jpegQuality: CGFloat = 0.8

    /// A camera photo is 12 MP; the editor only needs enough for zooming in a little.
    /// Draws it upright, at most `maxSide` pixels on the long side.
    static func intake(_ image: UIImage, maxSide: CGFloat = 1600) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return image }
        let scale = min(1, maxSide / longest)
        if scale == 1, image.imageOrientation == .up, image.scale == 1 { return image }
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// The square (in image points) that the crop shows.
    static func cropRect(imageSize: CGSize, crop: PhotoCrop) -> CGRect {
        let crop = clamped(crop, imageSize: imageSize)
        let square = min(imageSize.width, imageSize.height) / crop.zoom
        let centerX = imageSize.width / 2 - crop.offset.width * square
        let centerY = imageSize.height / 2 - crop.offset.height * square
        return CGRect(x: centerX - square / 2, y: centerY - square / 2, width: square, height: square)
    }

    /// Keeps the zoom in range and the square inside the photo, so the button never shows an empty edge.
    static func clamped(_ crop: PhotoCrop, imageSize: CGSize) -> PhotoCrop {
        guard imageSize.width > 0, imageSize.height > 0 else { return PhotoCrop() }
        let zoom = min(max(crop.zoom, 1), PhotoCrop.maxZoom)
        let square = min(imageSize.width, imageSize.height) / zoom
        let maxX = (imageSize.width - square) / 2 / square
        let maxY = (imageSize.height - square) / 2 / square
        let x = min(max(crop.offset.width, -maxX), maxX)
        let y = min(max(crop.offset.height, -maxY), maxY)
        return PhotoCrop(zoom: zoom, offset: CGSize(width: x, height: y))
    }

    /// The framed square, upright, `side` pixels across.
    static func square(_ image: UIImage, crop: PhotoCrop, side: CGFloat = side) -> UIImage {
        let rect = cropRect(imageSize: image.size, crop: crop)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = side / rect.width
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            // UIImage.draw honours orientation, so camera photos come out upright.
            image.draw(in: CGRect(
                x: -rect.minX * scale,
                y: -rect.minY * scale,
                width: image.size.width * scale,
                height: image.size.height * scale
            ))
        }
    }

    /// What gets saved and synced: a square JPEG, usually 30–80 KB.
    static func buttonPictureData(_ image: UIImage, crop: PhotoCrop) -> Data? {
        square(image, crop: crop).jpegData(compressionQuality: jpegQuality)
    }
}
