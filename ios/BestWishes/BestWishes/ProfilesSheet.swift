import PhotosUI
import SwiftUI
import UIKit

/// Caregiver list of profiles: add, duplicate, delete, choose who opens at launch, and a photo.
struct ProfilesSheet: View {
    @Bindable var profiles: ProfileStore
    var store: CardStore
    var grid: GridLayout
    var onExportBackup: () -> Void
    var onClose: () -> Void
    var onSwitch: () -> Void

    @State private var pendingDelete: KidProfile?
    @State private var photoProfile: KidProfile?
    @State private var photoItem: PhotosPickerItem?
    @State private var editingID: String?
    @State private var draftName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(profiles.profiles) { profile in
                        profileRow(profile)
                    }
                    Button {
                        let added = profiles.addProfile()
                        profiles.switchTo(added, overlay: store, grid: grid)
                        onSwitch()
                    } label: {
                        Label("Add profile", systemImage: "plus")
                            .font(.system(.title3, design: .rounded).weight(.heavy))
                            .foregroundStyle(Theme.cream)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.slate))
                    }
                    .accessibilityIdentifier("addProfile")
                }
                .padding(20)
            }
            .background(Theme.cream)
            .navigationTitle("Profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onClose)
                        .fontWeight(.heavy)
                        .accessibilityIdentifier("closeProfiles")
                }
            }
            .confirmationDialog(
                "Delete \(pendingDelete.map { profiles.displayName(for: $0) } ?? "this profile")?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Export a backup first") {
                    onExportBackup()
                }
                Button("Delete", role: .destructive) {
                    if let profile = pendingDelete {
                        try? profiles.delete(profile, cache: store.cache, overlay: store, grid: grid)
                        onSwitch()
                    }
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            } message: {
                Text("This profile’s words, folders and settings will be removed from this device. A family always keeps at least one profile.")
            }
            .photosPicker(isPresented: Binding(
                get: { photoProfile != nil },
                set: { if !$0 { photoProfile = nil } }
            ), selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item, let profile = photoProfile else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        store.cache.saveProfilePhoto(data, for: profile)
                    }
                    photoItem = nil
                    photoProfile = nil
                }
            }
        }
        .accessibilityIdentifier("profilesSheet")
    }

    private func profileRow(_ profile: KidProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button {
                    photoProfile = profile
                } label: {
                    profilePhoto(profile)
                }
                .accessibilityLabel("Photo for \(profiles.displayName(for: profile))")
                .accessibilityIdentifier("profilePhoto-\(profile.fileKey)")

                if editingID == profile.id {
                    TextField("Name", text: $draftName)
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit { finishRename(profile) }
                        .accessibilityIdentifier("profileNameField")
                } else {
                    Button {
                        profiles.switchTo(profile, overlay: store, grid: grid)
                        onSwitch()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profiles.displayName(for: profile))
                                .font(.system(.title2, design: .rounded).weight(.heavy))
                                .foregroundStyle(Theme.ink)
                            if profiles.active == profile {
                                Text("On now")
                                    .font(.system(.caption, design: .rounded).weight(.bold))
                                    .foregroundStyle(Theme.coral)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profileRow-\(profile.fileKey)")
                }

                if profiles.active == profile {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Theme.coral)
                        .accessibilityHidden(true)
                }
            }

            Toggle("Opens at launch", isOn: Binding(
                get: { profiles.isLaunchProfile(profile) },
                set: { if $0 { profiles.setLaunchProfile(profile) } }
            ))
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .tint(Theme.coral)
            .accessibilityIdentifier("launchProfile-\(profile.fileKey)")

            HStack(spacing: 8) {
                Button("Rename") {
                    draftName = profiles.displayName(for: profile)
                    editingID = profile.id
                }
                .accessibilityIdentifier("renameProfile-\(profile.fileKey)")
                Button("Duplicate") {
                    let copy = profiles.duplicate(profile, cache: store.cache, grid: grid)
                    profiles.switchTo(copy, overlay: store, grid: grid)
                    onSwitch()
                }
                .accessibilityIdentifier("duplicateProfile-\(profile.fileKey)")
                Button("Delete", role: .destructive) {
                    pendingDelete = profile
                }
                .disabled(profiles.profiles.count < 2)
                .accessibilityIdentifier("deleteProfile-\(profile.fileKey)")
            }
            .font(.system(.headline, design: .rounded).weight(.heavy))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(profiles.active == profile ? Theme.coral : Theme.cardStroke, lineWidth: profiles.active == profile ? 4 : 2)
        )
    }

    private func profilePhoto(_ profile: KidProfile) -> some View {
        let image = store.cache.loadProfilePhoto(for: profile).flatMap { UIImage(data: $0) }
        return ZStack {
            Circle().fill(Theme.slate.opacity(0.15))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initial(for: profile))
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.slate)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.cardStroke, lineWidth: 2))
    }

    private func initial(for profile: KidProfile) -> String {
        let name = profiles.displayName(for: profile)
        return String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }

    private func finishRename(_ profile: KidProfile) {
        if let name = ProfileStore.normalizedDisplayName(draftName) {
            profiles.setDisplayName(name, for: profile)
        }
        editingID = nil
    }
}
