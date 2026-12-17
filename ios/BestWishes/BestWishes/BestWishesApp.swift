import SwiftUI

@main
struct BestWishesApp: App {
    @State private var profiles: ProfileStore
    @State private var store: CardStore
    @State private var sync: SyncCoordinator

    init() {
        // First, before anything writes to the cache: decide whether this is an upgrade
        // (keep the board it already had) or a new install (starter words).
        _ = InstallIdentity.shared
        let profiles = ProfileStore()
        let store = CardStore(
            api: APIClient.fromLaunchArguments(),
            profile: profiles.active
        )
        _profiles = State(initialValue: profiles)
        _store = State(initialValue: store)
        let sync = SyncCoordinator(store: store)
        sync.knownProfiles = { profiles.profiles }
        _sync = State(initialValue: sync)
        // Start with the process, not with the first view, so a slow first draw cannot delay sync.
        sync.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store, profiles: profiles, sync: sync)
                .statusBarHidden(true)
                .onAppear { UpsideDownPortrait.start() }
        }
    }
}
