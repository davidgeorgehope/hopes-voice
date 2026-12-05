import CryptoKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Everything a caregiver made on this device, in one file: for each profile the imported board,
/// hide / order / label / position / spoken-text / color edits, settings, message bar, grid size,
/// and recents, plus every on-device picture and recorded voice. Format `hopesvoice.backup/v1`.
/// Words that live on the server are not copied; the server keeps them.
nonisolated struct VocabularyBackup: Codable, Equatable, Sendable {
    static let format = "hopesvoice.backup/v1"

    var format: String = VocabularyBackup.format
    var createdAt: Date = Date()
    /// Keyed by `KidProfile.fileKey`.
    var profiles: [String: Profile] = [:]
    /// sha256 → picture bytes. `Profile.doc.images` maps each slug to one of these.
    var pictures: [String: Data] = [:]
    /// sha256 → recorded-voice bytes (voice.m4a). Missing on old backups.
    var recordings: [String: Data] = [:]

    enum CodingKeys: String, CodingKey {
        case format, createdAt, profiles, pictures, recordings
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? VocabularyBackup.format
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        profiles = try c.decodeIfPresent([String: Profile].self, forKey: .profiles) ?? [:]
        pictures = try c.decodeIfPresent([String: Data].self, forKey: .pictures) ?? [:]
        recordings = try c.decodeIfPresent([String: Data].self, forKey: .recordings) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(format, forKey: .format)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(profiles, forKey: .profiles)
        try c.encode(pictures, forKey: .pictures)
        if !recordings.isEmpty { try c.encode(recordings, forKey: .recordings) }
    }

    struct Profile: Codable, Equatable, Sendable {
        var doc: SyncDoc
        var settings: ProfileSettings
        var messageBar: MessageBarSettings
        var gridRows: Int?
        var gridColumns: Int?
        var recents: [String]
        /// Spoken messages. Missing on backups made before history existed.
        var history: [MessageHistoryItem]? = nil
        /// Caregiver label. Missing on older backups.
        var displayName: String? = nil
    }
}

enum BackupError: LocalizedError, Equatable {
    case notABackup
    case missingPicture(String)

    var errorDescription: String? {
        switch self {
        case .notABackup: return "That file is not a Hope's Voice backup."
        case .missingPicture(let slug): return "The backup is damaged: the picture for “\(slug)” is missing."
        }
    }
}

enum VocabularyBackupIO {
    static func make(cache: AssetCache, defaults: UserDefaults = .standard) -> VocabularyBackup {
        var backup = VocabularyBackup()
        let serverSlugs = Set(cache.loadCachedCards().map(\.slug))
            .union((cache.loadGrouping() ?? .empty).folders.map(\.id))
        for profile in Self.profiles(defaults) {
            var state = SyncState()
            var doc = SyncPlanner.snapshot(cache, profile, state: &state)
            // Only pictures a board still uses; photos left over from a removed import stay behind.
            let used = serverSlugs.union(importedCellIDs(cache.loadImportedBoard(for: profile)))
            doc.images = doc.images.filter { used.contains($0.key) }
            for slug in doc.images.keys {
                if let sha = doc.images[slug], backup.pictures[sha] == nil,
                   let data = try? Data(contentsOf: cache.imageURL(for: slug)) {
                    backup.pictures[sha] = data
                }
            }
            for (slug, sha) in doc.overlays.recordings {
                if backup.recordings[sha] == nil, let data = cache.loadRecordedVoice(slug) {
                    backup.recordings[sha] = data
                }
            }
            backup.profiles[profile.fileKey] = .init(
                doc: doc,
                settings: cache.loadProfileSettings(for: profile),
                messageBar: cache.loadMessageBarSettings(for: profile),
                gridRows: defaults.object(forKey: GridLayout.rowsKey(for: profile)) as? Int,
                gridColumns: defaults.object(forKey: GridLayout.columnsKey(for: profile)) as? Int,
                recents: cache.loadRecents(for: profile),
                history: cache.loadMessageHistory(for: profile),
                displayName: defaults.string(forKey: ProfileStore.nameKey(for: profile))
            )
        }
        return backup
    }


    static func profiles(_ defaults: UserDefaults) -> [KidProfile] {
        if let ids = defaults.stringArray(forKey: ProfileStore.catalogKey), !ids.isEmpty {
            return ids.map { KidProfile(id: $0) }
        }
        return KidProfile.builtins
    }

    static func importedCellIDs(_ raw: Data?) -> Set<String> {
        guard let raw, let document = try? BoardImport.decode(raw) else { return [] }
        return Set(document.boards.flatMap { $0.cells.map(\.id) })
    }

    static func encode(_ backup: VocabularyBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(backup)
    }

    /// Decode and check the whole file before anything is written: right format, and every
    /// picture present with the bytes its hash promises.
    static func decode(_ data: Data) throws -> VocabularyBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(VocabularyBackup.self, from: data),
              backup.format == VocabularyBackup.format else {
            throw BackupError.notABackup
        }
        for profile in backup.profiles.values {
            for (slug, sha) in profile.doc.images.sorted(by: { $0.key < $1.key }) {
                guard let bytes = backup.pictures[sha], SyncPlanner.hash(bytes) == sha else {
                    throw BackupError.missingPicture(slug)
                }
            }
            for (slug, sha) in profile.doc.overlays.recordings.sorted(by: { $0.key < $1.key }) {
                guard let bytes = backup.recordings[sha], SyncPlanner.hash(bytes) == sha else {
                    throw BackupError.missingPicture(slug)
                }
            }
            if let board = profile.doc.board {
                guard let raw = SyncPlanner.encodeBoard(board),
                      let document = try? BoardImport.decode(raw),
                      BoardImport.validate(document).isValid else { throw BackupError.notABackup }
            }
        }
        return backup
    }

    /// Write every profile's files. The caller then reloads the active profile into the UI.
    static func writeFiles(_ backup: VocabularyBackup, cache: AssetCache, defaults: UserDefaults = .standard) {
        cache.withoutChangeNotifications {
            ProfileStore.register(fileKeys: Array(backup.profiles.keys), defaults: defaults)
            for (fileKey, saved) in backup.profiles {
                let profile = KidProfile(id: fileKey)
                for (slug, sha) in saved.doc.images {
                    if let bytes = backup.pictures[sha] { cache.writeLocalImageData(bytes, for: slug) }
                }
                for (slug, sha) in saved.doc.overlays.recordings {
                    if let bytes = backup.recordings[sha] { cache.writeRecordedVoice(bytes, for: slug) }
                }
                if let board = saved.doc.board, let raw = SyncPlanner.encodeBoard(board) {
                    cache.saveImportedBoard(raw, for: profile)
                } else {
                    cache.clearImportedBoard(for: profile)
                }
                SyncPlanner.writeOverlays(saved.doc.overlays, cache: cache, profile: profile)
                cache.saveProfileSettings(saved.settings, for: profile)
                cache.saveMessageBarSettings(saved.messageBar, for: profile)
                cache.saveRecents(saved.recents, for: profile)
                if let history = saved.history {
                    cache.saveMessageHistory(history, for: profile)
                }
                if let rows = saved.gridRows { defaults.set(rows, forKey: GridLayout.rowsKey(for: profile)) }
                if let cols = saved.gridColumns { defaults.set(cols, forKey: GridLayout.columnsKey(for: profile)) }
                if let name = saved.displayName {
                    defaults.set(name, forKey: ProfileStore.nameKey(for: profile))
                }
            }
        }
    }

    /// Built once: `ContentView.body` asks for the file name every time it runs, and making a `DateFormatter`
    /// is slow enough to show up when the board redraws on every tap.
    private static let fileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        formatter.timeZone = .autoupdatingCurrent
        formatter.locale = .autoupdatingCurrent
        return formatter
    }()

    static func fileName(for date: Date = Date()) -> String {
        "HopesVoice-backup-\(fileNameFormatter.string(from: date)).json"
    }
}

/// `fileExporter` wrapper around backup bytes.
struct BackupFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
