package com.davidgeorgehope.hopesvoice.data

import java.io.File

data class BoardSlot(
    val row: Int,
    val col: Int,
    val item: BoardItem?,
    val style: CellStyle = CellStyle.DEFAULT,
    val action: String? = null,
    val hidden: Boolean = false,
) {
    val slug: String? get() = item?.slug
}

data class ImportedLayout(
    val boardId: String,
    val title: String,
    val rows: Int,
    val cols: Int,
    val slots: List<BoardSlot>,
) {
    fun visibleItems(): List<BoardItem> = slots.mapNotNull { if (it.hidden) null else it.item }
}

object ImportedBoard {
    fun layout(
        document: BoardImportDocument,
        boardId: String,
        colors: ColorSettings,
        includeHidden: Boolean = false,
    ): ImportedLayout? {
        val board = document.boards.firstOrNull { it.id == boardId } ?: return null
        val rows = maxOf(1, board.rows ?: document.profile.grid.rows)
        val cols = maxOf(1, board.cols ?: document.profile.grid.cols)
        val byPos = board.cells.associateBy { it.row to it.col }
        val slots = ArrayList<BoardSlot>(rows * cols)
        for (row in 0 until rows) {
            for (col in 0 until cols) {
                val cell = byPos[row to col]
                if (cell == null) {
                    slots += BoardSlot(row, col, item = null)
                    continue
                }
                if (cell.hidden && !includeHidden) {
                    slots += BoardSlot(row, col, item = null, hidden = true)
                    continue
                }
                slots += slotFor(cell, colors)
            }
        }
        return ImportedLayout(board.id, board.title, rows, cols, slots)
    }

    fun slotFor(cell: BoardImportCell, colors: ColorSettings): BoardSlot {
        val style = colors.styleForImportCell(cell)
        val item: BoardItem? = when (cell.type) {
            "folder" -> BoardItem.Folder(
                FolderCard(
                    slug = cell.id,
                    name = cell.label,
                    imageUrl = null,
                    folderId = cell.target,
                    targetId = cell.target,
                ),
            )
            "action" -> BoardItem.Word(WordCard(word = cell.label, slug = cell.id, imageUrl = "", audioUrl = ""))
            else -> BoardItem.Word(
                WordCard(word = cell.label, slug = cell.id, imageUrl = "", audioUrl = ""),
            )
        }
        return BoardSlot(
            row = cell.row,
            col = cell.col,
            item = item,
            style = style,
            action = if (cell.type == "action") cell.action else null,
            hidden = cell.hidden,
        )
    }

    fun colorSettings(profile: BoardImportProfile): ColorSettings = ColorSettings(
        scheme = profile.colorScheme,
        mode = ColorMode.decode(profile.colorMode),
        colors = profile.colors,
    )

    fun buttonDisplay(profile: BoardImportProfile): ButtonDisplay = ButtonDisplay(
        content = ButtonContentMode.PICTURE_AND_WORD,
        wordAbovePicture = profile.messageBar.textAboveImage ?: false,
        textSize = ButtonTextSize.MEDIUM,
    )

    fun messageBar(profile: BoardImportProfile): MessageBarSettings = MessageBarSettings(
        speakOnTap = profile.messageBar.speakOnTap,
        speakOnBarTap = profile.messageBar.speakOnBarTap,
        clearAfterSpeak = profile.messageBar.clearAfterSpeak,
    )

    fun afterWord(profile: BoardImportProfile): AfterWord =
        if (profile.folderBehavior.returnHomeAfterSelection) AfterWord.HOME else AfterWord.STAY

    /**
     * Build a `bestwishes.board/v1` document from the live (or fixture) boards so a
     * family can move this profile to an iPad. Core-word home uses six columns.
     */
    fun exportDefault(
        homeItems: List<BoardItem>,
        folders: Map<String, List<BoardItem>>,
        displayName: String = "Child 1",
        colors: ColorSettings = ColorSettings.DEFAULT,
        display: ButtonDisplay = ButtonDisplay.DEFAULT,
        messageBar: MessageBarSettings = MessageBarSettings.DEFAULT,
        afterWord: AfterWord = AfterWord.STAY,
    ): BoardImportDocument {
        val homeCells = packedCells(homeItems, cols = 6, colors)
        val boards = mutableListOf(
            BoardImportBoard(id = "home", title = "Home", rows = rowsNeeded(homeCells, 6), cols = 6, cells = homeCells),
        )
        for ((id, items) in folders) {
            val cols = 6
            val cells = packedCells(items, cols, colors)
            val title = items.filterIsInstance<BoardItem.Folder>().firstOrNull()?.displayName
                ?: homeItems.filterIsInstance<BoardItem.Folder>().firstOrNull { it.slug == id }?.displayName
                ?: id
            boards += BoardImportBoard(id = id, title = title, rows = rowsNeeded(cells, cols), cols = cols, cells = cells)
        }
        return BoardImportDocument(
            format = BOARD_IMPORT_FORMAT,
            source = "hopes-voice-android",
            profile = BoardImportProfile(
                displayName = displayName,
                homeBoard = "home",
                grid = BoardImportGrid(rows = 6, cols = 6),
                messageBar = BoardImportMessageBar(
                    speakOnTap = messageBar.speakOnTap,
                    speakOnBarTap = messageBar.speakOnBarTap,
                    clearAfterSpeak = messageBar.clearAfterSpeak,
                    textAboveImage = display.wordAbovePicture,
                ),
                folderBehavior = BoardImportFolderBehavior(returnHomeAfterSelection = afterWord.kind == AfterWordKind.HOME),
                colorScheme = colors.scheme,
                colors = colors.colors,
                colorMode = colors.mode.encode(),
            ),
            boards = boards,
        )
    }

    private fun packedCells(items: List<BoardItem>, cols: Int, colors: ColorSettings): List<BoardImportCell> =
        items.mapIndexed { index, item ->
            val row = index / cols
            val col = index % cols
            when (item) {
                is BoardItem.Folder -> BoardImportCell(
                    id = item.slug,
                    row = row,
                    col = col,
                    type = "folder",
                    label = item.displayName,
                    target = item.slug,
                    border = "#${colors.styleFor(item.slug, item.displayName, isWord = false).borderHex}",
                    bg = "#${colors.styleFor(item.slug, item.displayName, isWord = false).backgroundHex}",
                )
                is BoardItem.Word -> {
                    val style = colors.styleFor(item.slug, item.displayName)
                    val wordClass = WordClass.guess(item.displayName)
                    BoardImportCell(
                        id = item.slug,
                        row = row,
                        col = col,
                        type = "word",
                        label = item.displayName,
                        pos = wordClass.importName,
                        bg = "#${style.backgroundHex}",
                        border = "#${style.borderHex}",
                    )
                }
            }
        }

    private fun rowsNeeded(cells: List<BoardImportCell>, cols: Int): Int {
        if (cells.isEmpty()) return 1
        return maxOf(1, cells.maxOf { it.row } + 1, (cells.size + cols - 1) / cols)
    }

    /**
     * Copy pictures that travel next to an import file into the per-profile
     * asset store. `image.source=generate` is ignored here so we never call
     * the paid picture API.
     */
    /**
     * Copy each cell's picture from the board folder (the import file's folder), keyed by cell id, as iOS
     * BoardImportFiles.plan: `file` cells by their path (also images/<name> and any subfolder), `generate` cells from
     * generated/<cell id>.png|jpg|jpeg|webp when it is there.
     */
    fun copySidecarImages(document: BoardImportDocument, baseDir: File, store: AssetStore): Int {
        val subdirectories = baseDir.listFiles()?.filter { it.isDirectory }.orEmpty()
        val seen = HashSet<String>()
        var copied = 0
        for (board in document.boards) {
            for (cell in board.cells) {
                val image = cell.image ?: continue
                val file = when (image.source) {
                    "file" -> resolveImportImage(image.path.orEmpty(), baseDir, subdirectories)
                    "generate" -> resolveGeneratedImage(cell.id, baseDir, subdirectories)
                    else -> null
                } ?: continue
                if (!seen.add(cell.id)) continue
                val bytes = file.readBytes()
                if (bytes.isEmpty()) continue
                if (store.writeImage(cell.id, ImportPictureScale.fit(bytes))) copied += 1
            }
        }
        return copied
    }

    internal fun resolveImportImage(path: String, baseDir: File, subdirectories: List<File>): File? {
        val trimmed = path.trim()
        if (trimmed.isEmpty()) return null
        if (File(trimmed).isAbsolute) return File(trimmed).takeIf { it.isFile }
        val relative = trimmed.removePrefix("./")
        val name = File(relative).name
        val candidates = mutableListOf(File(baseDir, relative), File(baseDir, name), File(File(baseDir, "images"), name))
        for (dir in subdirectories) {
            candidates += File(dir, name)
            candidates += File(dir, relative)
        }
        baseDir.parentFile?.let { candidates += File(it, name) }
        return candidates.firstOrNull { it.isFile }
    }

    /** A cell id as a file name Android shared storage (and Windows) accepts: backslash, slash, colon, * ? " < > and | become _. */
    fun fileSafeName(cellId: String): String = cellId.replace(Regex("[\\\\/:*?\"<>|]"), "_")

    internal fun resolveGeneratedImage(cellId: String, baseDir: File, subdirectories: List<File>): File? {
        val stems = listOf(cellId, fileSafeName(cellId)).distinct()
        val names = stems.flatMap { stem -> listOf("png", "jpg", "jpeg", "webp").map { "$stem.$it" } }
        val dirs = listOf(File(baseDir, "generated"), File(baseDir, "images"), baseDir) + subdirectories
        for (dir in dirs) for (name in names) File(dir, name).takeIf { it.isFile }?.let { return it }
        return null
    }
}

interface ImportedBoardStore {
    fun read(): BoardImportDocument?
    fun write(document: BoardImportDocument)
    fun delete()
}

class MemoryImportedBoardStore(
    initial: BoardImportDocument? = null,
) : ImportedBoardStore {
    private var value: BoardImportDocument? = initial
    override fun read(): BoardImportDocument? = value
    override fun write(document: BoardImportDocument) {
        val report = BoardImport.validate(document)
        if (!report.isValid) throw BoardImportException(report.errors)
        value = document
    }
    override fun delete() { value = null }
}

class FileImportedBoardStore(private val file: File) : ImportedBoardStore {
    private class Snapshot(val modified: Long, val length: Long, val document: BoardImportDocument)

    @Volatile
    private var snapshot: Snapshot? = null

    /** A folder open reads the board more than once; decode the file again only when it changed on disk. */
    override fun read(): BoardImportDocument? {
        if (!file.isFile) {
            snapshot = null
            return null
        }
        val modified = file.lastModified()
        val length = file.length()
        snapshot?.let { if (it.modified == modified && it.length == length) return it.document }
        return try {
            val document = BoardImport.decodeAndValidate(file.readText())
            snapshot = Snapshot(modified, length, document)
            document
        } catch (_: Exception) {
            null
        }
    }

    override fun write(document: BoardImportDocument) {
        val report = BoardImport.validate(document)
        if (!report.isValid) throw BoardImportException(report.errors)
        file.parentFile?.mkdirs()
        snapshot = null
        file.writeText(BoardImport.encode(document))
    }

    override fun delete() {
        snapshot = null
        if (file.exists()) file.delete()
    }
}

/**
 * Display-only: drop fully empty rows at the top of an imported board so the first row with a
 * button becomes the top row (#213). Columns, empty rows between used rows and empty rows below
 * the content stay as saved. The saved board is never changed.
 */
fun dropEmptyTopRows(slots: List<BoardSlot>): List<BoardSlot> {
    val firstUsed = slots.filter { it.item != null && !it.hidden }.minOfOrNull { it.row } ?: return slots
    if (firstUsed <= 0) return slots
    return slots.filter { it.row >= firstUsed }.map { it.copy(row = it.row - firstUsed) }
}
