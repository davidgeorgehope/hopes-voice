import Foundation

/// The 36 starter words (pictures and voices) shipped inside the app, so a brand-new install
/// shows a full, talking board on first launch even with no internet. The server's starter
/// board uses the same slugs and URLs, so the first online refresh just confirms it.
enum StarterPack {
    static let folderName = "StarterPack"
    static let boardFileName = "starter-board.json"

    static func directory(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: folderName, withExtension: nil)
    }

    static func board(in bundle: Bundle = .main) -> BoardResponse? {
        guard let dir = directory(in: bundle),
              let data = try? Data(contentsOf: dir.appendingPathComponent(boardFileName)) else { return nil }
        return try? JSONDecoder().decode(BoardResponse.self, from: data)
    }

    /// Copy each word's bundled picture and voice into the cache, without replacing a file
    /// that is already there. Returns the slugs that now have both.
    @discardableResult
    static func installAssets(for board: BoardResponse, into cache: AssetCache, bundle: Bundle = .main) -> [String] {
        guard let dir = directory(in: bundle) else { return [] }
        let fm = FileManager.default
        var ready: [String] = []
        defer { FileFacts.shared.invalidate() }
        for item in board.items where item.kind == .word {
            let image = dir.appendingPathComponent("\(item.slug).png")
            let audio = dir.appendingPathComponent("\(item.slug).mp3")
            guard fm.fileExists(atPath: image.path), fm.fileExists(atPath: audio.path) else { continue }
            try? fm.createDirectory(at: cache.directory(for: item.slug), withIntermediateDirectories: true)
            if !cache.hasImage(item.slug) { try? fm.copyItem(at: image, to: cache.imageURL(for: item.slug)); FileFacts.shared.invalidate() }
            if !cache.hasAudio(item.slug) { try? fm.copyItem(at: audio, to: cache.audioURL(for: item.slug)); FileFacts.shared.invalidate() }
            if cache.hasImage(item.slug), cache.hasAudio(item.slug) { ready.append(item.slug) }
        }
        return ready
    }
}
