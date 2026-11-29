import SwiftUI

/// Guided setup: press a switch, choose Auto or Step, then save. No pattern names.
struct SwitchScanSetupSheet: View {
    @Binding var settings: SwitchScanSettings
    var onClose: () -> Void
    @State private var step = 0
    @State private var listeningFor: String? = "select"
    @State private var heard = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                switch step {
                case 0:
                    Text("Press your switch now")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .accessibilityIdentifier("scanSetupTitle")
                    Text("Any switch or keyboard key works. If you cannot press one right now, you can use the Space bar.")
                        .font(.system(.body, design: .rounded))
                    if !heard.isEmpty {
                        Text("Heard: \(displayName(heard))")
                            .font(.system(.headline, design: .rounded).weight(.semibold))
                            .accessibilityIdentifier("scanSetupHeard")
                    }
                    Button("Use the Space bar") {
                        settings.selectKey = "space"
                        heard = "space"
                        step = 1
                        listeningFor = "next"
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scanSetupUseSpace")
                    if !heard.isEmpty {
                        Button("Next") {
                            settings.selectKey = heard
                            step = 1
                            listeningFor = "next"
                            heard = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("scanSetupSelectNext")
                    }
                case 1:
                    Text("If you have a second switch, press it now")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .accessibilityIdentifier("scanSetupTitle")
                    Text("A second switch moves the highlight. If you have only one, the highlight can move by itself.")
                        .font(.system(.body, design: .rounded))
                    if !heard.isEmpty {
                        Text("Heard: \(displayName(heard))")
                            .font(.system(.headline, design: .rounded).weight(.semibold))
                            .accessibilityIdentifier("scanSetupHeard")
                    }
                    Button("I only have one") {
                        settings.nextKey = "return"
                        settings.mode = .auto
                        step = 2
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scanSetupOneSwitch")
                    Button("Use the Return key") {
                        settings.nextKey = "return"
                        step = 2
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("scanSetupUseReturn")
                    if !heard.isEmpty, heard != settings.selectKey {
                        Button("Next") {
                            settings.nextKey = heard
                            step = 2
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("scanSetupNextNext")
                    }
                default:
                    Text("How should the highlight move?")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .accessibilityIdentifier("scanSetupTitle")
                    Text("You can change this later in Settings.")
                        .font(.system(.body, design: .rounded))
                    Button("Moves by itself") {
                        settings.mode = .auto
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("scanSetupAuto")
                    Button("I press to move") {
                        settings.mode = .step
                        onClose()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("scanSetupStep")
                }
                Spacer()
                Button("Cancel", role: .cancel, action: onClose)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("scanSetupCancel")
            }
            .padding(20)
            .navigationTitle("Set up switches")
            .navigationBarTitleDisplayMode(.inline)
            .background(SwitchKeyCatcher(enabled: listeningFor != nil && step < 2) { key in
                heard = SwitchScanner.normalizedKey(key)
                return true
            }.frame(width: 0, height: 0))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("switchScanSetup")
    }

    private func displayName(_ key: String) -> String {
        switch SwitchScanner.normalizedKey(key) {
        case "space": return "Space"
        case "return": return "Return"
        case "tab": return "Tab"
        case "right": return "Right arrow"
        case "left": return "Left arrow"
        default: return key
        }
    }
}
