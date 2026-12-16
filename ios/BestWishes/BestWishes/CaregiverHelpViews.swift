import SwiftUI

/// First-run checklist. Skippable, caregiver only, never blocks the child's board.
struct FirstRunChecklistSheet: View {
    @Bindable var help: CaregiverHelp
    var onOpenHelp: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("A few things to try")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .accessibilityIdentifier("firstRunTitle")
                    Text("You can skip this and use the board right away. Tick items as you go, or open Help for short steps.")
                        .font(.system(.body, design: .rounded))
                    ForEach(ChecklistItem.allCases) { item in
                        Button {
                            help.toggle(item)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: help.isComplete(item) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 28, weight: .semibold))
                                    .foregroundStyle(help.isComplete(item) ? Color.green : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(.headline, design: .rounded).weight(.heavy))
                                        .foregroundStyle(.primary)
                                    Text(item.detail)
                                        .font(.system(.subheadline, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("firstRunItem-\(item.rawValue)")
                        .accessibilityAddTraits(help.isComplete(item) ? [.isSelected] : [])
                    }
                    Button {
                        onOpenHelp()
                    } label: {
                        Text("Open Help")
                            .font(.system(.headline, design: .rounded).weight(.heavy))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("firstRunOpenHelp")
                    Button {
                        help.dismissForGood()
                    } label: {
                        Text(help.allItemsComplete ? "Done" : "Don't show this again")
                            .font(.system(.headline, design: .rounded).weight(.heavy))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("firstRunDismiss")
                    Button("Skip for now") {
                        help.skipForNow()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("firstRunSkip")
                }
                .padding(20)
            }
            .navigationTitle("Getting started")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("firstRunChecklist")
        .interactiveDismissDisabled(false)
    }
}

/// Offline Help. Same steps as docs/getting-started.md.
struct CaregiverHelpSheet: View {
    var onClose: () -> Void = {}
    /// The board background behind the sheet; a dark board gets a dark Help sheet (#201).
    var boardBackgroundHex: String = "000000"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Short steps for the most common jobs. You can also read this guide on the web, even before you install the app.")
                        .font(.system(.body, design: .rounded))
                    ForEach(HelpTopics.all) { topic in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                Image(systemName: topic.symbol)
                                    .font(.system(size: 28, weight: .semibold))
                                    .frame(width: 44, height: 44)
                                    .foregroundStyle(Theme.cream)
                                    .background(Theme.coral, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Text(topic.title)
                                    .font(.system(.title3, design: .rounded).weight(.heavy))
                            }
                            ForEach(Array(topic.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(index + 1).")
                                        .font(.system(.body, design: .rounded).weight(.heavy))
                                    Text(step)
                                        .font(.system(.body, design: .rounded))
                                }
                            }
                            Text(topic.caption)
                                .font(.system(.footnote, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("helpTopic-\(topic.id)")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Support")
                            .font(.system(.title3, design: .rounded).weight(.heavy))
                        Text("Questions? See the support page. Sending feedback from the app will be added later.")
                            .font(.system(.body, design: .rounded))
                        Link("Open the support page", destination: CaregiverHelp.supportURL)
                            .accessibilityIdentifier("helpSupportLink")
                        Link("Getting started on the web", destination: CaregiverHelp.gettingStartedURL)
                            .accessibilityIdentifier("helpGettingStartedLink")
                    }
                }
                .padding(20)
            }
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onClose)
                        .accessibilityIdentifier("helpDone")
                }
            }
        }
        .sheetFollowsBoard(boardBackgroundHex)
        .presentationBackground(Theme.boardIsDark(boardBackgroundHex) ? Theme.sheetDark : Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caregiverHelp")
    }
}

/// One-time tip in caregiver mode.
struct CaregiverHintBanner: View {
    let hint: HelpHint
    var onDismiss: () -> Void
    var onDontShow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hint.text)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.cream)
            HStack {
                Button("OK", action: onDismiss)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .accessibilityIdentifier("hintOK")
                Spacer()
                Button("Don't show again", action: onDontShow)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .accessibilityIdentifier("hintDontShow")
            }
            .foregroundStyle(Theme.cream)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.slate)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("caregiverHint")
    }
}
