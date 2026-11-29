import SwiftUI

/// Large 4-digit pad for a caregiver PIN. Digits are hidden after they are entered.
struct CaregiverPINPad: View {
    @Bindable var mode: CaregiverMode
    var purpose: CaregiverPINChallenge
    var onFinished: (Bool) -> Void

    @State private var digits = ""
    @State private var confirmDigits: String?
    @State private var currentVerified = false
    @State private var forgotFailed = false
    @State private var isAskingDevice = false

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 20) {
                Text(title)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("pinPadTitle")
                Text(subtitle)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                dots
                if let message = statusMessage {
                    Text(message)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.coral)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("pinPadStatus")
                }
                keypad
                if purpose != .create {
                    Button(action: forgot) {
                        Text("Forgot PIN")
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .accessibilityIdentifier("pinForgot")
                    .disabled(isAskingDevice)
                }
            }
            .padding(24)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onFinished(false); mode.cancelPIN() }
                        .accessibilityIdentifier("pinCancel")
                }
            }
        }
        .interactiveDismissDisabled(isAskingDevice)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pinPad")
    }

    private var title: String {
        switch purpose {
        case .unlock: return "Enter caregiver PIN"
        case .create:
            return confirmDigits == nil ? "Choose a 4-digit PIN" : "Type the PIN again"
        case .change:
            if !currentVerified { return "Enter the current PIN" }
            return confirmDigits == nil ? "Choose a new PIN" : "Type the new PIN again"
        case .remove: return "Enter the current PIN to remove it"
        }
    }

    private var subtitle: String {
        if purpose == .unlock {
            return "A grown-up set this PIN so children cannot open settings by accident."
        }
        return "This PIN is only on this device. It is never backed up or shared."
    }

    private var statusMessage: String? {
        if forgotFailed {
            return "Could not confirm this device’s owner. Use the device passcode, or delete the app to remove the PIN."
        }
        if mode.forgotPINSucceeded {
            return "The PIN was removed."
        }
        switch mode.lastPINResult {
        case .wrong(let remaining):
            return remaining == 1 ? "Wrong PIN. 1 try left." : "Wrong PIN. \(remaining) tries left."
        case .lockedOut:
            return "Too many tries. Use Forgot PIN, which asks for this device’s passcode."
        case .ok, .none:
            if confirmDigits != nil, digits.count == CaregiverPIN.length, digits != confirmDigits {
                return "Those numbers do not match. Try again."
            }
            return nil
        }
    }

    private var dots: some View {
        HStack(spacing: 16) {
            ForEach(0..<CaregiverPIN.length, id: \.self) { index in
                Circle()
                    .fill(index < digits.count ? Theme.ink : Color.clear)
                    .frame(width: 22, height: 22)
                    .overlay(Circle().stroke(Theme.ink, lineWidth: 3))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(digits.isEmpty ? "No digits entered" : "\(digits.count) of 4 digits entered")
        .accessibilityIdentifier("pinPadDots")
    }

    private var keypad: some View {
        let rows = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
            ["blank", "0", "delete"],
        ]
        return VStack(spacing: 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { key in
                        keyButton(key)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key == "blank" {
            Color.clear.frame(width: 76, height: 64)
                .accessibilityHidden(true)
        } else {
            Button {
                tap(key)
            } label: {
                Text(key == "delete" ? "⌫" : key)
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 76, height: 64)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Theme.cream)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Theme.ink.opacity(0.25), lineWidth: 2)
                            )
                    )
            }
            .disabled(mode.isPINLockedOut && purpose != .create)
            .accessibilityIdentifier(key == "delete" ? "pinDigit-delete" : "pinDigit-\(key)")
            .accessibilityLabel(key == "delete" ? "Delete" : key)
        }
    }

    private func tap(_ key: String) {
        forgotFailed = false
        if key == "delete" {
            if !digits.isEmpty { digits.removeLast() }
            return
        }
        guard digits.count < CaregiverPIN.length, key.allSatisfy(\.isNumber) else { return }
        digits.append(key)
        if digits.count == CaregiverPIN.length {
            submit()
        }
    }

    private func submit() {
        switch purpose {
        case .unlock, .remove:
            let result = mode.submitPIN(digits, for: purpose)
            if result == .ok { onFinished(true) }
            digits = ""
        case .create:
            confirmOrSet()
        case .change:
            if !currentVerified {
                let result = mode.submitPIN(digits, for: .change)
                digits = ""
                if result == .ok { currentVerified = true }
            } else {
                confirmOrSet()
            }
        }
    }

    private func confirmOrSet() {
        if confirmDigits == nil {
            confirmDigits = digits
            digits = ""
            return
        }
        if digits != confirmDigits {
            digits = ""
            confirmDigits = nil
            return
        }
        let result = mode.setPIN(digits)
        if result == .ok {
            mode.cancelPIN()
            onFinished(true)
        } else {
            digits = ""
            confirmDigits = nil
        }
    }

    private func forgot() {
        isAskingDevice = true
        forgotFailed = false
        Task { @MainActor in
            let ok = await mode.forgotPIN()
            isAskingDevice = false
            if ok {
                onFinished(true)
            } else {
                forgotFailed = true
            }
        }
    }
}
