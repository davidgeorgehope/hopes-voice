import UIKit

/// iOS ignores upside-down portrait for apps on iPhones without a Home button: UIViewController
/// drops UIInterfaceOrientationPortraitUpsideDown there, so the board stays upside down when the
/// phone is held with the camera at the bottom (#204). On iPhone, when the device is upside down
/// but the interface stays in portrait, turn the app's windows half a turn so the board reads
/// right way up. iPad rotates into upside-down portrait by itself and is left alone.
enum UpsideDownPortrait {
    /// Pure rule, also used by tests.
    static func shouldFlip(isPhone: Bool, device: UIDeviceOrientation, interface: UIInterfaceOrientation) -> Bool {
        isPhone && device == .portraitUpsideDown && interface == .portrait
    }

    @MainActor private static var flipped = false
    @MainActor private static var started = false

    @MainActor static func start() {
        guard !started, UIDevice.current.userInterfaceIdiom == .phone else { return }
        started = true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        let center = NotificationCenter.default
        center.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { update() }
        }
        center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { update() }
        }
        center.addObserver(forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { apply() }
        }
        update()
    }

    @MainActor private static func scenes() -> [UIWindowScene] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    }

    @MainActor static func update() {
        let device = UIDevice.current.orientation
        // Lying flat or unknown keeps whatever the last upright orientation decided.
        guard device.isPortrait || device.isLandscape else { return }
        let interface = scenes().first?.interfaceOrientation ?? .portrait
        let want = shouldFlip(isPhone: UIDevice.current.userInterfaceIdiom == .phone, device: device, interface: interface)
        if want != flipped {
            flipped = want
        }
        apply()
    }

    @MainActor private static func apply() {
        let transform = flipped ? CGAffineTransform(rotationAngle: .pi) : .identity
        for window in scenes().flatMap({ $0.windows }) where window.transform != transform {
            window.transform = transform
        }
    }
}
