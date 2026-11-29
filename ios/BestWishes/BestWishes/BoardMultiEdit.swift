import SwiftUI

/// A copied button, ready to paste into another folder or profile on this device.
struct BoardClipboardItem: Equatable, Codable, Sendable {
    var id: String
    var word: String?
    var folderName: String?
    var style: CellStyle
    var label: String?
    var speak: String?
    var followUp: ButtonFollowUp?

    var isFolder: Bool { id.hasPrefix("folder:") }
    var slug: String {
        id.hasPrefix("folder:") ? String(id.dropFirst("folder:".count)) : id
    }
}

struct BoardClipboard: Equatable, Codable, Sendable {
    var sourceProfile: String
    var items: [BoardClipboardItem] = []
    var isEmpty: Bool { items.isEmpty }
}

struct MultiEditSnapshot: Equatable {
    var hidden: Set<String>
    var comingSoon: Set<String>
    var styles: [String: CellStyle]
    var grouping: BoardGrouping
    var positions: [String: [String: GridCoord]]
    var labels: [String: String]
    var speak: [String: String]
    var followUps: [String: ButtonFollowUp]
}

struct MultiEditUndo: Equatable {
    var message: String
    var snapshot: MultiEditSnapshot
}

extension CardStore {
    func multiEditSnapshot() -> MultiEditSnapshot {
        MultiEditSnapshot(
            hidden: hiddenSlugs,
            comingSoon: comingSoonSlugs,
            styles: styleOverlays,
            grouping: grouping,
            positions: positionOverlays,
            labels: labelOverlays,
            speak: speakOverlays,
            followUps: followUps
        )
    }

    func restoreMultiEditSnapshot(_ snapshot: MultiEditSnapshot) {
        hiddenSlugs = snapshot.hidden
        comingSoonSlugs = snapshot.comingSoon
        styleOverlays = snapshot.styles
        grouping = snapshot.grouping
        positionOverlays = snapshot.positions
        labelOverlays = snapshot.labels
        speakOverlays = snapshot.speak
        followUps = snapshot.followUps
        persistHidden()
        persistStyles()
        persistSnapshot()
        persistPositions()
        persistLabels()
        persistSpeak()
        persistFollowUps()
    }

    func captureMultiEditUndo(_ message: String) {
        multiEditUndo = MultiEditUndo(message: message, snapshot: multiEditSnapshot())
    }

    @discardableResult
    func undoMultiEdit() -> String? {
        guard let undo = multiEditUndo else { return nil }
        restoreMultiEditSnapshot(undo.snapshot)
        multiEditUndo = nil
        banner = "Undone."
        return undo.message
    }

    func selectableItems(rows: Int, columns: Int) -> [BoardItem] {
        slots(rows: rows, columns: columns, editing: true).compactMap(\.item)
    }

    func nextEmptyCoords(count: Int, rows: Int, columns: Int) -> [GridCoord] {
        guard count > 0 else { return [] }
        let columns = max(columns, 1)
        let allSlots = slots(rows: rows, columns: columns, editing: true)
        var coords = allSlots.filter(\.isEmpty).map(\.coord)
        if coords.count >= count { return Array(coords.prefix(count)) }
        var occupied = Set(allSlots.filter { !$0.isEmpty }.map(\.coord))
        occupied.formUnion(coords)
        var row = (allSlots.map(\.coord.row).max() ?? -1) + 1
        var col = 0
        while coords.count < count {
            let coord = GridCoord(row: row, col: col)
            if !occupied.contains(coord) {
                coords.append(coord)
                occupied.insert(coord)
            }
            col += 1
            if col >= columns {
                col = 0
                row += 1
            }
        }
        return coords
    }

    func hideItems(_ ids: [String]) {
        let targets = ids.filter { !hiddenSlugs.contains($0) }
        guard !targets.isEmpty else { return }
        captureMultiEditUndo(targets.count == 1 ? "Hid 1 button." : "Hid \(targets.count) buttons.")
        for id in targets {
            hideAfterConfirm(id)
        }
        banner = multiEditUndo?.message
    }

    func showItems(_ ids: [String]) {
        let targets = ids.filter { hiddenSlugs.contains($0) || comingSoonSlugs.contains($0) }
        guard !targets.isEmpty else { return }
        captureMultiEditUndo(targets.count == 1 ? "Showed 1 button." : "Showed \(targets.count) buttons.")
        for id in targets {
            unhide(id)
        }
        banner = multiEditUndo?.message
    }

    func recolorItems(_ ids: [String], backgroundHex: String) {
        guard !ids.isEmpty else { return }
        captureMultiEditUndo(ids.count == 1 ? "Changed the color of 1 button." : "Changed the color of \(ids.count) buttons.")
        for id in ids {
            let current = style(forItemID: id)
            setStyle(CellStyle(backgroundHex: backgroundHex, borderHex: current.borderHex), for: id)
        }
        banner = multiEditUndo?.message
    }

    /// Move words into a folder (or Home) and move folders under that parent.
    /// The board tree is shared by every profile on this device.
    func moveItems(_ ids: [String], toFolder folderID: String?) {
        guard !ids.isEmpty else { return }
        if let folderID, ids.contains("folder:\(folderID)") { return }
        captureMultiEditUndo(ids.count == 1 ? "Moved 1 button." : "Moved \(ids.count) buttons.")
        var next = grouping
        for id in ids {
            if id.hasPrefix("folder:") {
                let child = String(id.dropFirst("folder:".count))
                if canMoveFolder(child, to: folderID) {
                    if let idx = next.folders.firstIndex(where: { $0.id == child }) {
                        next.folders[idx].parentId = folderID
                    }
                }
            } else {
                next.remove(slug: id)
                next.add(slug: id, to: folderID)
            }
        }
        grouping = next
        persistSnapshot()
        banner = multiEditUndo?.message
    }

    func canMoveFolder(_ id: String, to parentId: String?) -> Bool {
        guard grouping.folder(id: id) != nil else { return false }
        guard let parentId else { return true }
        guard parentId != id else { return false }
        var current = grouping.folder(id: parentId)?.parentId
        var seen: Set<String> = [id]
        while let step = current, seen.insert(step).inserted {
            current = grouping.folder(id: step)?.parentId
        }
        return current == nil
    }

    func copyItems(_ ids: [String]) {
        let items: [BoardClipboardItem] = ids.compactMap { id in
            guard let item = itemForID(id) else { return nil }
            let style = style(for: item)
            switch item {
            case .word(let card):
                return BoardClipboardItem(
                    id: id,
                    word: card.word,
                    folderName: nil,
                    style: style,
                    label: labelOverlays[card.slug],
                    speak: speakOverlays[card.slug],
                    followUp: followUps[card.slug]
                )
            case .folder(let folder):
                return BoardClipboardItem(
                    id: id,
                    word: nil,
                    folderName: folder.name,
                    style: style,
                    label: labelOverlays[folder.id],
                    speak: nil,
                    followUp: nil
                )
            }
        }
        clipboard = BoardClipboard(sourceProfile: activeProfile.fileKey, items: items)
        banner = items.count == 1 ? "Copied 1 button." : "Copied \(items.count) buttons."
    }

    /// Copy selected buttons onto another profile: they become visible there, with this profile's colors and labels.
    func copyItems(_ ids: [String], to target: KidProfile, named name: String) {
        copyItems(ids)
        guard target != activeProfile, !ids.isEmpty else { return }
        var hidden = cache.loadHiddenSlugs(for: target)
        var coming = cache.loadComingSoonSlugs(for: target)
        var styles = cache.loadStyleOverlays(for: target)
        var labels = cache.loadLabelOverlays(for: target)
        var speak = cache.loadSpeakOverlays(for: target)
        var follows = cache.loadFollowUps(for: target)
        for id in ids {
            hidden.remove(id)
            coming.remove(id)
            styles[id] = style(forItemID: id)
            let slug = id.hasPrefix("folder:") ? String(id.dropFirst("folder:".count)) : id
            if let label = labelOverlays[slug] { labels[slug] = label }
            if let said = speakOverlays[slug] { speak[slug] = said }
            if let follow = followUps[slug] { follows[slug] = follow }
        }
        cache.saveHiddenSlugs(hidden, for: target)
        cache.saveComingSoonSlugs(coming, for: target)
        cache.saveStyleOverlays(styles, for: target)
        cache.saveLabelOverlays(labels, for: target)
        cache.saveSpeakOverlays(speak, for: target)
        cache.saveFollowUps(follows, for: target)
        banner = "Copied to \(name)."
    }

    /// Paste into the open board: next free cells, same folder membership, overlays for this profile.
    @discardableResult
    func pasteClipboard(rows: Int, columns: Int) -> Int {
        let items = clipboard.items
        guard !items.isEmpty else { return 0 }
        let dest = currentFolder?.id
        let coords = nextEmptyCoords(count: items.count, rows: rows, columns: columns)
        captureMultiEditUndo(items.count == 1 ? "Pasted 1 button." : "Pasted \(items.count) buttons.")
        var next = grouping
        for (index, item) in items.enumerated() {
            if item.isFolder {
                if canMoveFolder(item.slug, to: dest),
                   let idx = next.folders.firstIndex(where: { $0.id == item.slug }) {
                    next.folders[idx].parentId = dest
                }
            } else if dest != nil {
                next.add(slug: item.slug, to: dest)
            } else {
                next.remove(slug: item.slug)
            }
            hiddenSlugs.remove(item.id)
            var styles = styleOverlays
            styles[item.id] = item.style
            if item.isFolder { styles["folder:\(item.slug)"] = item.style }
            styleOverlays = styles
            if let label = item.label, !label.isEmpty {
                var labels = labelOverlays
                labels[item.slug] = label
                labelOverlays = labels
            }
            if let speak = item.speak, !speak.isEmpty {
                var speakMap = speakOverlays
                speakMap[item.slug] = speak
                speakOverlays = speakMap
            }
            if let follow = item.followUp, !item.isFolder {
                setFollowUp(follow, for: item.slug)
            }
            if coords.indices.contains(index) {
                place(id: item.id, at: coords[index])
            }
        }
        grouping = next
        persistSnapshot()
        persistHidden()
        persistStyles()
        persistLabels()
        persistSpeak()
        banner = multiEditUndo?.message
        return items.count
    }

    fileprivate func style(forItemID id: String) -> CellStyle {
        if let item = itemForID(id) { return style(for: item) }
        return styleOverlays[id] ?? .default
    }
}

/// Big plain-word actions that show only while buttons are selected, or when a paste is waiting.
struct MultiEditBar: View {
    var selectedCount: Int
    var totalCount: Int
    var canPaste: Bool
    var compact: Bool
    var onSelectAll: () -> Void
    var onSelectNone: () -> Void
    var onHide: () -> Void
    var onShow: () -> Void
    var onColor: () -> Void
    var onMove: () -> Void
    var onCopy: () -> Void
    var copyDestinations: [(id: String, name: String)] = []
    var onCopyTo: (String) -> Void = { _ in }
    var onPaste: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selectedCount == 0 ? "Select buttons" : (selectedCount == 1 ? "1 selected" : "\(selectedCount) selected"))
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.cream)
                    .accessibilityIdentifier("multiEditCount")
                Spacer()
                Button("Select all", action: onSelectAll)
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.cream)
                    .accessibilityIdentifier("multiEditSelectAll")
                    .disabled(selectedCount == totalCount && totalCount > 0)
                Button("Select none", action: onSelectNone)
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.cream)
                    .accessibilityIdentifier("multiEditSelectNone")
                    .disabled(selectedCount == 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: compact ? 8 : 10) {
                    action("Hide", id: "multiEditHide", enabled: selectedCount > 0, action: onHide)
                    action("Show", id: "multiEditShow", enabled: selectedCount > 0, action: onShow)
                    action("Color", id: "multiEditColor", enabled: selectedCount > 0, action: onColor)
                    action("Move", id: "multiEditMove", enabled: selectedCount > 0, action: onMove)
                    action("Copy", id: "multiEditCopy", enabled: selectedCount > 0, action: onCopy)
                    if !copyDestinations.isEmpty {
                        Menu {
                            ForEach(copyDestinations, id: \.id) { dest in
                                Button(dest.name) { onCopyTo(dest.id) }
                            }
                        } label: {
                            Text("Copy to")
                                .font(.system(size: compact ? 16 : 20, weight: .heavy, design: .rounded))
                                .frame(minWidth: compact ? 64 : 88, minHeight: compact ? 44 : 52)
                                .padding(.horizontal, 8)
                                .foregroundStyle(Theme.cream)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Theme.coral.opacity(selectedCount > 0 ? 0.92 : 0.35))
                                )
                        }
                        .disabled(selectedCount == 0)
                        .accessibilityIdentifier("multiEditCopyTo")
                    }
                    action("Paste", id: "multiEditPaste", enabled: canPaste, action: onPaste)
                    action("Delete", id: "multiEditDelete", enabled: selectedCount > 0, destructive: true, action: onDelete)
                }
            }
        }
        .padding(.horizontal, compact ? 12 : 24)
        .padding(.vertical, 10)
        .background(Theme.slate)
        .accessibilityElement(children: .contain)
    }

    private func action(_ title: String, id: String, enabled: Bool, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 16 : 20, weight: .heavy, design: .rounded))
                .frame(minWidth: compact ? 64 : 88, minHeight: compact ? 44 : 52)
                .padding(.horizontal, 8)
                .foregroundStyle(Theme.cream)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(destructive ? Theme.coral : Theme.coral.opacity(enabled ? 0.92 : 0.35))
                )
        }
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }
}
