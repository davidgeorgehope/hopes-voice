import SwiftUI
import UIKit

/// Wrapper so a pending import can drive a sheet.
struct PendingFolderShare: Identifiable {
    let id = UUID()
    let share: FolderShare
}

private struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Review what is in the folder, choose photos and recordings, then open the system share sheet.
struct FolderShareReviewSheet: View {
    let store: CardStore
    @Environment(\.dismiss) private var dismiss
    @State private var includeFamilyPhotos = true
    @State private var includeAppPictures = true
    @State private var includeRecordings = true
    @State private var shareFile: ShareFile?
    @State private var errorText: String?

    private var preview: FolderSharePreview? {
        (try? store.makeFolderShare()) .map(FolderShareIO.preview)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let preview {
                        Text(preview.folderName)
                            .font(.system(.title2, design: .rounded).weight(.heavy))
                            .accessibilityIdentifier("folderShareName")
                        Text(preview.summary)
                            .font(.system(.body, design: .rounded))
                            .accessibilityIdentifier("folderShareSummary")
                        Text("Family photos are pictures you added. Pictures made by the app came from this app, not from your camera.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(.secondary)
                        Toggle("Include family photos", isOn: $includeFamilyPhotos)
                            .accessibilityIdentifier("folderShareIncludeFamily")
                        Toggle("Include pictures made by the app", isOn: $includeAppPictures)
                            .accessibilityIdentifier("folderShareIncludeApp")
                        Toggle("Include recordings", isOn: $includeRecordings)
                            .accessibilityIdentifier("folderShareIncludeRecordings")
                        if !preview.pictureItems.isEmpty {
                            Text("Pictures")
                                .font(.system(.headline, design: .rounded).weight(.heavy))
                            ForEach(preview.pictureItems.prefix(12)) { item in
                                HStack {
                                    Text(item.word)
                                    Spacer()
                                    Text(item.kind.title)
                                        .foregroundStyle(.secondary)
                                }
                                .font(.system(.body, design: .rounded))
                                .accessibilityIdentifier("folderSharePicture-\(item.slug)")
                            }
                        }
                    } else {
                        Text("Open a folder first, then share it.")
                    }
                    if let errorText {
                        Text(errorText)
                            .foregroundStyle(.red)
                            .font(.system(.body, design: .rounded))
                    }
                    Button {
                        shareTapped()
                    } label: {
                        Text("Share")
                            .font(.system(.headline, design: .rounded).weight(.heavy))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("folderShareShare")
                    .disabled(preview == nil)
                    Button("Cancel", role: .cancel) { dismiss() }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("folderShareCancel")
                }
                .padding(20)
            }
            .navigationTitle("Share this folder")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folderShareReview")
        .sheet(item: $shareFile) { item in
            ActivityShareSheet(url: item.url)
        }
    }

    private func shareTapped() {
        errorText = nil
        do {
            let share = try store.makeFolderShare(
                includeFamilyPhotos: includeFamilyPhotos,
                includeAppPictures: includeAppPictures,
                includeRecordings: includeRecordings
            )
            shareFile = ShareFile(url: try FolderShareIO.writeTemporaryFile(share))
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// Confirm adding a shared folder. The board does not change until the caregiver taps Add.
struct FolderShareImportSheet: View {
    let share: FolderShare
    let profileName: String
    let onAdd: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var preview: FolderSharePreview { FolderShareIO.preview(share) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Add “\(preview.folderName)” to \(profileName)’s board?")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .accessibilityIdentifier("folderShareImportTitle")
                Text(preview.summary)
                    .font(.system(.body, design: .rounded))
                    .accessibilityIdentifier("folderShareImportSummary")
                if preview.familyPhotoCount + preview.appPictureCount > 0 {
                    Text("Family photos came from the sender’s device. Pictures made by the app were not taken by that family.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    onAdd()
                    dismiss()
                } label: {
                    Text("Add this folder")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("folderShareAdd")
                Button("Cancel", role: .cancel) { dismiss() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("folderShareImportCancel")
            }
            .padding(20)
            .navigationTitle("Add a folder")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folderShareImport")
    }
}

/// System share sheet (AirDrop, Messages, Mail, Files).
struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
