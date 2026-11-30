import SwiftUI
import UIKit

/// Pure state for the kid-mode "Hold to edit" button: when a hold started, how far along the
/// 3-2-1 countdown is, and whether letting go should unlock or explain how to unlock.
struct HoldToEditCountdown: Equatable {
    enum Release: Equatable {
        /// The hold lasted the full countdown.
        case unlock
        /// Let go early (a quick tap included): show the "Hold for 3 seconds" hint.
        case showHint
        /// No hold was in progress.
        case ignore
    }

    var duration: TimeInterval = CaregiverMode.editButtonHoldDuration
    private(set) var startedAt: Date?

    var isHolding: Bool { startedAt != nil }

    mutating func begin(at date: Date) {
        startedAt = date
    }

    mutating func cancel() {
        startedAt = nil
    }

    /// 0 at the start of a hold, 1 once the countdown has finished.
    func progress(at date: Date) -> Double {
        guard let startedAt, duration > 0 else { return 0 }
        return min(max(date.timeIntervalSince(startedAt) / duration, 0), 1)
    }

    /// Whole seconds left, shown as 3, 2, 1. Zero once the hold is complete or not holding.
    func secondsLeft(at date: Date) -> Int {
        guard let startedAt else { return 0 }
        let remaining = duration - date.timeIntervalSince(startedAt)
        guard remaining > 0 else { return 0 }
        return Int(remaining.rounded(.up))
    }

    func isComplete(at date: Date) -> Bool {
        guard let startedAt else { return false }
        return date.timeIntervalSince(startedAt) >= duration
    }

    /// Finger lifted (or the system ended the press). Clears the hold either way.
    mutating func end(at date: Date) -> Release {
        guard startedAt != nil else { return .ignore }
        defer { startedAt = nil }
        return isComplete(at: date) ? .unlock : .showHint
    }

    /// What a caregiver sees after a quick tap or an early release.
    static func hint(hasPIN: Bool) -> String {
        let seconds = Int(CaregiverMode.editButtonHoldDuration.rounded())
        return hasPIN
            ? "Hold Edit for \(seconds) seconds, then enter the PIN"
            : "Hold for \(seconds) seconds to edit"
    }
}

/// Kid-proof Edit control for the top toolbar.
/// In kid mode it reads "Hold to edit" and unlocks after a 3-second hold (with a 3-2-1
/// countdown ring) or a two-finger hold. A short tap only shows a hint, so a child who finds
/// the button cannot enter Edit by accident, and a grown-up learns what to do.
struct EditLockButton: View {
    @Bindable var mode: CaregiverMode
    var isCompact: Bool = false
    var onLock: () -> Void = {}
    var onRequestUnlock: (() -> Void)? = nil
    /// Called with a short explanation after a quick tap or early release.
    var onHint: ((String) -> Void)? = nil

    var body: some View {
        if mode.showsEditChrome {
            Button(action: onLock) {
                label(title: "Done", systemImage: "checkmark", emphasized: true)
            }
            .accessibilityLabel("Done editing")
            .accessibilityIdentifier("doneEditing")
        } else if mode.isCaregiver {
            Button(action: { mode.enterEdit() }) {
                label(title: "Edit", systemImage: "pencil", emphasized: false)
            }
            .accessibilityLabel("Edit board")
            .accessibilityIdentifier("editBoard")
        } else {
            kidProofControl
        }
    }

    @State private var countdown = HoldToEditCountdown()

    /// One finger: SwiftUI's own long-press, which commits the state change in the same
    /// SwiftUI transaction as the gesture, exactly like the title long-press. Two fingers: UIKit
    /// recognizer (SwiftUI has no multi-touch long press) that hops back onto the main actor.
    private var kidProofControl: some View {
        label(title: "Hold to edit", systemImage: "lock.fill", emphasized: false, faded: !countdown.isHolding)
            .overlay { countdownOverlay }
            .scaleEffect(countdown.isHolding ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: countdown.isHolding)
            .overlay {
                TwoFingerHoldRecognizer(duration: 1.0, onHold: unlock)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onLongPressGesture(
                minimumDuration: CaregiverMode.editButtonHoldDuration,
                maximumDistance: 24,
                perform: unlock,
                onPressingChanged: pressingChanged
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hold to edit")
            .accessibilityHint(HoldToEditCountdown.hint(hasPIN: mode.hasPIN))
            .accessibilityIdentifier("editLock")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Unlock editing", unlock)
    }

    /// Coral ring that fills over three seconds, with a big 3 → 2 → 1 in the middle.
    @ViewBuilder private var countdownOverlay: some View {
        if countdown.isHolding {
            TimelineView(.animation) { context in
                let progress = countdown.progress(at: context.date)
                let seconds = max(countdown.secondsLeft(at: context.date), 1)
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.slate)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .trim(from: 0, to: progress)
                        .stroke(Theme.coral, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    Text("\(seconds)")
                        .font(.system(size: isCompact ? 24 : 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.cream)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.easeOut(duration: 0.2), value: seconds)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Keep holding, \(seconds)")
                .accessibilityIdentifier("holdCountdown")
            }
            .allowsHitTesting(false)
        }
    }

    private func pressingChanged(_ pressing: Bool) {
        let now = Date()
        if pressing {
            countdown.begin(at: now)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }
        // When the hold finished, `unlock` has run (or is about to); never show the hint then.
        if countdown.end(at: now) == .showHint, !mode.isCaregiver {
            onHint?(HoldToEditCountdown.hint(hasPIN: mode.hasPIN))
        }
    }

    private func unlock() {
        countdown.cancel()
        if let onRequestUnlock {
            onRequestUnlock()
        } else {
            _ = mode.requestUnlock(enterEdit: true)
        }
        if mode.isCaregiver {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }

    private func label(
        title: String,
        systemImage: String,
        emphasized: Bool,
        faded: Bool = false
    ) -> some View {
        VStack(spacing: 1) {
            Image(systemName: systemImage)
                .font(.system(size: isCompact ? 14 : 16, weight: .bold))
            Text(title)
                .font(.system(size: isCompact ? 11 : 14, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        // Readable enough for a grown-up to see "Hold to edit", still quieter than the board.
        .foregroundStyle(Theme.cream.opacity(faded ? 0.62 : 1))
        .frame(minWidth: isCompact ? 56 : 64, maxWidth: isCompact ? 64 : 96, minHeight: isCompact ? 48 : 56)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(emphasized ? Theme.coral : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.cream.opacity(faded ? 0.35 : 0.65), lineWidth: faded ? 1.5 : 3)
                )
        )
    }
}

/// Two-finger hold. SwiftUI has no multi-touch long press, so this is a UIKit recognizer.
/// It never intercepts the one-finger SwiftUI long press (it requires two touches) and it
/// changes state only through `onHold`, dispatched asynchronously onto the main queue so the
/// SwiftUI update is never made from inside UIKit's gesture delivery.
private struct TwoFingerHoldRecognizer: UIViewRepresentable {
    var duration: TimeInterval
    var onHold: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        let recognizer = UILongPressGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.fired(_:))
        )
        recognizer.numberOfTouchesRequired = 2
        recognizer.minimumPressDuration = duration
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onHold = onHold
    }

    func makeCoordinator() -> Coordinator { Coordinator(onHold: onHold) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onHold: () -> Void
        init(onHold: @escaping () -> Void) { self.onHold = onHold }

        @objc func fired(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            DispatchQueue.main.async { [weak self] in self?.onHold() }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
