import CryptoKit
import Foundation
import os

/// One Kokoro voice a caregiver can pick.
nonisolated struct KokoroVoiceInfo: Equatable, Sendable {
    let key: String        // file and model name, e.g. "af_heart"
    let name: String       // shown in Settings
    var id: String { KokoroSupport.voiceIdPrefix + key }
}

nonisolated enum KokoroAvailability: Equatable, Sendable {
    case available
    case modelNotInstalled
    case lowMemory
}

nonisolated enum KokoroSupport {
    static let engineId = "kokoro"
    static let voiceIdPrefix = "kokoro:"

    /// The three voices that ship in the app (Kokoro-82M voice packs, Apache-2.0).
    static let voices: [KokoroVoiceInfo] = [
        KokoroVoiceInfo(key: "af_heart", name: "Heart"),
        KokoroVoiceInfo(key: "af_bella", name: "Bella"),
        KokoroVoiceInfo(key: "am_michael", name: "Michael"),
    ]

    /// About 4 GB class devices and up. Generating speech peaked near 0.8 GB in measurement, and the
    /// model is only loaded after a caregiver opts in. `physicalMemory` reports a little under the
    /// marketing size, so the line sits at 3.5 GB.
    static let minimumPhysicalMemory: UInt64 = 3_500_000_000

    static func availability(
        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
        modelInstalled: Bool
    ) -> KokoroAvailability {
        if physicalMemory < minimumPhysicalMemory { return .lowMemory }
        return modelInstalled ? .available : .modelNotInstalled
    }

    static var currentAvailability: KokoroAvailability {
        availability(modelInstalled: KokoroModelStore.isInstalled)
    }

    static func isKokoroVoiceId(_ id: String) -> Bool { id.hasPrefix(voiceIdPrefix) }

    static func voiceKey(fromId id: String) -> String {
        isKokoroVoiceId(id) ? String(id.dropFirst(voiceIdPrefix.count)) : id
    }

    /// Kokoro speed for the app's rate setting (1.0 = normal), kept in the model's useful range.
    static func speed(forRate rate: Double) -> Double {
        let value = max(0.5, min(rate * 0.95, 1.5))
        return (value * 100).rounded() / 100
    }
}

/// Where the Kokoro model file lives and how it gets there. The ~92 MB int8 model is not in git and
/// not in the app download: a caregiver opts in from Settings, the file is checked against a pinned
/// SHA-256, and after that everything is offline.
nonisolated enum KokoroModelStore {
    static let fileName = "kokoro-v1.0.int8.onnx"
    static let sha256 = "6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb"
    static let expectedBytes: Int64 = 92_361_271
    static let downloadURL = URL(string:
        "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.int8.onnx")!

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kokoro", isDirectory: true)
    }

    static var modelURL: URL { directory.appendingPathComponent(fileName) }

    static var isInstalled: Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: modelURL.path)[.size] as? Int64) ?? 0
        return size == expectedBytes
    }

    static func fileSHA256(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4_000_000), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Installs a downloaded file after checking it. Throws and removes it on a mismatch.
    static func install(downloadedFile: URL) throws {
        guard try fileSHA256(at: downloadedFile) == sha256 else {
            try? FileManager.default.removeItem(at: downloadedFile)
            throw SpeechEngineError.unavailable("The downloaded voice file did not match, so it was discarded.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: modelURL)
        try FileManager.default.moveItem(at: downloadedFile, to: modelURL)
        var url = modelURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func remove() {
        try? FileManager.default.removeItem(at: modelURL)
        KokoroRuntime.reset()
    }
}
