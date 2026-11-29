import SwiftUI

/// Whole-board search hits as picture tiles, a folder path, and Guide me.
struct SearchResultsView: View {
    @Bindable var store: CardStore
    @Environment(\.boardChrome) private var chrome
    @State private var selectedID: String?

    private var hits: [SearchHit] { store.searchHits }
    private var selected: SearchHit? { hits.first { $0.id == selectedID } }

    var body: some View {
        VStack(spacing: 0) {
            if store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                recents
            } else if hits.isEmpty {
                Text("No matches for “\(store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))”")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.muted)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .accessibilityIdentifier("searchNoMatches")
            } else {
                ScrollView {
                    LazyVGrid(columns: chrome.gridItems, spacing: chrome.gridSpacing) {
                        ForEach(hits) { hit in
                            hitTile(hit)
                        }
                    }
                    .padding(.horizontal, chrome.gridPadding)
                    .padding(.vertical, chrome.gridPadding)
                }
                .accessibilityIdentifier("searchResults")
            }
            if let selected {
                detail(selected)
            }
        }
        .background(Theme.cream)
        .accessibilityElement(children: .contain)
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Past searches")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if !store.recentSearches.isEmpty {
                    Button("Clear") { store.clearRecentSearches() }
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .accessibilityIdentifier("clearRecentSearches")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            if store.recentSearches.isEmpty {
                Text("Words you look up will show up here.")
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 20)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.recentSearches, id: \.self) { query in
                            Button {
                                store.setSearchQuery(query)
                            } label: {
                                Text(query)
                                    .font(.system(.title3, design: .rounded).weight(.heavy))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cream))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.cardStroke, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recentSearch-\(query)")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("recentSearches")
    }

    private func hitTile(_ hit: SearchHit) -> some View {
        Button {
            selectedID = hit.id
            store.recordRecentSearch()
        } label: {
            VStack(spacing: 0) {
                PecsImageView(image: hit.card.flatMap { store.image(for: $0) }, remoteURL: remoteURL(hit), placeholderSize: 22)
                    .frame(maxWidth: .infinity)
                    .frame(height: chrome.isCompact ? 72 : 96)
                    .opacity(hit.isHidden ? 0.45 : 1)
                Text(hit.label)
                    .font(.system(size: chrome.isCompact ? 20 : 24, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, minHeight: chrome.isCompact ? 44 : 52)
                    .foregroundStyle(Theme.cream)
                    .background(Theme.labelWell)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selectedID == hit.id ? Theme.coral : Theme.cardStroke, lineWidth: selectedID == hit.id ? 4 : 3)
            )
            .opacity(hit.isHidden ? 0.7 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hit.isHidden ? "\(hit.label), hidden" : hit.label)
        .accessibilityIdentifier(hitIdentifier(hit))
    }

    private func detail(_ hit: SearchHit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(hit.pathText)
                .font(.system(.title3, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("searchPath")
            if hit.kind == .form {
                Text("A form of \(hit.card.map { store.displayLabel(for: $0) } ?? hit.targetId)")
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                if hit.isHidden {
                    Button("Show on the board") { store.showHiddenSearchHit(hit) }
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.slate))
                        .accessibilityIdentifier("showOnBoard")
                }
                Button(hit.kind == .phrase ? "Say this" : "Guide me") {
                        store.startGuide(for: hit)
                    }
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.cream)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.coral))
                    .accessibilityIdentifier(hit.kind == .phrase ? "searchSayPhrase" : "guideMe")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cream)
        .overlay(Divider(), alignment: .top)
    }

    private func remoteURL(_ hit: SearchHit) -> URL? {
        guard let card = hit.card, !card.imageURL.isEmpty else { return nil }
        return store.remoteImageURL(for: card)
    }

    private func hitIdentifier(_ hit: SearchHit) -> String {
        switch hit.kind {
        case .word: return "searchHit-\(hit.targetId)"
        case .folder: return "searchHit-folder-\(hit.targetId)"
        case .phrase: return "searchHit-phrase"
        case .form: return "searchHit-form-\(hit.spokenText)"
        }
    }
}

/// Banner shown while Guide me walks the child or helper to a word.
struct SearchGuideBanner: View {
    let guide: SearchGuide
    var onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Finding \(guide.targetLabel)")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                if let next = guide.next {
                    Text(next.instruction)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.cream.opacity(0.85))
                }
            }
            .foregroundStyle(Theme.cream)
            Spacer(minLength: 8)
            Button("Cancel", action: onCancel)
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.slate)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.cream))
                .accessibilityIdentifier("cancelGuide")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Theme.coral)
        .accessibilityIdentifier("searchGuideBanner")
    }
}
