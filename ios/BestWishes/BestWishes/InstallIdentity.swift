import Foundation

/// Anonymous ID for this app install, sent on every request as `X-Install-ID` so the server can
/// keep this install's board separate from everyone else's. It is a random UUID made on first
/// launch and kept in UserDefaults. It is not tied to the person, Apple ID, or device.
///
/// Installs that already had a board before per-install boards also send `X-Board-Seed: legacy`,
/// so the server starts them from a copy of the board they were already using. New installs
/// start from the starter words (bundled, so they work offline on first launch too).
struct InstallIdentity: Equatable, Sendable {
    enum Seed: String, Sendable {
        /// Upgraded from a build that used the one shared board: keep that board.
        case legacy
        /// A brand-new install: the 36 starter words.
        case starter
    }

    static let idKey = "hv.installID"
    static let seedKey = "hv.boardSeed"
    /// UI tests set this (`legacy`) so they keep running against the shared demo board.
    static let testSeedEnvironmentKey = "HV_TEST_BOARD_SEED"

    let id: String
    let seed: Seed

    var headers: [String: String] {
        var headers = ["X-Install-ID": id]
        if seed == .legacy { headers["X-Board-Seed"] = "legacy" }
        return headers
    }

    /// Resolved once per launch, before anything else touches the on-device cache.
    static let shared: InstallIdentity = resolve()

    static func resolve(
        defaults: UserDefaults = .standard,
        cacheRoot: URL = AssetCache.defaultRootURL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> InstallIdentity {
        let stored: InstallIdentity
        if let id = defaults.string(forKey: idKey), !id.isEmpty {
            // A saved ID without a seed came from an install that already had it; keep its board.
            let seed = Seed(rawValue: defaults.string(forKey: seedKey) ?? "") ?? .legacy
            stored = InstallIdentity(id: id, seed: seed)
        } else {
            let seed: Seed = hasExistingBoard(defaults: defaults, cacheRoot: cacheRoot, fileManager: fileManager) ? .legacy : .starter
            stored = InstallIdentity(id: UUID().uuidString, seed: seed)
            defaults.set(stored.id, forKey: idKey)
            defaults.set(stored.seed.rawValue, forKey: seedKey)
        }
        if environment[testSeedEnvironmentKey] == Seed.legacy.rawValue, stored.seed != .legacy {
            // A separate server board for test runs, so it never mixes with the starter one.
            return InstallIdentity(id: stored.id + "-legacy", seed: .legacy)
        }
        return stored
    }

    /// True when this install already saved anything: a board snapshot, pictures, an imported
    /// board, settings, or profiles. Runs before the first write of this launch.
    static func hasExistingBoard(defaults: UserDefaults, cacheRoot: URL, fileManager: FileManager = .default) -> Bool {
        let contents = (try? fileManager.contentsOfDirectory(atPath: cacheRoot.path)) ?? []
        if contents.contains(where: { !$0.hasPrefix(".") }) { return true }
        let knownKeys = [ProfileStore.defaultsKey, ProfileStore.launchKey]
        return knownKeys.contains { defaults.object(forKey: $0) != nil }
    }
}
