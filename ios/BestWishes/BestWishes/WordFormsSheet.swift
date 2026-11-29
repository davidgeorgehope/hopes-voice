import SwiftUI

/// Plurals, tenses, or a pronoun family. Preview speaks a form without adding it;
/// Use this adds the last one heard. Verbs are grouped Now / Before / Later.
struct WordFormsSheet: View {
    let word: String
    let rows: [WordForms.Row]
    var image: UIImage? = nil
    var remoteURL: URL? = nil
    var previewEnabled: Bool
    var onPreviewToggle: (Bool) -> Void
    var onHear: (String) -> Void
    let onPick: (String) -> Void
    @Environment(\.boardChrome) private var chrome
    @State private var lastHeard: String?

    var body: some View {
        VStack(spacing: 12) {
            Text("Forms of “\(word)”")
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.ink)
            Toggle("Preview", isOn: Binding(
                get: { previewEnabled },
                set: { onPreviewToggle($0) }
            ))
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .tint(Theme.coral)
            .accessibilityIdentifier("wordFormPreview")
            Text(previewEnabled ? "Tap a form to hear it. Then Use this to add it." : "Tap a form to add it.")
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 8) {
                            if let title = row.title {
                                Text(title)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Theme.muted)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            formGrid(row.forms)
                        }
                    }
                }
            }

            if previewEnabled {
                Button {
                    if let form = lastHeard { onPick(form) }
                } label: {
                    Text(lastHeard.map { "Use this: \($0)" } ?? "Use this")
                        .font(.system(.title3, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(lastHeard == nil ? Theme.muted : Theme.slate))
                }
                .disabled(lastHeard == nil)
                .buttonStyle(.plain)
                .accessibilityIdentifier("wordFormUseThis")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.cream)
    }

    private func formGrid(_ forms: [String]) -> some View {
        // Always three columns so a single form (went, will go) stays a card, not a banner.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(forms, id: \.self) { form in
                Button { pickOrHear(form) } label: {
                    VStack(spacing: 0) {
                        PecsImageView(image: image, remoteURL: remoteURL, placeholderSize: 22)
                            .frame(maxWidth: .infinity)
                            .frame(height: chrome.isCompact ? 56 : 88)
                        Text(form)
                            .font(.system(size: chrome.isCompact ? 20 : 24, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, minHeight: chrome.isCompact ? 40 : 52)
                            .foregroundStyle(Theme.cream)
                            .background(Theme.labelWell)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(lastHeard == form && previewEnabled ? Theme.coral : Theme.cardStroke, lineWidth: lastHeard == form && previewEnabled ? 4 : 3)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wordForm-\(form)")
            }
        }
    }

    private func pickOrHear(_ form: String) {
        if previewEnabled {
            lastHeard = form
            onHear(form)
        } else {
            onPick(form)
        }
    }
}
