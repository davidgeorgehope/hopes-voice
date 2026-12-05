import SwiftUI

/// Previous / Next page controls, always in the same two bottom corners, plus "page 2 of 3".
struct BoardPageButtons: View {
    @Binding var page: Int
    var count: Int
    var isCompact: Bool = false

    var body: some View {
        let current = BoardPaging.clamp(page, count: count)
        HStack(spacing: 12) {
            arrow(
                systemName: "arrow.left",
                label: "Previous page",
                identifier: "previousPage",
                enabled: current > 0
            ) {
                page = BoardPaging.clamp(current - 1, count: count)
            }
            Text(BoardPaging.label(page: current, count: count))
                .font(.system(isCompact ? .headline : .title3, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("boardPageLabel")
                .accessibilityLabel(BoardPaging.label(page: current, count: count))
            arrow(
                systemName: "arrow.right",
                label: "Next page",
                identifier: "nextPage",
                enabled: current < max(count, 1) - 1
            ) {
                page = BoardPaging.clamp(current + 1, count: count)
            }
        }
        .padding(.horizontal, isCompact ? 12 : 20)
        .padding(.vertical, 10)
        .background(Theme.slate.opacity(0.96))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("boardPageButtons")
    }

    private func arrow(
        systemName: String,
        label: String,
        identifier: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: isCompact ? 22 : 28, weight: .heavy))
                .foregroundStyle(Theme.cream)
                .frame(width: isCompact ? 56 : 64, height: isCompact ? 56 : 64)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(enabled ? Theme.coral : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Theme.cream.opacity(enabled ? 0.95 : 0.35), lineWidth: 3)
                        )
                )
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// How many pages the board on screen has. A class so that a change redraws only `BoardPageControls`,
/// not the whole board (the count changes on most folder opens, and the board has just been redrawn for the folder).
@Observable
final class BoardPageCountModel {
    var count = 1
}

/// The page switches under the board, and the rule that keeps the current page inside the page count.
struct BoardPageControls: View {
    let model: BoardPageCountModel
    let store: CardStore
    @Binding var page: Int
    let isCompact: Bool

    var body: some View {
        Group {
            if store.settings.showsPageButtons, model.count > 1 {
                BoardPageButtons(page: $page, count: model.count, isCompact: isCompact)
            }
        }
        .onChange(of: model.count) { _, count in
            page = BoardPaging.clamp(page, count: count)
        }
    }
}

struct BoardPageCountKey: PreferenceKey {
    static var defaultValue = 1
    static func reduce(value: inout Int, nextValue: () -> Int) {
        value = max(value, nextValue())
    }
}

/// Turns snap-to-page on or off without repeating the two board layouts.
struct BoardScrollPaging: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.scrollTargetBehavior(.paging)
        } else {
            content
        }
    }
}
