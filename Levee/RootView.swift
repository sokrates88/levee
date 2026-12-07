import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

struct RootView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var vault: VaultStore
    @State private var path = NavigationPath()

    var body: some View {
        let palette = LeveePalette.current(scheme)
        NavigationStack(path: $path) {
            NoteListView(palette: palette, path: $path)
                .background(palette.background)
        }
        .tint(palette.accent)
        .task { applyLaunchArguments() }
    }

    /// Debug-only hook for screenshots and simulator runs: `--demo` fills the
    /// list with the demo notes, `--open-note=<path>` additionally starts
    /// inside that note. Both are no-ops in a release build.
    private func applyLaunchArguments() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--demo")
            || arguments.contains(where: { $0.hasPrefix("--open-note=") })
        else { return }

        // With no vault open, refresh() yields the demo notes.
        vault.refresh()

        if let argument = arguments.first(where: { $0.hasPrefix("--open-note=") }) {
            let target = String(argument.dropFirst("--open-note=".count))
            if !target.isEmpty { path.append(target) }
        }
        #endif
    }
}

// MARK: - Header

/// The one header the reference screenshots have: back button on the left,
/// centred title, circular buttons on the right.
struct LeveeHeader<Trailing: View>: View {
    let title: String
    let palette: LeveePalette
    var onBack: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ZStack {
            Text(title)
                .font(LeveeFont.headerTitle())
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 64)

            HStack {
                if let onBack {
                    CircleIconButton(systemName: "chevron.left", palette: palette, action: onBack)
                }
                Spacer()
                HStack(spacing: 8) { trailing() }
            }
        }
        .frame(height: LeveeMetrics.headerHeight)
        .padding(.horizontal, 12)
        .background(palette.background)
    }
}

struct CircleIconButton: View {
    let systemName: String
    let palette: LeveePalette
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .frame(width: LeveeMetrics.circleButton, height: LeveeMetrics.circleButton)
                .background(Circle().fill(palette.field))
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
    }
}

// MARK: - Note list

struct NoteListView: View {
    @EnvironmentObject private var vault: VaultStore
    let palette: LeveePalette
    @Binding var path: NavigationPath

    @State private var isPickingFolder = false
    @State private var isShowingSettings = false
    @State private var query = ""
    @State private var renaming: NoteSummary?
    @State private var renameText = ""
    @State private var deleting: NoteSummary?

    /// Notes whose title or preview contains the query.
    private var visibleNotes: [NoteSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return vault.notes }
        return vault.notes.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.snippet.localizedCaseInsensitiveContains(trimmed)
                || $0.path.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d/yy h:mm a"
        return formatter
    }()

    private var renameIsPresented: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private var deleteIsPresented: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private var headerTitle: String {
        let name = vault.vaultName ?? "All Notes"
        return "\(name) (\(vault.notes.count))"
    }

    var body: some View {
        VStack(spacing: 0) {
            LeveeHeader(title: headerTitle, palette: palette) {
                CircleIconButton(systemName: "folder", palette: palette) { isPickingFolder = true }
                CircleIconButton(systemName: "ellipsis", palette: palette) { isShowingSettings = true }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.tertiaryText)
                TextField("Search", text: $query)
                    .font(LeveeFont.body())
                    .foregroundStyle(palette.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: LeveeMetrics.cornerField)
                .fill(palette.field))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            if let error = vault.errorMessage {
                Text(error)
                    .font(LeveeFont.snippet())
                    .foregroundStyle(palette.accentText)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visibleNotes) { note in
                        NavigationLink(value: note.path) {
                            NoteRow(note: note,
                                    palette: palette,
                                    timestamp: note.modified.map { Self.dateFormatter.string(from: $0) } ?? "")
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                renameText = note.title
                                renaming = note
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deleting = note
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        Rectangle()
                            .fill(palette.hairline)
                            .frame(height: 0.5)
                            .padding(.leading, 16)
                    }

                    if visibleNotes.isEmpty && !query.isEmpty {
                        Text("No note contains \(query.trimmingCharacters(in: .whitespaces))")
                            .lineLimit(2)
                            .font(LeveeFont.snippet())
                            .foregroundStyle(palette.secondaryText)
                            .padding(20)
                    }

                    if vault.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(vault.isDemo ? "Open your vault" : "No notes yet")
                                .font(LeveeFont.listTitle())
                                .foregroundStyle(palette.text)
                            Text("Pick the folder that holds your Markdown files — an Obsidian vault in iCloud Drive works as it is.")
                                .font(LeveeFont.snippet())
                                .foregroundStyle(palette.secondaryText)
                            Button("Choose folder") { isPickingFolder = true }
                                .font(LeveeFont.listTitle())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: LeveeMetrics.cornerButton)
                                    .fill(palette.accent))
                        }
                        .padding(20)
                    }
                }
                .padding(.bottom, 120)
            }
            .refreshable { vault.refresh() }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    if let created = vault.createNote() { path.append(created) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: LeveeMetrics.fabSize, height: LeveeMetrics.fabSize)
                        .background(Circle().fill(palette.accent))
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 20)
                .padding(.bottom, 24)
            }
        }
        .background(palette.background)
        .navigationDestination(for: String.self) { notePath in
            if let note = vault.notes.first(where: { $0.path == notePath }) {
                EditorScreen(note: note, palette: palette) { target in
                    if let resolved = vault.resolveWikilink(target) {
                        path.append(resolved)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(isPresented: $isPickingFolder,
                      allowedContentTypes: [.folder],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { vault.open(url: url) }
            case .failure(let error):
                vault.errorMessage = "Could not open the folder: \(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsSheet(palette: palette) { isPickingFolder = true }
        }
        .task { vault.restoreIfNeeded() }
        .alert("Rename note", isPresented: renameIsPresented) {
            TextField("Title", text: $renameText)
            Button("Rename") {
                if let note = renaming {
                    vault.rename(path: note.path, to: renameText)
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete note?",
                            isPresented: deleteIsPresented,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let note = deleting {
                    vault.deleteNote(path: note.path)
                }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text(deleting?.title ?? "")
        }
        .task {
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let argument = arguments.first(where: { $0.hasPrefix("--search=") }) {
                query = String(argument.dropFirst("--search=".count))
            }
            if arguments.contains("--show-settings") {
                isShowingSettings = true
            }
            #endif
        }
    }
}

struct NoteRow: View {
    let note: NoteSummary
    let palette: LeveePalette
    let timestamp: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(note.title)
                    .font(LeveeFont.listTitle())
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                if note.isCloudPlaceholder {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.tertiaryText)
                }
            }
            if !note.snippet.isEmpty {
                Text(note.snippet)
                    .font(LeveeFont.snippet())
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
            }
            if !timestamp.isEmpty {
                Text(timestamp)
                    .font(LeveeFont.meta())
                    .foregroundStyle(palette.tertiaryText)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Editor

struct EditorScreen: View {
    @EnvironmentObject private var vault: VaultStore
    @EnvironmentObject private var settings: EditorSettings
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    let note: NoteSummary
    let palette: LeveePalette
    var onOpenWikilink: (String) -> Void

    @State private var text: String = ""
    @State private var originalText: String = ""
    @State private var loadedModified: Date?
    @State private var didLoad = false
    @State private var pendingInsert: String?
    @State private var photoItem: PhotosPickerItem?
    /// Debounced write-behind: typing is saved after a short pause, so a crash
    /// no longer costs everything since the note was opened.
    @State private var autosave: Task<Void, Never>?
    @State private var isShowingInfo = false

    var body: some View {
        VStack(spacing: 0) {
            LeveeHeader(title: note.title, palette: palette, onBack: { saveIfNeeded(); dismiss() }) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: LeveeMetrics.circleButton, height: LeveeMetrics.circleButton)
                        .background(Circle().fill(palette.field))
                }
                CircleIconButton(systemName: "info.circle", palette: palette) { isShowingInfo = true }
            }
            MarkdownTextView(text: $text,
                             hideActiveLineMarkers: settings.hideActiveLineMarkers,
                             palette: palette,
                             pendingInsert: $pendingInsert,
                             onImage: storeImage,
                             onOpenWikilink: onOpenWikilink,
                             imageProvider: { source in
                                 vault.image(for: source, notePath: note.path)
                             },
                             noteTitles: vault.notes.map(\.title))
                .background(palette.background)
        }
        .background(palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task { load() }
        .onDisappear {
            autosave?.cancel()
            saveIfNeeded()
        }
        .onChange(of: text) { _ in scheduleAutosave() }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                autosave?.cancel()
                saveIfNeeded()
            }
        }
        .sheet(isPresented: $isShowingInfo) {
            NoteInfoSheet(note: note,
                          text: text,
                          palette: palette)
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--show-info") {
                isShowingInfo = true
            }
            #endif
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if let embed = storeImage(data, nil) {
                        pendingInsert = "\n\(embed)\n"
                    }
                }
                photoItem = nil
            }
        }
    }

    /// Writes the bytes into the vault's attachments folder and returns the
    /// `![[…]]` embed to insert. Returns nil when nothing could be stored, so
    /// nothing is inserted into the text.
    private func storeImage(_ data: Data, _ name: String?) -> String? {
        vault.storeImage(data: data,
                         originalName: name,
                         fileExtension: ImageIngest.fileExtension(for: data))
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true

        if vault.isDemo {
            text = DemoNotes.text(for: note.path)
            originalText = text
            return
        }
        // A note iCloud has not delivered yet is fetched on open, not while the
        // list is built.
        let snapshot = note.isCloudPlaceholder
            ? vault.download(path: note.path)
            : vault.snapshot(path: note.path)
        if let snapshot {
            text = snapshot.text
            originalText = snapshot.text
            loadedModified = snapshot.modified
        }
    }

    /// Waits for a pause in typing before writing. Every keystroke restarts the
    /// wait, so a burst of typing still produces a single save.
    private func scheduleAutosave() {
        guard !vault.isDemo else { return }
        autosave?.cancel()
        autosave = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            saveIfNeeded()
        }
    }

    private func saveIfNeeded() {
        guard !vault.isDemo, text != originalText else { return }
        _ = vault.save(text: text, path: note.path, expectedModified: loadedModified)
        originalText = text
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    @EnvironmentObject private var settings: EditorSettings
    @EnvironmentObject private var vault: VaultStore
    @Environment(\.dismiss) private var dismiss

    let palette: LeveePalette
    var onPickFolder: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Hide active line markers", isOn: $settings.hideActiveLineMarkers)
                } header: {
                    Text("Editor")
                } footer: {
                    Text("Keeps `#`, `**` and `[[` out of sight while you write. Turn this off to reveal them around the caret.")
                }

                Section("Vault") {
                    LabeledContent("Folder", value: vault.vaultName ?? "None open")
                    Button("Choose another folder") {
                        dismiss()
                        onPickFolder()
                    }
                }

                Section("Attachments") {
                    LabeledContent("Attachments", value: settings.attachmentFolder + "/")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(palette.accent)
    }
}

// MARK: - Note info

/// What the info button shows: where the note lives and how big it is. Read
/// only — the interesting number while editing is the word count.
struct NoteInfoSheet: View {
    let note: NoteSummary
    let text: String
    let palette: LeveePalette
    @Environment(\.dismiss) private var dismiss

    private var words: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Note") {
                    LabeledContent("Title", value: note.title)
                    LabeledContent("Path", value: note.path)
                }
                Section("Content") {
                    LabeledContent("Characters", value: "\(text.count)")
                    LabeledContent("Words", value: "\(words)")
                }
                if let modified = note.modified {
                    Section("Modified") {
                        Text(modified.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                if note.isCloudPlaceholder {
                    Section {
                        Text("Not downloaded from iCloud yet — the content arrives when the note is opened.")
                            .font(LeveeFont.snippet())
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(palette.accent)
    }
}
