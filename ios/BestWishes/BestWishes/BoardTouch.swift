import SwiftUI

/// Pure rules for hold-to-select, select-on-release, and the extra-action gesture.
/// Kept off the view so the default tap path can stay as fast as it is today.
struct TouchSelectLogic: Equatable, Sendable {
    var holdSeconds: Double
    var selectOnRelease: Bool
    var extra: ExtraActionGesture

    init(holdSeconds: Double = 0, selectOnRelease: Bool = false, extra: ExtraActionGesture = .hold) {
        self.holdSeconds = max(0, holdSeconds)
        self.selectOnRelease = selectOnRelease
        self.extra = extra
    }

    init(settings: ProfileSettings) {
        self.init(
            holdSeconds: settings.resolvedHoldToSelectSeconds,
            selectOnRelease: settings.selectsOnRelease,
            extra: settings.resolvedExtraAction
        )
    }

    var usesCustomGesture: Bool {
        holdSeconds > 0 || selectOnRelease || extra == .doubleTap
    }

    /// Second tap within this window counts as a double-tap for word forms.
    static let doubleTapWindow: TimeInterval = 0.35

    func decisionOnHoldComplete(onTarget: Bool) -> TouchDecision {
        guard holdSeconds > 0, onTarget else { return .none }
        return .select
    }

    /// Finger lifted. `elapsed` is how long it had been down; `onTarget` means it is still
    /// over the button it should apply to (the one under the finger).
    func decisionOnRelease(elapsed: TimeInterval, onTarget: Bool, isSecondTap: Bool) -> TouchDecision {
        if isSecondTap, extra == .doubleTap, onTarget {
            return .extra
        }
        guard onTarget else { return .none }
        if holdSeconds > 0 {
            // Hold is the confirmation. Lifting early does not choose a button,
            // unless select-on-release is also on and the hold already completed
            // (that case is handled as .select when the hold timer fires).
            return .none
        }
        if selectOnRelease || extra == .doubleTap {
            return .select
        }
        return .none
    }
}

enum TouchDecision: Equatable, Sendable {
    case none
    case select
    case extra
}

/// Live finger tracking for one touch surface (a board page, the core row, or the try-it area).
@Observable
final class TouchSelectSession {
    var hoverID: String?
    var progress: Double = 0
    var frames: [String: CGRect] = [:]
    var lastSelectTime: Date?

    func reset() {
        hoverID = nil
        progress = 0
    }

    func target(at point: CGPoint) -> String? {
        // Later keys can overlap; prefer the smallest frame that contains the point
        // so a compact core-row cell wins over a larger empty region.
        let hits = frames.filter { $0.value.contains(point) }
        return hits.min(by: { $0.value.width * $0.value.height < $1.value.width * $1.value.height })?.key
    }

    func updateFrame(id: String, frame: CGRect) {
        frames[id] = frame
    }

    func removeFrame(id: String) {
        frames.removeValue(forKey: id)
        if hoverID == id {
            hoverID = nil
            progress = 0
        }
    }
}

private struct TouchSessionKey: EnvironmentKey {
    static let defaultValue: TouchSelectSession? = nil
}

extension EnvironmentValues {
    var touchSelectSession: TouchSelectSession? {
        get { self[TouchSessionKey.self] }
        set { self[TouchSessionKey.self] = newValue }
    }
}

/// Reports a button's frame and draws the hold-to-select fill.
struct TouchSelectTarget: ViewModifier {
    var id: String
    @Environment(\.touchSelectSession) private var session

    func body(content: Content) -> some View {
        content
            .background(alignment: .bottom) {
                if session?.hoverID == id, let progress = session?.progress, progress > 0 {
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle()
                                .fill(Theme.coral.opacity(0.35))
                                .frame(height: geo.size.height * progress)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("holdProgress-\(id)")
                }
            }
            .background {
                // Frames only matter to the hold-to-select gesture, which exists only while the session does.
                // Without it every button still measured itself and merged its frame on every board redraw.
                if session != nil {
                    GeometryReader { geo in
                        Color.clear
                            .preference(
                                key: TouchFramePreferenceKey.self,
                                value: [id: geo.frame(in: .named("boardTouch"))]
                            )
                    }
                }
            }
    }
}

private struct TouchFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func touchSelectTarget(_ id: String) -> some View {
        modifier(TouchSelectTarget(id: id))
    }
}

/// Attach to a board, core row, or try-it row. No-ops when custom touch is off, so
/// a plain tap stays on the existing, fast path.
struct TouchSelectSurface: ViewModifier {
    var logic: TouchSelectLogic
    var enabled: Bool
    var onSelect: (String) -> Void
    var onExtra: (String) -> Void

    @State private var session = TouchSelectSession()
    @State private var pressStarted: Date?
    @State private var holdTask: Task<Void, Never>?
    @State private var lastUp: (id: String, at: Date)?
    @State private var pendingSelect: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .environment(\.touchSelectSession, (enabled && logic.usesCustomGesture) ? session : nil)
            .coordinateSpace(name: "boardTouch")
            .onPreferenceChange(TouchFramePreferenceKey.self) { session.frames = $0 }
            .simultaneousGesture(drag, including: (enabled && logic.usesCustomGesture) ? .all : .subviews)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard enabled, logic.usesCustomGesture else { return }
                let id = session.target(at: value.location)
                if pressStarted == nil {
                    pressStarted = Date()
                    lastUp = nil
                    pendingSelect?.cancel()
                    pendingSelect = nil
                }
                if id != session.hoverID {
                    session.hoverID = id
                    session.progress = 0
                    holdTask?.cancel()
                    if let id, logic.holdSeconds > 0 {
                        startHold(on: id)
                    }
                }
            }
            .onEnded { value in
                guard enabled, logic.usesCustomGesture else { return }
                let id = session.target(at: value.location)
                let elapsed = pressStarted.map { Date().timeIntervalSince($0) } ?? 0
                let second: Bool
                if let id, let last = lastUp, last.id == id,
                   Date().timeIntervalSince(last.at) <= TouchSelectLogic.doubleTapWindow {
                    second = true
                } else {
                    second = false
                }
                holdTask?.cancel()
                holdTask = nil
                pressStarted = nil

                let decision = logic.decisionOnRelease(elapsed: elapsed, onTarget: id != nil, isSecondTap: second)
                session.progress = 0
                session.hoverID = nil

                if let id {
                    switch decision {
                    case .select:
                        if logic.extra == .doubleTap, !second {
                            scheduleSelect(id)
                        } else {
                            onSelect(id)
                        }
                    case .extra:
                        pendingSelect?.cancel()
                        pendingSelect = nil
                        onExtra(id)
                    case .none:
                        break
                    }
                    lastUp = (id, Date())
                } else {
                    lastUp = nil
                }
            }
    }

    private func startHold(on id: String) {
        let duration = logic.holdSeconds
        holdTask = Task { @MainActor in
            let steps = 24
            let slice = duration / Double(steps)
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: UInt64(max(slice, 0.01) * 1_000_000_000))
                if Task.isCancelled { return }
                session.progress = Double(step) / Double(steps)
            }
            if Task.isCancelled { return }
            if logic.decisionOnHoldComplete(onTarget: session.hoverID == id) == .select {
                session.progress = 0
                session.hoverID = nil
                pressStarted = nil
                onSelect(id)
            }
        }
    }

    private func scheduleSelect(_ id: String) {
        pendingSelect?.cancel()
        pendingSelect = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(TouchSelectLogic.doubleTapWindow * 1_000_000_000))
            if Task.isCancelled { return }
            onSelect(id)
        }
    }
}

extension View {
    func touchSelectSurface(
        logic: TouchSelectLogic,
        enabled: Bool,
        onSelect: @escaping (String) -> Void,
        onExtra: @escaping (String) -> Void = { _ in }
    ) -> some View {
        modifier(TouchSelectSurface(logic: logic, enabled: enabled, onSelect: onSelect, onExtra: onExtra))
    }
}

/// A single sample button in Settings so a caregiver can feel the new touch rules.
struct TouchTryIt: View {
    var logic: TouchSelectLogic
    @State private var message = "Try it here"
    @State private var flash = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("settingsTouchTryItStatus")
            Text("want")
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(flash ? Theme.coral : Theme.cardStroke, lineWidth: flash ? 4 : 2)
                )
                .touchSelectTarget("try-want")
                .onTapGesture {
                    guard !logic.usesCustomGesture else { return }
                    show("Selected")
                }
                .onLongPressGesture(minimumDuration: 0.45) {
                    guard !logic.usesCustomGesture, logic.extra == .hold else { return }
                    show("Word forms")
                }
                .accessibilityIdentifier("settingsTouchTryIt")
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Try it, want")
        }
        .padding(8)
        .touchSelectSurface(logic: logic, enabled: true, onSelect: { _ in show("Selected") }, onExtra: { _ in show("Word forms") })
    }

    private func show(_ text: String) {
        message = text
        flash = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            flash = false
        }
    }
}

extension View {
    /// Keeps the default, fast tap path when custom touch is off.
    @ViewBuilder
    func optionalTap(enabled: Bool, perform: @escaping () -> Void) -> some View {
        if enabled {
            self.onTapGesture(perform: perform)
        } else {
            self
        }
    }

    @ViewBuilder
    func optionalLongPress(enabled: Bool, perform: @escaping () -> Void) -> some View {
        if enabled {
            self.onLongPressGesture(minimumDuration: 0.45, perform: perform)
        } else {
            self
        }
    }
}
