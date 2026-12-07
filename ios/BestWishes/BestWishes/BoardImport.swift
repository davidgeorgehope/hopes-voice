import CoreGraphics
import Foundation

/// A `bestwishes.board/v1` document. The format is public; a real child's file is not.
struct BoardImportDocument: Equatable, Sendable {
    var format: String
    var source: String?
    var profile: BoardImportProfile
    var boards: [BoardImportBoard]
    /// Unknown top-level fields, preserved as required by the format.
    var extra: [String: JSONValue]
}

struct BoardImportProfile: Equatable, Sendable {
    var displayName: String?
    var homeBoard: String
    var grid: BoardImportGrid
    var voice: BoardImportVoice
    var messageBar: BoardImportMessageBar
    var folderBehavior: BoardImportFolderBehavior
    var colorScheme: String
    var colors: [String: String]
    var coreRow: [String]
    /// Board background, e.g. `#000000`.
    var background: String?
    /// `border` = color the outline only; `fill` = use cell `bg`; `custom` leaves each cell as written.
    var colorMode: String?
    var extra: [String: JSONValue]
}

struct BoardImportGrid: Equatable, Sendable, Codable {
    var rows: Int
    var cols: Int
}

struct BoardImportVoice: Equatable, Sendable, Codable {
    var engine: String
    var voiceId: String
    var rate: Double
    var pitch: Double
    /// True: every button speaks with the device voice above. Nil or false: buttons play their
    /// recorded voice, and only typed words and phrases use the device voice.
    var buttonsUseDeviceVoice: Bool?

    nonisolated var speaksButtonsWithDevice: Bool { buttonsUseDeviceVoice ?? false }

    init(engine: String, voiceId: String, rate: Double, pitch: Double, buttonsUseDeviceVoice: Bool? = nil) {
        self.engine = engine
        self.voiceId = voiceId
        self.rate = rate
        self.pitch = pitch
        self.buttonsUseDeviceVoice = buttonsUseDeviceVoice
    }

    static let `default` = BoardImportVoice(
        engine: "system",
        voiceId: "com.apple.voice.compact.en-US.Samantha",
        rate: 1.0,
        pitch: 1.0
    )
}

extension BoardImportVoice {
    /// Settings › Voice ranges and step. Same as Android (tests/shared/cases/voice-settings.json).
    nonisolated static let rateRange: ClosedRange<Double> = 0.5...1.5
    nonisolated static let pitchRange: ClosedRange<Double> = 0.7...1.3
    nonisolated static let step = 0.05

    /// Rate and pitch inside the Settings ranges, on the nearest 0.05 step, so an imported
    /// setup speaks as it does on Android and the steppers start on a value they can reach.
    nonisolated func clamped() -> BoardImportVoice {
        var voice = self
        voice.rate = Self.snapped(min(max(rate, Self.rateRange.lowerBound), Self.rateRange.upperBound))
        voice.pitch = Self.snapped(min(max(pitch, Self.pitchRange.lowerBound), Self.pitchRange.upperBound))
        return voice
    }

    nonisolated private static func snapped(_ value: Double) -> Double {
        (value * 20).rounded() / 20
    }
}

struct BoardImportMessageBar: Equatable, Sendable, Codable {
    var enabled: Bool
    var speakOnTap: Bool
    var speakOnBarTap: Bool
    var clearAfterSpeak: Bool
    /// `standard` or `compactBlue` (solid bar, picture under the label, delete-last on the right).
    var style: String?
    var background: String?
    var textAboveImage: Bool?
    var deleteLast: Bool?

    static let `default` = BoardImportMessageBar(
        enabled: true,
        speakOnTap: true,
        speakOnBarTap: true,
        clearAfterSpeak: false,
        style: "standard",
        background: nil,
        textAboveImage: false,
        deleteLast: true
    )
}

struct BoardImportFolderBehavior: Equatable, Sendable, Codable {
    var returnHomeAfterSelection: Bool
    /// Default for folder cells that omit `addToMessage`.
    var addFolderWordToBar: Bool?

    static let `default` = BoardImportFolderBehavior(
        returnHomeAfterSelection: false,
        addFolderWordToBar: nil
    )
}

struct BoardImportBoard: Equatable, Sendable {
    var id: String
    var title: String
    var rows: Int?
    var cols: Int?
    var cells: [BoardImportCell]
    var extra: [String: JSONValue]
}

struct BoardImportCell: Equatable, Sendable {
    var id: String
    var row: Int
    var col: Int
    var type: String
    var label: String
    var speak: String?
    var pos: String?
    var bg: String?
    var border: String?
    var image: BoardImportImage?
    var target: String?
    var action: String?
    var addToMessage: Bool?
    var hidden: Bool
    var extra: [String: JSONValue]
}

struct BoardImportImage: Equatable, Sendable, Codable {
    var source: String
    var prompt: String?
    var path: String?
}

/// Whole-number button labels, such as "1" or "20". These read better as large
/// numerals than as generated pictures.
enum NumberButtons {
    static let defaultRange = 1...20

    static func isNumeral(_ label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value >= 0 else { return false }
        return String(value) == trimmed
    }

    static func numeralValue(_ label: String) -> Int? {
        guard isNumeral(label) else { return nil }
        return Int(label.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// A Numbers folder should show 1–20 in reading order, with no gaps and no pictures.
enum NumberBoard {
    static func isNumberBoard(_ board: BoardImportBoard) -> Bool {
        board.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare("Numbers") == .orderedSame
    }

    static func repaired(_ document: BoardImportDocument) -> BoardImportDocument {
        var document = document
        document.boards = document.boards.map { NumberBoard.repaired(LetterBoard.repaired($0)) }
        return document
    }

    static func repaired(_ board: BoardImportBoard) -> BoardImportBoard {
        guard isNumberBoard(board) else { return board }
        let cols = max(board.cols ?? 6, 1)
        var existing: [Int: BoardImportCell] = [:]
        var extras: [BoardImportCell] = []
        for cell in board.cells {
            if let number = NumberButtons.numeralValue(cell.label) {
                existing[number] = cell
            } else if cell.label.caseInsensitiveCompare("Go back") != .orderedSame {
                extras.append(cell)
            }
        }
        let upper = max(NumberButtons.defaultRange.upperBound, existing.keys.max() ?? 0)
        var cells: [BoardImportCell] = []
        var index = 0
        for number in NumberButtons.defaultRange.lowerBound...upper {
            let row = index / cols
            let col = index % cols
            if var cell = existing[number] {
                cell.row = row
                cell.col = col
                cell.image = BoardImportImage(source: "none", prompt: nil, path: nil)
                cells.append(cell)
            } else {
                cells.append(
                    BoardImportCell(
                        id: "\(board.id):numeral:\(number)",
                        row: row,
                        col: col,
                        type: "word",
                        label: String(number),
                        speak: nil,
                        pos: nil,
                        bg: nil,
                        border: nil,
                        image: BoardImportImage(source: "none", prompt: nil, path: nil),
                        target: nil,
                        action: nil,
                        addToMessage: nil,
                        hidden: false,
                        extra: [:]
                    )
                )
            }
            index += 1
        }
        for extra in extras {
            var cell = extra
            cell.row = index / cols
            cell.col = index % cols
            cells.append(cell)
            index += 1
        }
        var board = board
        board.cells = cells
        board.cols = cols
        // Size the board to the numerals (and any leftover cells), so an old 5-row
        // capture does not leave a blank second page.
        board.rows = max((index + cols - 1) / cols, 1)
        return board
    }
}

/// An alphabet board (ABCs, Letters, …) shows A–Z as text-only glyphs, not generated pictures.
enum LetterBoard {
    /// A one-page grid that fills the available board area.
    struct PageGrid: Equatable, Sendable {
        var rows: Int
        var cols: Int
        var cellWidth: CGFloat
        var cellHeight: CGFloat
    }

    static func isAlphabetBoard(_ board: BoardImportBoard) -> Bool {
        GlyphTile.isAlphabetBoardTitle(board.title)
    }

    /// Tightest rows×cols that seats `cellCount` buttons, staying in the usual 2...8 range.
    static func compactGrid(cellCount: Int, preferredCols: Int? = nil) -> (rows: Int, cols: Int) {
        let count = max(cellCount, 1)
        let colRange = GridLayout.allowedColumnRange
        let rowRange = GridLayout.allowedRowRange
        if let preferred = preferredCols, colRange.contains(preferred) {
            let rows = max((count + preferred - 1) / preferred, 1)
            if rowRange.contains(rows) {
                return (rows, preferred)
            }
        }
        var best: (rows: Int, cols: Int)?
        var bestLeftover = Int.max
        var bestBalance = Int.max
        for cols in colRange {
            let rows = max((count + cols - 1) / cols, 1)
            guard rowRange.contains(rows) else { continue }
            let leftover = rows * cols - count
            let balance = abs(rows - cols)
            if leftover < bestLeftover || (leftover == bestLeftover && balance < bestBalance) {
                bestLeftover = leftover
                bestBalance = balance
                best = (rows, cols)
            }
        }
        return best ?? (max((count + 5) / 6, 1), 6)
    }

    /// Pick rows and columns so `cellCount` tiles share the board area on one page.
    /// Tiles fill the leftover height instead of stopping at the pictured-card aspect cap.
    static func pageGrid(
        cellCount: Int,
        available: CGSize,
        horizontalPadding: CGFloat,
        verticalPadding: CGFloat,
        spacing: CGFloat,
        preferredCols: Int? = nil,
        columnRange: ClosedRange<Int> = GridLayout.allowedColumnRange,
        rowRange: ClosedRange<Int> = GridLayout.allowedRowRange,
        minimumCellSide: CGFloat = 44
    ) -> PageGrid {
        let count = max(cellCount, 1)
        var best: PageGrid?
        var bestScore: CGFloat = -.greatestFiniteMagnitude
        for cols in columnRange {
            let rows = max((count + cols - 1) / cols, 1)
            guard rowRange.contains(rows) else { continue }
            let cellWidth = (
                available.width
                    - horizontalPadding * 2
                    - spacing * CGFloat(max(cols - 1, 0))
            ) / CGFloat(cols)
            let cellHeight = (
                available.height
                    - verticalPadding * 2
                    - spacing * CGFloat(max(rows - 1, 0))
            ) / CGFloat(rows)
            guard cellWidth >= minimumCellSide, cellHeight >= minimumCellSide else { continue }
            // Prefer large, less-skinny tiles. A small bonus keeps an existing column
            // count when two grids are essentially the same size.
            var score = min(cellWidth, cellHeight)
            if preferredCols == cols {
                score += 4
            }
            score -= CGFloat(rows * cols - count) * 0.25
            if score > bestScore {
                bestScore = score
                best = PageGrid(rows: rows, cols: cols, cellWidth: cellWidth, cellHeight: cellHeight)
            }
        }
        if let best {
            return best
        }
        let packed = compactGrid(cellCount: count, preferredCols: preferredCols)
        let cols = packed.cols
        let rows = packed.rows
        let cellWidth = max(
            (
                available.width
                    - horizontalPadding * 2
                    - spacing * CGFloat(max(cols - 1, 0))
            ) / CGFloat(max(cols, 1)),
            minimumCellSide
        )
        let cellHeight = max(
            (
                available.height
                    - verticalPadding * 2
                    - spacing * CGFloat(max(rows - 1, 0))
            ) / CGFloat(max(rows, 1)),
            minimumCellSide
        )
        return PageGrid(rows: rows, cols: cols, cellWidth: cellWidth, cellHeight: cellHeight)
    }


    /// Place occupied seats in reading order onto a new rows×cols grid.
    static func reflow(_ slots: [BoardSlot], rows: Int, cols: Int) -> [BoardSlot] {
        let rows = max(rows, 1)
        let cols = max(cols, 1)
        let items = slots.filter { $0.item != nil }.sorted {
            if $0.coord.row != $1.coord.row { return $0.coord.row < $1.coord.row }
            return $0.coord.col < $1.coord.col
        }
        return (0..<(rows * cols)).map { index in
            let coord = GridCoord.rowMajor(index: index, columns: cols)
            if index < items.count {
                return items[index].placed(at: coord)
            }
            return .empty(coord)
        }
    }

    static func repaired(_ board: BoardImportBoard) -> BoardImportBoard {
        guard GlyphTile.isAlphabetBoardTitle(board.title) else { return board }
        var board = board
        let ordered = board.cells.sorted {
            if $0.row != $1.row { return $0.row < $1.row }
            return $0.col < $1.col
        }
        let packed = compactGrid(cellCount: max(ordered.count, 1), preferredCols: board.cols)
        var cells: [BoardImportCell] = []
        for (index, var cell) in ordered.enumerated() {
            let coord = GridCoord.rowMajor(index: index, columns: packed.cols)
            cell.row = coord.row
            cell.col = coord.col
            if GlyphTile.isSingleLetter(cell.label) {
                cell.image = BoardImportImage(source: "none", prompt: nil, path: nil)
            }
            cells.append(cell)
        }
        board.cells = cells
        board.rows = packed.rows
        board.cols = packed.cols
        return board
    }
}

/// Validation result. On failure, `errors` is a complete list and the document must not be applied.
struct BoardImportReport: Equatable, Sendable {
    var errors: [String]

    var isValid: Bool { errors.isEmpty }

    static let ok = BoardImportReport(errors: [])
}

enum BoardImportError: LocalizedError, Equatable {
    case unreadable(String)
    case invalidJSON
    case failed([String])

    var errorDescription: String? {
        switch self {
        case .unreadable(let name):
            return "Could not read “\(name)”."
        case .invalidJSON:
            return "That file is not valid JSON."
        case .failed(let errors):
            return errors.joined(separator: "\n")
        }
    }
}

enum BoardImport {
    static let formatVersion = "bestwishes.board/v1"
    static let allowedTypes: Set<String> = ["word", "folder", "action"]
    static let allowedActions: Set<String> = ["back", "home", "clear", "delete-last", "speak-bar"]
    static let allowedImageSources: Set<String> = ["generate", "file", "none"]

    /// Decode a document, folding unknown keys into `extra` at each level.
    static func decode(_ data: Data) throws -> BoardImportDocument {
        let raw = try JSONSerialization.jsonObject(with: data)
        guard let object = raw as? [String: Any] else {
            throw BoardImportError.invalidJSON
        }
        return try parseDocument(object)
    }

    static func decode(from url: URL) throws -> BoardImportDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw BoardImportError.unreadable(url.lastPathComponent)
        }
        do {
            return try decode(data)
        } catch let error as BoardImportError {
            throw error
        } catch {
            throw BoardImportError.invalidJSON
        }
    }

    /// All-or-nothing validation as specified in `docs/IMPORT_FORMAT.md`.
    static func validate(_ document: BoardImportDocument) -> BoardImportReport {
        var errors: [String] = []

        if document.format != formatVersion {
            errors.append("format must be “\(formatVersion)” (got “\(document.format)”).")
        }

        if document.profile.homeBoard.isEmpty {
            errors.append("profile.homeBoard is required.")
        }
        if document.profile.grid.rows < 1 {
            errors.append("profile.grid.rows must be at least 1.")
        }
        if document.profile.grid.cols < 1 {
            errors.append("profile.grid.cols must be at least 1.")
        }

        if document.boards.isEmpty {
            errors.append("boards must contain at least one board.")
        }

        var boardIDs = Set<String>()
        for board in document.boards {
            if board.id.isEmpty {
                errors.append("A board is missing an id.")
                continue
            }
            if !boardIDs.insert(board.id).inserted {
                errors.append("Duplicate board id “\(board.id)”.")
            }
        }

        let knownBoards = boardIDs
        if !document.profile.homeBoard.isEmpty, !knownBoards.contains(document.profile.homeBoard) {
            errors.append("profile.homeBoard “\(document.profile.homeBoard)” does not match any board id.")
        }

        var cellIDs = Set<String>()
        for board in document.boards {
            let rows = board.rows ?? document.profile.grid.rows
            let cols = board.cols ?? document.profile.grid.cols
            if rows < 1 || cols < 1 {
                errors.append("Board “\(board.id)” has an invalid grid size (\(rows)×\(cols)).")
            }
            var positions = Set<BoardImportIndex>()
            for cell in board.cells {
                if cell.id.isEmpty {
                    errors.append("Board “\(board.id)” has a cell with no id.")
                } else if !cellIDs.insert(cell.id).inserted {
                    errors.append("Duplicate cell id “\(cell.id)”.")
                }
                if cell.row < 0 || cell.col < 0 || cell.row >= rows || cell.col >= cols {
                    errors.append(
                        "Cell “\(cell.id)” at \(cell.row),\(cell.col) does not fit board “\(board.id)” (\(rows)×\(cols))."
                    )
                }
                let pos = BoardImportIndex(row: cell.row, col: cell.col)
                if !positions.insert(pos).inserted {
                    errors.append(
                        "Board “\(board.id)” has two cells at row \(cell.row), column \(cell.col)."
                    )
                }
                if !allowedTypes.contains(cell.type) {
                    errors.append("Cell “\(cell.id)” has unknown type “\(cell.type)”.")
                }
                if cell.type == "folder" {
                    if let target = cell.target, !target.isEmpty {
                        if !knownBoards.contains(target) {
                            errors.append("Cell “\(cell.id)” targets missing board “\(target)”.")
                        }
                    } else {
                        errors.append("Folder cell “\(cell.id)” is missing a target.")
                    }
                }
                if cell.type == "word", let target = cell.target, !target.isEmpty, !knownBoards.contains(target) {
                    errors.append("Cell “\(cell.id)” targets missing board “\(target)”.")
                }
                if cell.type == "action" {
                    if let action = cell.action, !action.isEmpty {
                        if !allowedActions.contains(action) {
                            errors.append("Cell “\(cell.id)” has unknown action “\(action)”.")
                        }
                    } else {
                        errors.append("Action cell “\(cell.id)” is missing an action.")
                    }
                }
                if let image = cell.image, !allowedImageSources.contains(image.source) {
                    errors.append("Cell “\(cell.id)” has unknown image.source “\(image.source)”.")
                }
                if cell.image?.source == "file" {
                    let path = cell.image?.path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if path.isEmpty {
                        errors.append("Cell “\(cell.id)” has image.source “file” but no path.")
                    }
                }
            }
        }

        return BoardImportReport(errors: errors)
    }

    /// True when this folder cell should also append its word to the message bar.
    static func folderAddsToMessage(_ cell: BoardImportCell, behavior: BoardImportFolderBehavior) -> Bool {
        if let flagged = cell.addToMessage { return flagged }
        if let global = behavior.addFolderWordToBar { return global }
        if let speak = cell.speak, !speak.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        // Grammar folders often carry a word class in extra; category folders do not.
        for key in sourceWordClassKeys {
            if let raw = cell.extra[key], raw.isPresent { return true }
        }
        return false
    }

    /// `sourceWordClass` in a cell's extra, plus the older name earlier transcriptions used.
    static let sourceWordClassKeys = ["sourceWordClass", "p2gWordClass"]

    static func wordAddsToMessage(_ cell: BoardImportCell) -> Bool {
        cell.addToMessage ?? true
    }
}

private struct BoardImportIndex: Hashable {
    var row: Int
    var col: Int
}

// MARK: - Parsing (unknown keys → extra)

private let documentKnown: Set<String> = ["format", "source", "profile", "boards", "extra"]
private let profileKnown: Set<String> = [
    "displayName", "homeBoard", "grid", "voice", "messageBar", "folderBehavior",
    "colorScheme", "colors", "coreRow", "background", "colorMode", "extra",
]
private let boardKnown: Set<String> = ["id", "title", "rows", "cols", "cells", "extra"]
private let cellKnown: Set<String> = [
    "id", "row", "col", "type", "label", "speak", "pos", "bg", "border",
    "image", "target", "action", "addToMessage", "hidden", "extra",
]

private func parseDocument(_ object: [String: Any]) throws -> BoardImportDocument {
    let format = object["format"] as? String ?? ""
    let source = object["source"] as? String
    let profileRaw = object["profile"] as? [String: Any] ?? [:]
    let boardsRaw = object["boards"] as? [[String: Any]] ?? []
    var extra = JSONValue.dictionary(from: object, excluding: documentKnown)
    if let explicit = object["extra"] as? [String: Any] {
        extra.merge(JSONValue.dictionary(from: explicit, excluding: [])) { _, new in new }
    }
    return BoardImportDocument(
        format: format,
        source: source,
        profile: parseProfile(profileRaw),
        boards: boardsRaw.map(parseBoard),
        extra: extra
    )
}

private func parseProfile(_ object: [String: Any]) -> BoardImportProfile {
    let gridRaw = object["grid"] as? [String: Any] ?? [:]
    let voiceRaw = object["voice"] as? [String: Any] ?? [:]
    let barRaw = object["messageBar"] as? [String: Any] ?? [:]
    let folderRaw = object["folderBehavior"] as? [String: Any] ?? [:]
    let colorsRaw = object["colors"] as? [String: Any] ?? [:]
    var colors: [String: String] = [:]
    for (key, value) in colorsRaw {
        if let string = value as? String { colors[key] = string }
    }
    let core = (object["coreRow"] as? [Any] ?? []).compactMap { $0 as? String }
    var extra = JSONValue.dictionary(from: object, excluding: profileKnown)
    if let explicit = object["extra"] as? [String: Any] {
        extra.merge(JSONValue.dictionary(from: explicit, excluding: [])) { _, new in new }
    }
    let defaultVoice = BoardImportVoice.default
    let defaultBar = BoardImportMessageBar.default
    let defaultFolder = BoardImportFolderBehavior.default
    return BoardImportProfile(
        displayName: object["displayName"] as? String,
        homeBoard: object["homeBoard"] as? String ?? "home",
        grid: BoardImportGrid(
            rows: intValue(gridRaw["rows"]) ?? 4,
            cols: intValue(gridRaw["cols"]) ?? 6
        ),
        voice: BoardImportVoice(
            engine: voiceRaw["engine"] as? String ?? defaultVoice.engine,
            voiceId: voiceRaw["voiceId"] as? String ?? defaultVoice.voiceId,
            rate: doubleValue(voiceRaw["rate"]) ?? defaultVoice.rate,
            pitch: doubleValue(voiceRaw["pitch"]) ?? defaultVoice.pitch,
            buttonsUseDeviceVoice: boolValue(voiceRaw["buttonsUseDeviceVoice"])
        ),
        messageBar: BoardImportMessageBar(
            enabled: boolValue(barRaw["enabled"]) ?? defaultBar.enabled,
            speakOnTap: boolValue(barRaw["speakOnTap"]) ?? defaultBar.speakOnTap,
            speakOnBarTap: boolValue(barRaw["speakOnBarTap"]) ?? defaultBar.speakOnBarTap,
            clearAfterSpeak: boolValue(barRaw["clearAfterSpeak"]) ?? defaultBar.clearAfterSpeak,
            style: barRaw["style"] as? String,
            background: barRaw["background"] as? String,
            textAboveImage: boolValue(barRaw["textAboveImage"]),
            deleteLast: boolValue(barRaw["deleteLast"])
        ),
        folderBehavior: BoardImportFolderBehavior(
            returnHomeAfterSelection: boolValue(folderRaw["returnHomeAfterSelection"]) ?? defaultFolder.returnHomeAfterSelection,
            addFolderWordToBar: boolValue(folderRaw["addFolderWordToBar"])
        ),
        colorScheme: object["colorScheme"] as? String ?? "custom",
        colors: colors,
        coreRow: core,
        background: object["background"] as? String,
        colorMode: object["colorMode"] as? String,
        extra: extra
    )
}

private func parseBoard(_ object: [String: Any]) -> BoardImportBoard {
    let cells = (object["cells"] as? [[String: Any]] ?? []).map(parseCell)
    var extra = JSONValue.dictionary(from: object, excluding: boardKnown)
    if let explicit = object["extra"] as? [String: Any] {
        extra.merge(JSONValue.dictionary(from: explicit, excluding: [])) { _, new in new }
    }
    return BoardImportBoard(
        id: object["id"] as? String ?? "",
        title: object["title"] as? String ?? (object["id"] as? String ?? ""),
        rows: intValue(object["rows"]),
        cols: intValue(object["cols"]),
        cells: cells,
        extra: extra
    )
}

private func parseCell(_ object: [String: Any]) -> BoardImportCell {
    var extra = JSONValue.dictionary(from: object, excluding: cellKnown)
    if let explicit = object["extra"] as? [String: Any] {
        extra.merge(JSONValue.dictionary(from: explicit, excluding: [])) { _, new in new }
    }
    let imageRaw = object["image"] as? [String: Any]
    let image: BoardImportImage? = imageRaw.map {
        BoardImportImage(
            source: $0["source"] as? String ?? "generate",
            prompt: $0["prompt"] as? String,
            path: $0["path"] as? String
        )
    }
    return BoardImportCell(
        id: object["id"] as? String ?? "",
        row: intValue(object["row"]) ?? 0,
        col: intValue(object["col"]) ?? 0,
        type: object["type"] as? String ?? "word",
        label: object["label"] as? String ?? "",
        speak: object["speak"] as? String,
        pos: object["pos"] as? String,
        bg: object["bg"] as? String,
        border: object["border"] as? String,
        image: image,
        target: object["target"] as? String,
        action: object["action"] as? String,
        addToMessage: boolValue(object["addToMessage"]),
        hidden: boolValue(object["hidden"]) ?? false,
        extra: extra
    )
}

private func intValue(_ raw: Any?) -> Int? {
    if let value = raw as? Int { return value }
    if let value = raw as? Double { return Int(value) }
    if let value = raw as? NSNumber { return value.intValue }
    if let value = raw as? String { return Int(value) }
    return nil
}

private func doubleValue(_ raw: Any?) -> Double? {
    if let value = raw as? Double { return value }
    if let value = raw as? Int { return Double(value) }
    if let value = raw as? NSNumber { return value.doubleValue }
    if let value = raw as? String { return Double(value) }
    return nil
}

private func boolValue(_ raw: Any?) -> Bool? {
    if let value = raw as? Bool { return value }
    if let value = raw as? Int { return value != 0 }
    if let value = raw as? NSNumber { return value.boolValue }
    if let value = raw as? String {
        switch value.lowercased() {
        case "true", "yes", "1": return true
        case "false", "no", "0": return false
        default: return nil
        }
    }
    return nil
}

/// JSON tree used to preserve unknown import fields.
enum JSONValue: Equatable, Sendable, Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var isPresent: Bool {
        switch self {
        case .null: return false
        default: return true
        }
    }

    static func from(_ raw: Any) -> JSONValue? {
        switch raw {
        case is NSNull:
            return .null
        case let value as Bool:
            return .bool(value)
        case let value as Int:
            return .int(value)
        case let value as Double:
            return value.rounded() == value ? .int(Int(value)) : .double(value)
        case let value as NSNumber:
            // Bool is a NSNumber in some JSON paths; detect it.
            let obj = value as CFTypeRef
            if CFGetTypeID(obj) == CFBooleanGetTypeID() {
                return .bool(value.boolValue)
            }
            if value.doubleValue.rounded() == value.doubleValue {
                return .int(value.intValue)
            }
            return .double(value.doubleValue)
        case let value as String:
            return .string(value)
        case let value as [Any]:
            return .array(value.compactMap(JSONValue.from))
        case let value as [String: Any]:
            var object: [String: JSONValue] = [:]
            for (key, item) in value {
                if let parsed = JSONValue.from(item) { object[key] = parsed }
            }
            return .object(object)
        default:
            return nil
        }
    }

    static func dictionary(from object: [String: Any], excluding known: Set<String>) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for (key, value) in object where !known.contains(key) {
            if let parsed = JSONValue.from(value) {
                result[key] = parsed
            }
        }
        return result
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}


/// One picture to copy into the on-device cache while importing a board.
struct BoardImportImageJob: Sendable, Equatable {
    let slug: String
    let source: URL
}

/// What a board import needs from disk, found before anything on the device changes.
struct BoardImportFilePlan: Sendable, Equatable {
    var jobs: [BoardImportImageJob]
    var missing: [String]
}

/// How far a running board import has got. `total` is the number of pictures to copy.
struct BoardImportProgress: Equatable, Sendable {
    var done: Int
    var total: Int
}

/// Board-import file work, kept off the main thread. A family bundle can hold 600+
/// pictures; copying them on the main thread kept the app busy past the iOS watchdog,
/// which killed it partway through and left later folders without pictures (issue #114).
enum BoardImportFiles {
    /// Find every cell's picture next to the import file. `file` cells must have theirs;
    /// `generate` cells use `generated/<cell id>.png` when it is there.
    nonisolated static func plan(for document: BoardImportDocument, bundle: URL) -> BoardImportFilePlan {
        let subdirectories = (try? FileManager.default.contentsOfDirectory(
            at: bundle,
            includingPropertiesForKeys: [.isDirectoryKey]
        ))?.filter(\.hasDirectoryPath) ?? []
        var plan = BoardImportFilePlan(jobs: [], missing: [])
        var seen: Set<String> = []
        for board in document.boards {
            for cell in board.cells {
                let source: URL?
                switch cell.image?.source {
                case "file":
                    let path = cell.image?.path ?? ""
                    source = resolveImportImage(path: path, bundle: bundle, subdirectories: subdirectories)
                    if source == nil {
                        plan.missing.append("Cell “\(cell.id)” is missing image file “\(path)”.")
                    }
                case "generate":
                    // Numerals, and letters on an alphabet board, stay text-only.
                    source = GlyphTile.fillsTile(cell.label, boardTitle: board.title)
                        ? nil
                        : resolveGeneratedImage(cellID: cell.id, bundle: bundle, subdirectories: subdirectories)
                default:
                    source = nil
                }
                // Pictures are cached by cell id (folder cells too), the same key the board draws with.
                if let source, seen.insert(cell.id).inserted {
                    plan.jobs.append(BoardImportImageJob(slug: cell.id, source: source))
                }
            }
        }
        return plan
    }

    nonisolated static func resolveImportImage(path: String, bundle: URL, subdirectories: [URL]) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let relative = trimmed.hasPrefix("./") ? String(trimmed.dropFirst(2)) : trimmed
        let name = (relative as NSString).lastPathComponent
        var candidates: [URL] = [
            bundle.appendingPathComponent(relative),
            bundle.appendingPathComponent(name),
            bundle.appendingPathComponent("images").appendingPathComponent(name),
        ]
        for dir in subdirectories {
            candidates.append(dir.appendingPathComponent(name))
            candidates.append(dir.appendingPathComponent(relative))
        }
        // Also accept a sibling folder that only holds the photos (name withheld from git).
        candidates.append(bundle.deletingLastPathComponent().appendingPathComponent(name))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// A cell id as a file name Android shared storage and Windows accept: \ / : * ? " < > | become _.
    nonisolated static func fileSafeName(_ cellID: String) -> String {
        String(cellID.map { "\\/:*?\"<>|".contains($0) ? "_" : $0 })
    }

    /// Private originals for `generate` cells, held next to the import file (never in git).
    nonisolated static func resolveGeneratedImage(cellID: String, bundle: URL, subdirectories: [URL]) -> URL? {
        // The id as written first, then its file-safe name (a folder copied to Android or Windows cannot hold ':', #178).
        var stems = [cellID]
        if fileSafeName(cellID) != cellID { stems.append(fileSafeName(cellID)) }
        let names = stems.flatMap { stem in ["png", "jpg", "jpeg", "webp"].map { "\(stem).\($0)" } }
        let dirs = [
            bundle.appendingPathComponent("generated"),
            bundle.appendingPathComponent("images"),
            bundle,
        ] + subdirectories
        for dir in dirs {
            for name in names {
                let url = dir.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) {
                    return url
                }
            }
        }
        return nil
    }
}
