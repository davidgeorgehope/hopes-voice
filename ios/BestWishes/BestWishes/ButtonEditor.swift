import PhotosUI
import SwiftUI
import UIKit

enum ButtonImageChoice: Equatable {
    case keep
    case generate
    case photo(UIImage)
    /// A picture we already have, found with Find picture.
    case library(slug: String, image: UIImage)
    /// A previous generated picture already paid for, picked from history.
    case history(revision: Int, image: UIImage)
}

/// Caregiver draft for a new or existing board button. Saved in one shot from the sheet.
struct ButtonEditorDraft: Equatable, Identifiable {
    var id: String { existingID ?? "new-\(coord.row)-\(coord.col)" }

    var existingID: String?
    var coord: GridCoord
    var kind: ButtonKind
    var label: String
    var speak: String
    var backgroundHex: String
    var borderHex: String
    var imageChoice: ButtonImageChoice
    var currentImage: UIImage?
    /// For a folder button, the board to open. Nil means create a new folder named `label`.
    var folderLinkID: String?
    /// Hidden buttons keep their seat and their edits but stay off the child's board.
    var isHidden: Bool = false
    /// Shown, coming soon (dimmed, no tap), or hidden. Preferred over `isHidden`.
    var visibility: ButtonVisibility = .shown
    /// Optional meaning for a generated picture, e.g. "able to" for "can".
    var hint: String = ""
    /// How a photo is framed in the square button (zoom and drag in the editor preview).
    var photoCrop = PhotoCrop()
    /// After the child chooses this word. Nil means use the Settings default.
    var afterWord: AfterWord? = nil
    /// Optional hold follow-up. Nil (off) keeps the usual word-forms hold.
    var holdAfterWord: AfterWord? = nil
    /// A new recording to save with this button. Nil means leave the current one alone.
    var recordedVoiceData: Data? = nil
    var removeRecordedVoice: Bool = false
    /// True when this button already has a caregiver recording (for the editor mark).
    var hasRecordedVoice: Bool = false
    /// Nil means follow Settings › Show on buttons.
    var contentMode: ButtonContentMode? = nil

    var isNew: Bool { existingID == nil }

    var trimmedLabel: String {
        label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedSpeak: String {
        let speak = speak.trimmingCharacters(in: .whitespacesAndNewlines)
        return speak.isEmpty ? trimmedLabel : speak
    }

    var canSave: Bool { !trimmedLabel.isEmpty }

    static func blank(at coord: GridCoord) -> ButtonEditorDraft {
        ButtonEditorDraft(
            existingID: nil,
            coord: coord,
            kind: .word,
            label: "",
            speak: "",
            backgroundHex: CellStyle.default.backgroundHex,
            borderHex: CellStyle.default.borderHex,
            imageChoice: .generate,
            currentImage: nil,
            folderLinkID: nil
        )
    }
}

struct ButtonEditorSheet: View {
    @Binding var draft: ButtonEditorDraft
    var availableFolders: [(id: String, name: String)] = []
    /// Tiny folder pictures for the After this word menu.
    var folderImages: [String: UIImage] = [:]
    var defaultAfterWordLabel: String = "Same as Settings"
    var isBusy: Bool = false
    var errorMessage: String? = nil
    var onSave: () -> Void
    var onCancel: () -> Void
    var onDelete: (() -> Void)? = nil
    var pictureLibrary: PictureLibrary? = nil
    var api: APIClient? = nil

    @State private var photoItem: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var photoFromCamera = false
    @State private var previousPictures: [(revision: Int, image: UIImage)] = []
    @StateObject private var recorder = VoiceRecorder()

    private var isPhoto: Bool {
        if case .photo = draft.imageChoice { return true }
        return false
    }
    @State private var showingPictureSearch = false
    @Environment(\.boardChrome) private var chrome

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    typePicker
                    field("Label", text: $draft.label, identifier: "editorLabel")
                        .onChange(of: draft.label) { oldValue, newValue in
                            if draft.speak.isEmpty || draft.speak == oldValue {
                                draft.speak = newValue
                            }
                        }
                    field("Spoken text", text: $draft.speak, identifier: "editorSpeak", prompt: "Defaults to the label")
                    if draft.kind == .word {
                        recordedVoiceSection
                    }
                    pictureSection
                    displaySection
                    colorSection
                    if draft.kind == .word {
                        afterWordSection
                    }
                    if draft.kind == .folder, !availableFolders.isEmpty {
                        folderLinkSection
                    }
                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.coral)
                            .accessibilityIdentifier("editorError")
                    }
                    if !draft.isNew {
                        visibilityToggle
                        editorDangerActions
                    }
                }
                .padding(20)
            }
            .background(Theme.board.ignoresSafeArea())
            .navigationTitle(draft.isNew ? "Add button" : "Edit button")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .accessibilityIdentifier("editorCancel")
                        .disabled(isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isBusy ? "Saving…" : "Save", action: onSave)
                        .disabled(!draft.canSave || isBusy)
                        .accessibilityIdentifier("editorSave")
                }
            }
        }
        .sheet(isPresented: $showingPictureSearch) {
            if let pictureLibrary {
                PictureSearchSheet(
                    library: pictureLibrary,
                    initialQuery: draft.trimmedLabel,
                    onPick: { card, image in
                        draft.imageChoice = .library(slug: card.slug, image: image)
                        draft.currentImage = image
                        if draft.trimmedLabel.isEmpty {
                            draft.label = card.word
                        }
                        showingPictureSearch = false
                    },
                    onCancel: { showingPictureSearch = false }
                )
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraSheet(
                onPhoto: { image, framed in
                    usePhoto(image, crop: framed, fromCamera: true)
                    showingCamera = false
                },
                onCancel: { showingCamera = false }
            )
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    usePhoto(image)
                }
            }
        }
        .task(id: draft.existingID) {
            await loadPreviousPictures()
        }
    }

    /// Camera or library: shrink and straighten once, then frame it centred in the button.
    private func usePhoto(_ raw: UIImage, crop: PhotoCrop = PhotoCrop(), fromCamera: Bool = false) {
        let image = PhotoPrep.intake(raw)
        draft.imageChoice = .photo(image)
        draft.currentImage = image
        // Crops are fractions of the photo, so they survive the shrink in `intake`.
        draft.photoCrop = PhotoPrep.clamped(crop, imageSize: image.size)
        photoFromCamera = fromCamera
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Button type")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            Picker("Button type", selection: $draft.kind) {
                Text("Word").tag(ButtonKind.word)
                Text("Folder").tag(ButtonKind.folder)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editorKind")
            .disabled(!draft.isNew)
        }
    }

    private func field(_ title: String, text: Binding<String>, identifier: String, prompt: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            TextField(prompt ?? title, text: text)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .padding(12)
                .background(Theme.cream)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityIdentifier(identifier)
        }
    }

    private var recordedVoiceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Record my voice")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            Text("Up to 30 seconds. The button will play this instead of the spoken text.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .accessibilityIdentifier("editorRecordVoiceHelp")
            if recorder.isRecording {
                Button {
                    recorder.stop()
                    draft.recordedVoiceData = recorder.previewData()
                    draft.removeRecordedVoice = false
                } label: {
                    Text(String(format: "Stop  %0.0fs", min(recorder.elapsed, RecordedVoice.maxDuration)))
                        .font(.system(.body, design: .rounded).weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Theme.cream)
                        .background(Theme.coral)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityIdentifier("editorRecordStop")
            } else {
                Button {
                    recorder.start()
                } label: {
                    Text("Record")
                        .font(.system(.body, design: .rounded).weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Theme.cream)
                        .background(Theme.slate)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityIdentifier("editorRecordStart")
            }
            if recorder.hasPreview || draft.recordedVoiceData != nil || (draft.hasRecordedVoice && !draft.removeRecordedVoice) {
                HStack(spacing: 10) {
                    Button("Play") { recorder.playPreview() }
                        .font(.system(.body, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.slate)
                        .disabled(recorder.previewURL == nil)
                        .accessibilityIdentifier("editorRecordPlay")
                    Button("Use this") {
                        if let data = recorder.previewData() {
                            draft.recordedVoiceData = data
                            draft.removeRecordedVoice = false
                            draft.hasRecordedVoice = true
                        }
                    }
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.slate)
                    .disabled(recorder.previewURL == nil)
                    .accessibilityIdentifier("editorRecordUse")
                    Button("Remove", role: .destructive) {
                        recorder.discard()
                        draft.recordedVoiceData = nil
                        draft.removeRecordedVoice = true
                        draft.hasRecordedVoice = false
                    }
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .accessibilityIdentifier("editorRecordRemove")
                }
            }
            if draft.hasRecordedVoice, !draft.removeRecordedVoice {
                Text("This button has your voice.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.slate)
                    .accessibilityIdentifier("editorRecordPresent")
            }
            if let error = recorder.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.coral)
            }
        }
        .onAppear {
            if recorder.previewURL == nil, let data = draft.recordedVoiceData {
                recorder.loadPreview(data)
            }
        }
    }

    private var pictureSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Picture")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            if case .photo(let photo) = draft.imageChoice {
                VStack(spacing: 4) {
                    PhotoCropWell(image: photo, crop: $draft.photoCrop, backgroundHex: draft.backgroundHex, borderHex: draft.borderHex)
                        .frame(maxWidth: 220)
                    Text("Pinch and drag so it fills the button.")
                        .font(.system(.caption, design: .rounded).weight(.medium))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
            } else {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(hex: draft.backgroundHex) ?? Theme.cream)
                    .frame(height: 160)
                if let image = draft.currentImage, !(draft.imageChoice == .generate && draft.existingID != nil) {
                    Image(uiImage: PecsImage.fillingSubject(image))
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                        .frame(height: 160)
                } else if draft.imageChoice == .generate {
                    VStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 28, weight: .bold))
                        Text(draft.existingID == nil ? "AI picture on save" : "New AI picture on save")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    }
                    .foregroundStyle(Theme.muted)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Theme.muted)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(hex: draft.borderHex) ?? Theme.cardStroke, lineWidth: 4)
            )
            }
            // Wraps onto as many rows as the screen needs (three chips don't fit an iPhone SE row).
            ChipFlow(spacing: 10) {
                Button {
                    draft.imageChoice = .generate
                } label: {
                    chipLabel(draft.existingID == nil ? "Generate" : "New picture", selected: draft.imageChoice == .generate)
                }
                .accessibilityIdentifier("editorGenerate")
                if pictureLibrary != nil {
                    Button {
                        showingPictureSearch = true
                    } label: {
                        chipLabel("Find picture", selected: {
                            if case .library = draft.imageChoice { return true }
                            return false
                        }())
                    }
                    .accessibilityIdentifier("editorFindPicture")
                }
                if !draft.isNew {
                    Button {
                        draft.imageChoice = .keep
                    } label: {
                        chipLabel("Keep", selected: draft.imageChoice == .keep)
                    }
                    .accessibilityIdentifier("editorKeepPicture")
                }
                if CameraAccess.canTakePhotos {
                    Button {
                        showingCamera = true
                    } label: {
                        chipLabel("Take photo", selected: photoFromCamera && isPhoto)
                    }
                    .accessibilityIdentifier("editorTakePhoto")
                }
                PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                    chipLabel("Choose photo", selected: !photoFromCamera && isPhoto)
                }
                .accessibilityIdentifier("editorChoosePhoto")
            }
            if !previousPictures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pictures you already have")
                        .font(.system(.caption, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.muted)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(previousPictures, id: \.revision) { item in
                                Button {
                                    draft.imageChoice = .history(revision: item.revision, image: item.image)
                                    draft.currentImage = item.image
                                } label: {
                                    Image(uiImage: PecsImage.fillingSubject(item.image))
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(historySelected(item.revision) ? Theme.ink : Theme.cardStroke, lineWidth: historySelected(item.revision) ? 3 : 1)
                                        )
                                }
                                .accessibilityLabel("Previous picture \(item.revision)")
                                .accessibilityIdentifier("pictureHistory-\(item.revision)")
                                .accessibilityAddTraits(historySelected(item.revision) ? .isSelected : [])
                            }
                        }
                    }
                    Text("Tap one instead of making a new picture.")
                        .font(.system(.caption, design: .rounded).weight(.medium))
                        .foregroundStyle(Theme.muted)
                }
                .accessibilityIdentifier("pictureHistory")
            }
            if draft.kind == .word, draft.imageChoice == .generate {
                VStack(alignment: .leading, spacing: 4) {
                    TextField("What it means (optional)", text: $draft.hint)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .textInputAutocapitalization(.never)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.cardFill))
                        .accessibilityIdentifier("editorHint")
                    Text("Helps the picture show the right meaning, like “can” = able to.")
                        .font(.system(.caption, design: .rounded).weight(.medium))
                        .foregroundStyle(Theme.muted)
                }
            }
            Text("Photos are saved small and square. With Sync on, they reach your other devices privately.")
                .font(.system(.caption, design: .rounded).weight(.medium))
                .foregroundStyle(Theme.muted)
        }
    }

    private func historySelected(_ revision: Int) -> Bool {
        if case .history(let chosen, _) = draft.imageChoice {
            return chosen == revision
        }
        return false
    }

    private func loadPreviousPictures() async {
        guard draft.kind == .word,
              let slug = draft.existingID,
              let api,
              !slug.contains(":") else {
            previousPictures = []
            return
        }
        do {
            let listed = try await api.listPictures(slug: slug)
            var loaded: [(revision: Int, image: UIImage)] = []
            for item in listed where !item.current {
                if let data = try? await api.downloadImageData(path: item.url),
                   let image = UIImage(data: data) {
                    loaded.append((revision: item.revision, image: image))
                }
            }
            previousPictures = loaded
        } catch {
            previousPictures = []
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Show on this button")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            Picker("Show on this button", selection: $draft.contentMode) {
                Text("Same as settings").tag(Optional<ButtonContentMode>.none)
                ForEach(ButtonContentMode.allCases) { mode in
                    Text(mode.title).tag(Optional(mode))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("editorButtonContent")
            Text("Use Picture only for a photo that should not show a word.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colors")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            colorRow("Background", hex: $draft.backgroundHex, identifier: "editorBackground")
            colorRow("Border", hex: $draft.borderHex, identifier: "editorBorder")
        }
    }

    private func colorRow(_ title: String, hex: Binding<String>, identifier: String) -> some View {
        // Label beside the swatches when there's room; above them on a narrow phone (iPhone SE),
        // where the row used to push the whole editor wider than the screen.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                colorTitle(title).frame(width: 110, alignment: .leading)
                swatches(title, hex: hex, identifier: identifier)
            }
            VStack(alignment: .leading, spacing: 6) {
                colorTitle(title)
                swatches(title, hex: hex, identifier: identifier)
            }
        }
    }

    private func colorTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Theme.ink)
    }

    private func swatches(_ title: String, hex: Binding<String>, identifier: String) -> some View {
        HStack(spacing: 10) {
            ForEach(Self.palette, id: \.self) { swatch in
                Button {
                    hex.wrappedValue = swatch
                } label: {
                    Circle()
                        .fill(Color(hex: swatch) ?? .gray)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Circle().stroke(Theme.ink.opacity(hex.wrappedValue == swatch ? 0.9 : 0.2), lineWidth: hex.wrappedValue == swatch ? 3 : 1)
                        )
                }
                .accessibilityLabel("\(title) \(swatch)")
                .accessibilityIdentifier("\(identifier)-\(swatch)")
            }
        }
    }

    private var afterWordSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("After this word")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.muted)
                Text("Where to go after the child chooses it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("editorAfterWordHelp")
                afterWordMenu(
                    selection: Binding(
                        get: { AfterWordChoice(draft.afterWord) },
                        set: { draft.afterWord = $0.afterWord }
                    ),
                    defaultLabel: defaultAfterWordLabel,
                    identifier: "editorAfterWord"
                )
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("On hold")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.muted)
                Text("Optional. Off keeps a hold for word forms.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("editorHoldAfterWordHelp")
                afterWordMenu(
                    selection: Binding(
                        get: { AfterWordChoice(draft.holdAfterWord) },
                        set: { draft.holdAfterWord = $0.afterWord }
                    ),
                    defaultLabel: "Off (show word forms)",
                    identifier: "editorHoldAfterWord"
                )
            }
        }
    }

    private func afterWordMenu(selection: Binding<AfterWordChoice>, defaultLabel: String, identifier: String) -> some View {
        Menu {
            Button(defaultLabel) { selection.wrappedValue = .useDefault }
            Button("Stay here") { selection.wrappedValue = .stay }
            Button("Go Home") { selection.wrappedValue = .home }
            Button("Go Back") { selection.wrappedValue = .back }
            ForEach(availableFolders, id: \.id) { folder in
                Button {
                    selection.wrappedValue = .folder(folder.id)
                } label: {
                    if let image = folderImages[folder.id] {
                        Label {
                            Text(folder.name)
                        } icon: {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                    } else {
                        Text(folder.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                afterWordThumb(selection.wrappedValue)
                Text(afterWordTitle(selection.wrappedValue, defaultLabel: defaultLabel))
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cream))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.cardStroke, lineWidth: 1)
            )
        }
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(afterWordTitle(selection.wrappedValue, defaultLabel: defaultLabel))
    }

    private func afterWordTitle(_ choice: AfterWordChoice, defaultLabel: String) -> String {
        switch choice {
        case .useDefault: return defaultLabel
        case .stay: return "Stay here"
        case .home: return "Go Home"
        case .back: return "Go Back"
        case .folder(let id):
            return availableFolders.first(where: { $0.id == id })?.name ?? "Open folder"
        }
    }

    @ViewBuilder
    private func afterWordThumb(_ choice: AfterWordChoice) -> some View {
        switch choice {
        case .folder(let id):
            if let image = folderImages[id] {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: "folder.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.slate)
                    .frame(width: 28, height: 28)
            }
        default:
            Image(systemName: "arrow.uturn.backward")
                .font(.body.weight(.bold))
                .foregroundStyle(Theme.slate)
                .frame(width: 28, height: 28)
                .opacity(0.7)
        }
    }

    private var folderLinkSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Opens folder")
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.muted)
            Picker("Folder link", selection: Binding(
                get: { draft.folderLinkID ?? "" },
                set: { draft.folderLinkID = $0.isEmpty ? nil : $0 }
            )) {
                Text("New folder named like the label").tag("")
                ForEach(availableFolders, id: \.id) { folder in
                    Text(folder.name).tag(folder.id)
                }
            }
            .accessibilityIdentifier("editorFolderLink")
        }
    }

    /// Hide without deleting: the button keeps its seat and shows dimmed in Edit.
    private var visibilityToggle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On the child's board")
                .font(.system(.body, design: .rounded).weight(.heavy))
            Picker("On the child's board", selection: visibilityBinding) {
                Text("Show").tag(ButtonVisibility.shown)
                Text("Coming soon").tag(ButtonVisibility.comingSoon)
                Text("Hide").tag(ButtonVisibility.hidden)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editorVisibility")
            Text(visibilityHelp)
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
    }

    private var visibilityBinding: Binding<ButtonVisibility> {
        Binding(
            get: { draft.visibility },
            set: { draft.visibility = $0; draft.isHidden = $0 == .hidden }
        )
    }

    private var visibilityHelp: String {
        switch draft.visibility {
        case .shown:
            return "The child can see and tap it."
        case .comingSoon:
            return "It stays in this spot, dimmed, and the child cannot tap it yet."
        case .hidden:
            return "Hidden. It stays in this spot, dimmed in Edit, and is not deleted."
        }
    }

    private var editorDangerActions: some View {
        HStack(spacing: 12) {
            if onDelete != nil {
                Button("Delete", role: .destructive, action: { onDelete?() })
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(Theme.cream)
                    .background(Theme.coral)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("editorDelete")
            }
        }
        .padding(.top, 8)
    }

    private func chipLabel(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Theme.cream : Theme.ink)
            .background(selected ? Theme.slate : Theme.cream)
            .clipShape(Capsule())
    }

    /// Original swatches, not copied from any commercial AAC palette.
    static let palette = ["FCFCF7", "93C47D", "6FA8DC", "FFD966", "F4CCCC", "E8D5B7", "1C1A17"]
}

/// Lays chips out left to right, starting a new row when the next one doesn't fit.
struct ChipFlow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty, needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
