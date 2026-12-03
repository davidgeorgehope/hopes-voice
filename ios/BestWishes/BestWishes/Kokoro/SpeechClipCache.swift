import CryptoKit
import Foundation

/// On-disk cache of synthesized clips, one small WAV per (engine, voice, speed, text).
/// Taps play from here instantly. The text is normalized the same way the speaker does it
/// before it is hashed, so a lone pronoun "I" and "eye" share one clip and the "capital I"
/// problem cannot come back through the cache.
nonisolated final class SpeechClipCache: @unchecked Sendable {
    static let shared = SpeechClipCache(directory: FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SpeechClips", isDirectory: true))

    /// A lone pronoun I is spoken as the word "eye" (same phonemes), never as a letter name.
    static let pronounIWord = "eye"
    static let keyVersion = "v1"

    let directory: URL
    let maxBytes: Int
    private let lock = NSLock()

    init(directory: URL, maxBytes: Int = 150_000_000) {
        self.directory = directory
        self.maxBytes = maxBytes
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Text exactly as the engine will say it.
    static func spokenText(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == "I" ? pronounIWord : trimmed
    }

    static func key(engine: String, voice: String, speed: Double, text: String) -> String {
        let speedPart = String(format: "%.2f", speed)
        let material = [keyVersion, engine, voice, speedPart, spokenText(for: text)].joined(separator: "|")
        return SHA256.hash(data: Data(material.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func url(forKey key: String) -> URL {
        directory.appendingPathComponent(key + ".wav")
    }

    /// The cached clip, or nil. A zero-length or unreadable file counts as a miss.
    func existing(forKey key: String) -> URL? {
        let url = url(forKey: key)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return size > 44 ? url : nil
    }

    @discardableResult
    func store(_ clip: SynthesizedClip, forKey key: String) -> URL? {
        let url = url(forKey: key)
        let data = Self.wav(from: clip)
        lock.lock(); defer { lock.unlock() }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        prune()
        return url
    }

    /// Oldest clips go first once the folder passes its size limit. Caller holds the lock.
    private func prune() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        var entries = files.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        guard total > maxBytes else { return }
        entries.sort { $0.2 < $1.2 }
        for entry in entries where total > maxBytes * 3 / 4 {
            try? FileManager.default.removeItem(at: entry.0)
            total -= entry.1
        }
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    var fileCount: Int {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.count ?? 0
    }

    // MARK: WAV

    /// 16-bit mono PCM WAV.
    static func wav(from clip: SynthesizedClip) -> Data {
        var pcm = Data(capacity: clip.samples.count * 2)
        for sample in clip.samples {
            let clamped = max(-1, min(1, sample))
            var value = Int16(clamped * 32767).littleEndian
            withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
        }
        var header = Data()
        func put32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { header.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { header.append(contentsOf: $0) } }
        header.append(contentsOf: Array("RIFF".utf8)); put32(UInt32(36 + pcm.count))
        header.append(contentsOf: Array("WAVE".utf8))
        header.append(contentsOf: Array("fmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(clip.sampleRate)); put32(UInt32(clip.sampleRate * 2)); put16(2); put16(16)
        header.append(contentsOf: Array("data".utf8)); put32(UInt32(pcm.count))
        return header + pcm
    }
}
