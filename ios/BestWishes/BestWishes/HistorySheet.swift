import SwiftUI

/// Spoken messages, grouped by day. Caregiver only. Tap a row to put it back on the
/// message bar and say it; plus saves it as a phrase or adds missing words to the board.
struct HistorySheet: View {
    let store: CardStore
    let onClose: () -> Void

    @State private var confirmClear = false
    @State private var savedPhraseID: UUID?

    /// History is painted in the light board tan; on a dark board it turns dark so it does not flash light (#201).
    private var darkBoard: Bool { Theme.boardIsDark(store.settings.backgroundHex) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.messageHistory.isEmpty {
                        Text("Nothing has been spoken yet. Messages appear here when someone uses Speak on the message bar.")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(darkBoard ? Theme.cream.opacity(0.75) : Theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.top, 24)
                            .frame(maxWidth: .infinity)
                    } else {
                        ForEach(Array(MessageHistory.grouped(store.messageHistory).enumerated()), id: \.element.group) { _, section in
                            sectionView(section.group, items: section.items)
                        }
                    }
                }
                .padding(16)
            }
            .background(darkBoard ? Theme.sheetDark : Theme.board)
            .environment(\.colorScheme, darkBoard ? .dark : .light)
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !store.messageHistory.isEmpty {
                        Button("Clear", role: .destructive) { confirmClear = true }
                            .accessibilityIdentifier("historyClear")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onClose)
                        .accessibilityIdentifier("historyClose")
                }
            }
            .alert("Clear all history?", isPresented: $confirmClear) {
                Button("Clear all", role: .destructive) { store.clearMessageHistory() }
                    .accessibilityIdentifier("historyClearConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the list of spoken messages on this profile. Phrases and buttons already saved stay.")
            }
        }
    }

    private func sectionView(_ group: MessageHistory.Group, items: [MessageHistoryItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(group.title)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(darkBoard ? Theme.cream.opacity(0.75) : Theme.muted)
                .accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                row(item, group: group)
            }
        }
    }

    private func row(_ item: MessageHistoryItem, group: MessageHistory.Group) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                store.replayHistory(item, speak: true)
                onClose()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    pictures(for: item)
                    Text(item.displayText)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Text(timeText(item.spokenAt, group: group))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.cardStroke, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Say \(item.displayText)")
            .accessibilityIdentifier("historyItem-\(item.id.uuidString)")

            Menu {
                Button(savedPhraseID == item.id ? "Saved as a phrase" : "Save as a phrase") {
                    if store.saveQuickPhrase(item.displayText) { savedPhraseID = item.id }
                }
                .disabled(item.displayText.isEmpty)
                Button("Add missing words to the board") {
                    Task { await store.addMissingHistoryWords(item) }
                }
            } label: {
                Image(systemName: savedPhraseID == item.id ? "checkmark.circle.fill" : "plus")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.cream)
                    .frame(width: 64, height: 64)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.slate))
            }
            .accessibilityLabel("Save \(item.displayText)")
            .accessibilityIdentifier("historySave-\(item.id.uuidString)")
        }
    }

    @ViewBuilder
    private func pictures(for item: MessageHistoryItem) -> some View {
        let cards = item.parts.compactMap { store.historyPictureCard(for: $0) }
        if cards.isEmpty {
            Image(systemName: "text.bubble.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.coral)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.cream))
        } else {
            HStack(spacing: 6) {
                ForEach(cards.prefix(6), id: \.slug) { card in
                    PecsImageView(
                        image: store.image(for: card),
                        remoteURL: card.imageURL.isEmpty ? nil : store.remoteImageURL(for: card),
                        placeholderSize: 16
                    )
                    .id(store.imageRevision[card.slug, default: 0])
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.cardStroke.opacity(0.25), lineWidth: 1))
                    .accessibilityHidden(true)
                }
            }
        }
    }

    private func timeText(_ date: Date, group: MessageHistory.Group) -> String {
        if group == .earlier {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return date.formatted(date: .omitted, time: .shortened)
    }
}
