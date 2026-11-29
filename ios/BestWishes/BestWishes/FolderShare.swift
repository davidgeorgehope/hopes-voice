import Foundation
import UniformTypeIdentifiers

/// A shared folder is one folder, its nested folders, its buttons, and the pictures or
/// recordings the sender chose to include. The format is `hopesvoice.folder/v1`, distinct
/// from a full-profile backup, so opening this file cannot replace a family's board.
struct FolderShare: Codable, Equatable, Sendable {
    static let format = "hopesvoice.folder/v1"

    var format: String
    var createdAt: Date
    var folderName: String
    var folders: [BoardFolder]
    var cards: [Card]
    var pictures: [String: Data]
    var pictureSHA: [String: String]
    var pictureKinds: [String: FolderPictureKind]
    var recordings: [String: Data]
    var recordingSHA: [String: String]
    var labels: [String: String]

    init(
        format: String = FolderShare.format,
        createdAt: Date = Date(),
        folderName: String,
        folders: [BoardFolder],
        cards: [Card],
        pictures: [String: Data] = [:],
        pictureSHA: [String: String] = [:],
        pictureKinds: [String: FolderPictureKind] = [:],
        recordings: [String: Data] = [:],
        recordingSHA: [String: String] = [:],
        labels: [String: String] = [:]
    ) {
        self.format = format
        self.createdAt = createdAt
        self.folderName = folderName
        self.folders = folders
        self.cards = cards
        self.pictures = pictures
        self.pictureSHA = pictureSHA
        self.pictureKinds = pictureKinds
        self.recordings = recordings
        self.recordingSHA = recordingSHA
        self.labels = labels
    }
}

/// How a picture got on the board, so the sender can decide what to include.
enum FolderPictureKind: String, Codable, Sendable {
    case familyPhoto = "family"
    case appPicture = "app"

    var title: String {
        switch self {
        case .familyPhoto: return "Family photo"
        case .appPicture: return "Made by the app"
        }
    }
}

enum FolderShareError: LocalizedError, Equatable {
    case notAFolderShare
    case folderNotFound
    case missingPicture(String)
    case missingRecording(String)
    case pictureHashMismatch(String)
    case recordingHashMismatch(String)

    var errorDescription: String? {
        switch self {
        case .notAFolderShare:
            return "That file is not a shared folder."
        case .folderNotFound:
            return "Open a folder first, then share it."
        case .missingPicture(let slug):
            return "The shared folder is damaged: the picture for “\(slug)” is missing."
        case .missingRecording(let slug):
            return "The shared folder is damaged: the recording for “\(slug)” is missing."
        case .pictureHashMismatch(let slug):
            return "The shared folder is damaged: the picture for “\(slug)” does not match."
        case .recordingHashMismatch(let slug):
            return "The shared folder is damaged: the recording for “\(slug)” does not match."
        }
    }
}

/// Counts and labels shown before sending or adding a shared folder.
struct FolderSharePreview: Equatable, Sendable {
    var folderName: String
    var buttonCount: Int
    var nestedFolderCount: Int
    var familyPhotoCount: Int
    var appPictureCount: Int
    var recordingCount: Int
    var pictureItems: [PictureItem]

    struct PictureItem: Equatable, Sendable, Identifiable {
        var id: String { slug }
        var slug: String
        var word: String
        var kind: FolderPictureKind
    }

    var summary: String {
        var parts: [String] = []
        parts.append(buttonCount == 1 ? "1 button" : "\(buttonCount) buttons")
        if nestedFolderCount == 1 {
            parts.append("1 folder inside")
        } else if nestedFolderCount > 1 {
            parts.append("\(nestedFolderCount) folders inside")
        }
        if familyPhotoCount == 1 {
            parts.append("1 family photo")
        } else if familyPhotoCount > 1 {
            parts.append("\(familyPhotoCount) family photos")
        }
        if appPictureCount == 1 {
            parts.append("1 picture made by the app")
        } else if appPictureCount > 1 {
            parts.append("\(appPictureCount) pictures made by the app")
        }
        if recordingCount == 1 {
            parts.append("1 recording")
        } else if recordingCount > 1 {
            parts.append("\(recordingCount) recordings")
        }
        return parts.joined(separator: ". ") + "."
    }
}

enum FolderShareIO {
    /// Collect the open folder and everything inside it. Pictures and recordings are
    /// included only when the matching option is on. Hashes are written so a damaged
    /// file is rejected before anything on the board changes.
    static func make(
        folderId: String,
        grouping: BoardGrouping,
        cards: [Card],
        cache: AssetCache,
        labels: [String: String],
        includeFamilyPhotos: Bool = true,
        includeAppPictures: Bool = true,
        includeRecordings: Bool = true
    ) throws -> FolderShare {
        let folders = tree(startingAt: folderId, in: grouping)
        guard let root = folders.first else { throw FolderShareError.folderNotFound }
        let memberSlugs = Set(folders.flatMap(\.memberSlugs))
        let cardList = cards.filter { memberSlugs.contains($0.slug) }
        let pictureKeys = memberSlugs.union(Set(folders.map(\.id)))

        var pictures: [String: Data] = [:]
        var pictureSHA: [String: String] = [:]
        var pictureKinds: [String: FolderPictureKind] = [:]
        var recordings: [String: Data] = [:]
        var recordingSHA: [String: String] = [:]

        for key in pictureKeys.sorted() {
            let url = cache.imageURL(for: key)
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
            let kind: FolderPictureKind = cache.isLocalImage(key) ? .familyPhoto : .appPicture
            pictureKinds[key] = kind
            let include = kind == .familyPhoto ? includeFamilyPhotos : includeAppPictures
            guard include else { continue }
            let sha = SyncPlanner.hash(data)
            pictures[sha] = data
            pictureSHA[key] = sha
        }

        if includeRecordings {
            for slug in memberSlugs.sorted() where cache.hasRecordedVoice(slug) {
                guard let data = cache.loadRecordedVoice(slug), !data.isEmpty else { continue }
                let sha = SyncPlanner.hash(data)
                recordings[sha] = data
                recordingSHA[slug] = sha
            }
        }

        let shareLabels = labels.filter { key, _ in memberSlugs.contains(key) || folders.contains(where: { $0.id == key }) }
        return FolderShare(
            folderName: root.name,
            folders: folders,
            cards: cardList,
            pictures: pictures,
            pictureSHA: pictureSHA,
            pictureKinds: pictureKinds,
            recordings: recordings,
            recordingSHA: recordingSHA,
            labels: shareLabels
        )
    }

    static func preview(_ share: FolderShare) -> FolderSharePreview {
        let rootName = share.folders.first?.name ?? share.folderName
        let words = Dictionary(uniqueKeysWithValues: share.cards.map { ($0.slug, $0.word) })
        let items = share.pictureKinds.keys.sorted().map { key in
            FolderSharePreview.PictureItem(
                slug: key,
                word: words[key] ?? share.folders.first(where: { $0.id == key })?.name ?? key,
                kind: share.pictureKinds[key] ?? .appPicture
            )
        }
        return FolderSharePreview(
            folderName: rootName,
            buttonCount: share.cards.count,
            nestedFolderCount: max(0, share.folders.count - 1),
            familyPhotoCount: share.pictureKinds.values.filter { $0 == .familyPhoto }.count,
            appPictureCount: share.pictureKinds.values.filter { $0 == .appPicture }.count,
            recordingCount: share.recordingSHA.count,
            pictureItems: items
        )
    }

    static func encode(_ share: FolderShare) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(share)
    }

    /// Decode and check every picture and recording hash. Nothing is written to the board here.
    static func decode(_ data: Data) throws -> FolderShare {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let share: FolderShare
        do {
            share = try decoder.decode(FolderShare.self, from: data)
        } catch {
            throw FolderShareError.notAFolderShare
        }
        guard share.format == FolderShare.format, !share.folders.isEmpty else {
            throw FolderShareError.notAFolderShare
        }
        try validate(share)
        return share
    }

    static func validate(_ share: FolderShare) throws {
        for (slug, sha) in share.pictureSHA {
            guard let data = share.pictures[sha] else { throw FolderShareError.missingPicture(slug) }
            if SyncPlanner.hash(data) != sha { throw FolderShareError.pictureHashMismatch(slug) }
        }
        for (slug, sha) in share.recordingSHA {
            guard let data = share.recordings[sha] else { throw FolderShareError.missingRecording(slug) }
            if SyncPlanner.hash(data) != sha { throw FolderShareError.recordingHashMismatch(slug) }
        }
    }

    static func fileName(for folderName: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let slug = String(folderName.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        let cleaned = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let name = cleaned.isEmpty ? "folder" : cleaned
        return "HopesVoice-\(name).json"
    }

    /// The shared root has a nil parent in the file. Nested folders keep their parent ids.
    static func tree(startingAt folderId: String, in grouping: BoardGrouping) -> [BoardFolder] {
        guard var root = grouping.folder(id: folderId) else { return [] }
        root.parentId = nil
        var out = [root]
        var queue = [folderId]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for child in grouping.folders(parentId: current) {
                out.append(child)
                queue.append(child.id)
            }
        }
        return out
    }

    /// Write a shared folder to a temp file for the system share sheet.
    static func writeTemporaryFile(_ share: FolderShare) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(for: share.folderName))
        try encode(share).write(to: url, options: .atomic)
        return url
    }
}

/// Folders added from a share, kept beside the board snapshot so a later server refresh cannot drop them.
struct AddedFolderShareStore: Codable, Equatable, Sendable {
    var folders: [BoardFolder] = []
    var cards: [Card] = []
    var labels: [String: String] = [:]
}
