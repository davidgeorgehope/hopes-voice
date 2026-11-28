import SwiftUI

/// The square button preview for a photo. Pinch to zoom and drag to frame; it starts centred,
/// so a caregiver who is happy with the shot doesn't need to touch it.
struct PhotoCropWell: View {
    let image: UIImage
    @Binding var crop: PhotoCrop
    var backgroundHex: String
    var borderHex: String

    @State private var dragBase: CGSize?
    @State private var zoomBase: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            let rect = PhotoPrep.cropRect(imageSize: image.size, crop: crop)
            let scale = side / max(rect.width, 1)
            Image(uiImage: image)
                .resizable()
                .frame(width: image.size.width * scale, height: image.size.height * scale)
                .offset(
                    x: (image.size.width / 2 - rect.midX) * scale,
                    y: (image.size.height / 2 - rect.midY) * scale
                )
                .frame(width: side, height: side)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            let base = dragBase ?? crop.offset
                            if dragBase == nil { dragBase = crop.offset }
                            var next = crop
                            next.offset = CGSize(
                                width: base.width + value.translation.width / side,
                                height: base.height + value.translation.height / side
                            )
                            crop = PhotoPrep.clamped(next, imageSize: image.size)
                        }
                        .onEnded { _ in dragBase = nil }
                        .simultaneously(with:
                            MagnifyGesture()
                                .onChanged { value in
                                    let base = zoomBase ?? crop.zoom
                                    if zoomBase == nil { zoomBase = crop.zoom }
                                    var next = crop
                                    next.zoom = base * value.magnification
                                    crop = PhotoPrep.clamped(next, imageSize: image.size)
                                }
                                .onEnded { _ in zoomBase = nil }
                        )
                )
        }
        .aspectRatio(1, contentMode: .fit)
        .background(Color(hex: backgroundHex) ?? Theme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(hex: borderHex) ?? Theme.cardStroke, lineWidth: 4)
        )
        .accessibilityElement()
        .accessibilityLabel("Photo for the button")
        .accessibilityHint("Pinch to zoom, drag to move")
        .accessibilityIdentifier("editorPhotoCrop")
        .accessibilityAdjustableAction { direction in
            var next = crop
            next.zoom *= direction == .increment ? 1.25 : 0.8
            crop = PhotoPrep.clamped(next, imageSize: image.size)
        }
    }
}
