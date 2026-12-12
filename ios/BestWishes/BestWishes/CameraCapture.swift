import AVFoundation
import Combine
import SwiftUI

/// Whether "Take photo" can be offered. `-MockCamera` swaps the camera for a drawn test
/// picture so simulators (which have no camera) can run the whole flow.
enum CameraAccess {
    static var isMocked: Bool { ProcessInfo.processInfo.arguments.contains("-MockCamera") }

    static var canTakePhotos: Bool {
        isMocked || AVCaptureDevice.default(for: .video) != nil
    }

    /// A made-up test picture: no people, nothing private. Landscape, so the square crop matters.
    static func mockPhoto() -> UIImage {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.62, green: 0.82, blue: 0.95, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.45, green: 0.72, blue: 0.38, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 640, width: 1200, height: 260))
            UIColor(red: 0.93, green: 0.30, blue: 0.24, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 420, y: 270, width: 360, height: 360))
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 500, y: 340, width: 90, height: 90))
        }
    }
}

/// Runs the device camera for `CameraSheet`.
final class CameraModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    enum State: Equatable { case starting, ready, denied, unavailable }

    let session = AVCaptureSession()
    @Published private(set) var state: State = .starting
    @Published private(set) var isFront = false

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "hopesvoice.camera")
    private var input: AVCaptureDeviceInput?
    private var onPhoto: ((UIImage) -> Void)?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.configure() } else { self.state = .denied }
                }
            }
        default:
            state = .denied
        }
    }

    func stop() {
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func flip() {
        isFront.toggle()
        configure()
    }

    func capture(_ done: @escaping (UIImage) -> Void) {
        onPhoto = done
        queue.async { [output] in
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    private func configure() {
        let position: AVCaptureDevice.Position = isFront ? .front : .back
        queue.async { [weak self] in
            guard let self else { return }
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
                ?? AVCaptureDevice.default(for: .video)
            guard let device, let input = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async { self.state = .unavailable }
                return
            }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            if let old = self.input { self.session.removeInput(old) }
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.input = input
            }
            if !self.session.outputs.contains(self.output), self.session.canAddOutput(self.output) {
                self.session.addOutput(self.output)
            }
            self.session.commitConfiguration()
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.state = .ready }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else { return }
        DispatchQueue.main.async {
            self.onPhoto?(image)
            self.onPhoto = nil
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        // layerClass above guarantees the layer type.
        // swiftlint:disable:next force_cast
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Full-screen camera with a square guide showing what the button will show.
/// One tap on the big button takes the photo and goes straight back to the editor.
struct CameraSheet: View {
    /// The photo, and the crop that matches the square guide, so the button shows what was framed.
    var onPhoto: (UIImage, PhotoCrop) -> Void
    var onCancel: () -> Void

    @StateObject private var camera = CameraModel()
    private let mocked = CameraAccess.isMocked
    @State private var mockImage = CameraAccess.mockPhoto()
    @State private var viewSize: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { proxy in
                let side = CameraSheet.guideSide(in: proxy.size)
                ZStack {
                    if mocked {
                        Image(uiImage: mockImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    } else {
                        CameraPreview(session: camera.session)
                    }
                    // Dim everything outside the square the button will use.
                    Rectangle()
                        .fill(Color.black.opacity(0.45))
                        .mask(
                            ZStack {
                                Rectangle()
                                RoundedRectangle(cornerRadius: 18).frame(width: side, height: side).blendMode(.destinationOut)
                            }
                            .compositingGroup()
                        )
                        .allowsHitTesting(false)
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color.white, lineWidth: 3)
                        .frame(width: side, height: side)
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewSize = $0 }
            .ignoresSafeArea()

            if camera.state == .denied || camera.state == .unavailable, !mocked {
                Text(camera.state == .denied
                     ? "Camera access is off. Turn it on in Settings › Hope's Voice."
                     : "No camera on this device.")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(24)
            }

            VStack {
                HStack {
                    Button("Cancel", action: onCancel)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                        .accessibilityIdentifier("cameraCancel")
                    Spacer()
                    if !mocked {
                        Button {
                            camera.flip()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(12)
                                .background(Circle().fill(Color.black.opacity(0.5)))
                        }
                        .accessibilityLabel("Switch camera")
                        .accessibilityIdentifier("cameraFlip")
                    }
                }
                .padding(20)
                Spacer()
                Button(action: shoot) {
                    ZStack {
                        Circle().fill(Color.white).frame(width: 74, height: 74)
                        Circle().stroke(Color.white, lineWidth: 4).frame(width: 88, height: 88)
                    }
                }
                .accessibilityLabel("Take photo")
                .accessibilityIdentifier("cameraShutter")
                .disabled(!mocked && camera.state != .ready)
                .padding(.bottom, 28)
            }
        }
        .onAppear { if !mocked { camera.start() } }
        .onDisappear { camera.stop() }
    }

    private func shoot() {
        if mocked {
            onPhoto(mockImage, CameraSheet.guideCrop(photo: mockImage.size, view: viewSize))
        } else {
            let view = viewSize
            camera.capture { image in
                onPhoto(image, CameraSheet.guideCrop(photo: image.size, view: view))
            }
        }
    }

    static func guideSide(in view: CGSize) -> CGFloat {
        max(min(view.width, view.height) - 32, 1)
    }

    /// The preview fills the screen (aspect fill), so the guide square covers this part of the photo.
    static func guideCrop(photo: CGSize, view: CGSize) -> PhotoCrop {
        guard photo.width > 0, photo.height > 0, view.width > 0, view.height > 0 else { return PhotoCrop() }
        let fill = max(view.width / photo.width, view.height / photo.height)
        let guideInPhoto = guideSide(in: view) / fill
        return PhotoPrep.clamped(PhotoCrop(zoom: min(photo.width, photo.height) / guideInPhoto), imageSize: photo)
    }
}
