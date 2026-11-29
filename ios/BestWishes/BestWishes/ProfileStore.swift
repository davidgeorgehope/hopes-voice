import Foundation
import Observation

/// One kid's setup on this device. The first two profiles keep the original
/// identities ("Child 1" / "Child 2") so saved keys and `-Profile` still work.
struct KidProfile: Hashable, Identifiable, Codable, Sendable {
    /// Stable filesystem and sync id (`child1`, `child2`, `p-…`).
    var id: String

    var fileKey: String { id }
    /// Default on-screen name when the caregiver has not set a label.
    var displayName: String { rawValue }

    /// Value stored in UserDefaults and used in `-Profile` / accessibility for the first two profiles.
    var rawValue: String {
        switch id {
        case "child1": return "Child 1"
        case "child2": return "Child 2"
        default: return id
        }
    }

    static let child1 = KidProfile(id: "child1")
    static let child2 = KidProfile(id: "child2")
    /// Profiles every new device starts with.
    static let builtins: [KidProfile] = [.child1, .child2]

    init(id: String) { self.id = id }

    init?(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "Child 1", "child1": self.id = "child1"
        case "Child 2", "child2": self.id = "child2"
        default:
            guard trimmed.hasPrefix("p-") else { return nil }
            self.id = trimmed
        }
    }
}

enum DeleteProfileError: Error, Equatable {
    /// A family always keeps at least one profile.
    case lastProfile
}

/// Active kid profile, the list of profiles, and which one opens at launch.
@Observable
final class ProfileStore {
    static let defaultsKey = "bestwishes.activeProfile"
    static let catalogKey = "bestwishes.profiles"
    static let launchKey = "bestwishes.launchProfile"
    /// Longest caregiver label, in characters, after trimming.
    static let maxDisplayNameLength = 24

    private(set) var profiles: [KidProfile]
    private(set) var active: KidProfile
    /// Profile that should be showing when the app next launches. Nil means "last one used".
    private(set) var launchProfileID: String?
    /// Custom labels keyed by `KidProfile.fileKey`. A missing entry uses `rawValue`.
    private(set) var displayNames: [String: String]
    private let defaults: UserDefaults

    var activeName: String { displayName(for: active) }
    var launchProfile: KidProfile? {
        guard let launchProfileID else { return nil }
        return profiles.first { $0.id == launchProfileID }
    }

    static func nameKey(for profile: KidProfile) -> String {
        "bestwishes.profileName.\(profile.fileKey)"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let catalog = Self.loadCatalog(defaults: defaults)
        self.profiles = catalog
        self.displayNames = Self.loadDisplayNames(defaults: defaults, profiles: catalog)
        self.launchProfileID = Self.loadLaunchID(defaults: defaults, profiles: catalog)
        if let launch = Self.resolve(Self.loadLaunchID(defaults: defaults, profiles: catalog), in: catalog) {
            self.active = launch
        } else if let stored = defaults.string(forKey: Self.defaultsKey),
                  let profile = Self.resolve(stored, in: catalog) {
            self.active = profile
        } else {
            self.active = catalog.first ?? .child1
        }
    }

    func displayName(for profile: KidProfile) -> String {
        displayNames[profile.fileKey] ?? profile.rawValue
    }

    /// Trim, drop a blank, and cap the length. A blank removes the saved label.
    func setDisplayName(_ name: String, for profile: KidProfile) {
        let key = Self.nameKey(for: profile)
        if let normalized = Self.normalizedDisplayName(name) {
            displayNames[profile.fileKey] = normalized
            defaults.set(normalized, forKey: key)
        } else {
            displayNames.removeValue(forKey: profile.fileKey)
            defaults.removeObject(forKey: key)
        }
    }

    static func normalizedDisplayName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxDisplayNameLength))
    }

    func isLaunchProfile(_ profile: KidProfile) -> Bool {
        if let launchProfileID { return launchProfileID == profile.id }
        return false
    }

    func setLaunchProfile(_ profile: KidProfile) {
        guard profiles.contains(profile) else { return }
        launchProfileID = profile.id
        defaults.set(profile.rawValue, forKey: Self.launchKey)
    }

    /// A new empty profile (default settings), named Child 3, Child 4, …
    @discardableResult
    func addProfile(named name: String? = nil) -> KidProfile {
        let label = Self.normalizedDisplayName(name ?? nextDefaultName()) ?? nextDefaultName()
        let profile = KidProfile(id: "p-" + UUID().uuidString.lowercased())
        profiles.append(profile)
        setDisplayName(label, for: profile)
        persistCatalog()
        return profile
    }

    /// Copy of buttons, folders, settings, recents and the rest of this profile's files, with a new name.
    @discardableResult
    func duplicate(
        _ source: KidProfile,
        cache: AssetCache,
        grid: GridLayout
    ) -> KidProfile {
        let copy = addProfile(named: copyName(of: source))
        cache.copyProfileFiles(from: source, to: copy)
        if let photo = cache.loadProfilePhoto(for: source) {
            cache.saveProfilePhoto(photo, for: copy)
        }
        if defaults.object(forKey: GridLayout.columnsKey(for: source)) != nil {
            defaults.set(defaults.integer(forKey: GridLayout.columnsKey(for: source)), forKey: GridLayout.columnsKey(for: copy))
        }
        if defaults.object(forKey: GridLayout.rowsKey(for: source)) != nil {
            defaults.set(defaults.integer(forKey: GridLayout.rowsKey(for: source)), forKey: GridLayout.rowsKey(for: copy))
        }
        return copy
    }

    /// Remove a profile's files. The last profile cannot be deleted. If it was active, switch to another.
    func delete(
        _ profile: KidProfile,
        cache: AssetCache,
        overlay store: CardStore,
        grid: GridLayout
    ) throws {
        guard profiles.count > 1 else { throw DeleteProfileError.lastProfile }
        guard let index = profiles.firstIndex(of: profile) else { return }
        cache.removeProfileFiles(for: profile)
        defaults.removeObject(forKey: Self.nameKey(for: profile))
        defaults.removeObject(forKey: GridLayout.columnsKey(for: profile))
        defaults.removeObject(forKey: GridLayout.rowsKey(for: profile))
        displayNames.removeValue(forKey: profile.fileKey)
        profiles.remove(at: index)
        if launchProfileID == profile.id {
            launchProfileID = nil
            defaults.removeObject(forKey: Self.launchKey)
        }
        persistCatalog()
        if active == profile, let next = profiles.first {
            switchTo(next, overlay: store, grid: grid)
        }
    }

    /// Same path the caregiver switcher uses. Reloads per-profile overlays
    /// (hide, order, labels, recents, grid, folder path, strip) without refetching the server board.
    func switchTo(_ profile: KidProfile, overlay store: CardStore, grid: GridLayout) {
        guard profile != active else { return }
        guard profiles.contains(profile) else { return }
        active = profile
        defaults.set(profile.rawValue, forKey: Self.defaultsKey)
        store.switchToProfile(profile)
        grid.applyProfile(profile)
    }

    /// Launch-arg hook `-Profile 'Child 1'|'Child 2'` calls the same switcher as the UI.
    func applyLaunchArguments(
        _ arguments: [String] = ProcessInfo.processInfo.arguments,
        overlay store: CardStore,
        grid: GridLayout
    ) {
        if let idx = arguments.firstIndex(of: "-Profile"),
           arguments.indices.contains(idx + 1),
           let profile = resolve(arguments[idx + 1]) {
            if profile != active {
                switchTo(profile, overlay: store, grid: grid)
            }
        }
        if let idx = arguments.firstIndex(of: "-LaunchProfile"),
           arguments.indices.contains(idx + 1),
           let profile = resolve(arguments[idx + 1]) {
            setLaunchProfile(profile)
        }
    }

    func resolve(_ raw: String) -> KidProfile? {
        Self.resolve(raw, in: profiles)
    }

    /// After a backup restore, make sure every saved profile id is in the list.
    static func register(fileKeys: [String], defaults: UserDefaults = .standard) {
        var ids = loadCatalogIDs(defaults: defaults)
        for key in fileKeys where !ids.contains(key) {
            ids.append(key)
        }
        defaults.set(ids, forKey: catalogKey)
    }

    private func nextDefaultName() -> String {
        let used = Set(profiles.map { displayName(for: $0) })
        var number = 1
        while used.contains("Child \(number)") { number += 1 }
        return "Child \(number)"
    }

    private func copyName(of source: KidProfile) -> String {
        let base = "Copy of \(displayName(for: source))"
        return String(base.prefix(Self.maxDisplayNameLength))
    }

    private func persistCatalog() {
        defaults.set(profiles.map(\.id), forKey: Self.catalogKey)
    }

    private static func loadCatalog(defaults: UserDefaults) -> [KidProfile] {
        let ids = loadCatalogIDs(defaults: defaults)
        let list = ids.map { KidProfile(id: $0) }
        return list.isEmpty ? KidProfile.builtins : list
    }

    private static func loadCatalogIDs(defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: catalogKey) ?? KidProfile.builtins.map(\.id)
    }

    private static func loadDisplayNames(defaults: UserDefaults, profiles: [KidProfile]) -> [String: String] {
        var names: [String: String] = [:]
        for profile in profiles {
            guard let stored = defaults.string(forKey: nameKey(for: profile)),
                  let normalized = normalizedDisplayName(stored) else { continue }
            names[profile.fileKey] = normalized
        }
        return names
    }

    private static func loadLaunchID(defaults: UserDefaults, profiles: [KidProfile]) -> String? {
        guard let stored = defaults.string(forKey: launchKey) else { return nil }
        return resolve(stored, in: profiles)?.id
    }

    private static func resolve(_ raw: String?, in profiles: [KidProfile]) -> KidProfile? {
        guard let raw else { return nil }
        if let match = profiles.first(where: { $0.id == raw || $0.rawValue == raw }) {
            return match
        }
        return KidProfile(rawValue: raw).flatMap { candidate in
            profiles.contains(candidate) ? candidate : nil
        }
    }
}
