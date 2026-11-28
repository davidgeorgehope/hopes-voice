import SwiftUI

/// Find a picture we already have (any card on the server or this board) for a button,
/// so a caregiver can reuse it instead of making a new one.
enum PictureSearch {
    /// Words that start with the query first, then words that contain it, shortest first.
    /// An empty query lists everything alphabetically.
    static func matches(_ cards: [Card], query raw: String, limit: Int = 60) -> [Card] {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seen = Set<String>()
        let pool = cards.filter { !$0.imageURL.isEmpty && seen.insert($0.slug).inserted }
        guard !query.isEmpty else {
            return Array(pool.sorted { $0.word.lowercased() < $1.word.lowercased() }.prefix(limit))
        }
        func rank(_ card: Card) -> Int? {
            let word = card.word.lowercased()
            if word == query { return 0 }
            if word.hasPrefix(query) { return 1 }
            if word.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 2 }
            if word.contains(query) { return 3 }
            return nil
        }
        let ranked = pool.compactMap { card in rank(card).map { (card, $0) } }
        return Array(ranked.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            if a.0.word.count != b.0.word.count { return a.0.word.count < b.0.word.count }
            return a.0.word.lowercased() < b.0.word.lowercased()
        }.map(\.0).prefix(limit))
    }
}

/// What the button editor needs to search pictures, without knowing about the store.
struct PictureLibrary {
    var load: () async -> [Card]
    var thumbnail: (Card) -> UIImage?
    var remoteURL: (Card) -> URL?
    var revision: (Card) -> Int
    var fullImage: (Card) async -> UIImage?
}

struct PictureSearchSheet: View {
    let library: PictureLibrary
    let initialQuery: String
    let onPick: (Card, UIImage) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var cards: [Card] = []
    @State private var loading = true
    @State private var picking: String?

    private var results: [Card] { PictureSearch.matches(cards, query: query) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Search pictures", text: $query)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardFill))
                        .accessibilityIdentifier("pictureSearchField")
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                    } else if results.isEmpty {
                        Text("No picture for “\(query)” yet. Use Generate to make one.")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.muted)
                            .padding(.top, 12)
                            .accessibilityIdentifier("pictureSearchEmpty")
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                            ForEach(results) { card in
                                resultCell(card)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.board.ignoresSafeArea())
            .navigationTitle("Find a picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel).accessibilityIdentifier("pictureSearchCancel")
                }
            }
            .task {
                query = initialQuery
                cards = await library.load()
                loading = false
            }
        }
    }

    private func resultCell(_ card: Card) -> some View {
        Button {
            guard picking == nil else { return }
            picking = card.slug
            Task {
                if let image = await library.fullImage(card) {
                    onPick(card, image)
                }
                picking = nil
            }
        } label: {
            VStack(spacing: 4) {
                PecsImageView(image: library.thumbnail(card), remoteURL: library.remoteURL(card), placeholderSize: 18)
                    .id(library.revision(card))
                    .frame(height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        if picking == card.slug { ProgressView() }
                    }
                Text(card.word)
                    .font(.system(.footnote, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardFill))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.word)
        .accessibilityIdentifier("pictureResult-\(card.slug)")
    }
}
