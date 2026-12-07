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
    @State private var isShowingTrash = false
    @State private var isSidebarOpen = false
    @State private var selectedFolder: String?
    @State private var selectedTag: String?
    /// False right after a note closes: the back-swipe that closed it must not
    /// be read as the drawer's opener.


    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d/yy h:mm a"
        return formatter
    }()

    // MARK: - What the list shows

    private var filteredNotes: [NoteSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return vault.notes.filter { note in
            if let folder = selectedFolder, note.folder != folder { return false }
            if let tag = selectedTag, !note.tags.contains(tag) { return false }
            guard !trimmed.isEmpty else { return true }
            return note.title.localizedCaseInsensitiveContains(trimmed)
                || note.snippet.localizedCaseInsensitiveContains(trimmed)
                || note.path.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var pinnedNotes: [NoteSummary] {
        filteredNotes.filter { vault.isPinned(path: $0.path) }
    }

    private var unpinnedNotes: [NoteSummary] {
        filteredNotes.filter { !vault.isPinned(path: $0.path) }
    }

    private var renameIsPresented: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    /// The big heading: what the list is currently showing.
    private var libraryTitle: String {
        if let tag = selectedTag { return "#\(tag)" }
        if let folder = selectedFolder { return folder }
        return vault.vaultName ?? "All Notes"
    }

    /// Notes grouped the way the phone groups them: today, yesterday, the last
    /// week, the last month, then by month.
    private struct NoteSection: Identifiable {
        let id: String
        let title: String
        let notes: [NoteSummary]
    }

    private var sections: [NoteSection] {
        var result: [NoteSection] = []
        if !pinnedNotes.isEmpty {
            result.append(NoteSection(id: "pinned", title: "Pinned", notes: pinnedNotes))
        }
        var buckets: [String: [NoteSummary]] = [:]
        var order: [String] = []
        for note in unpinnedNotes {
            let key = Self.groupTitle(for: note.modified)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(note)
        }
        for key in order {
            result.append(NoteSection(id: key, title: key, notes: buckets[key] ?? []))
        }
        return result
    }

    private static func groupTitle(for date: Date?) -> String {
        guard let date else { return "No Date" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let days = calendar.dateComponents([.day],
                                           from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: Date())).day ?? 0
        if days < 7 { return "Previous 7 Days" }
        if days < 30 { return "Previous 30 Days" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    /// What the row shows on its second line: the time for today, the date
    /// otherwise.
    private static func stamp(for date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "h:mm a"
        } else if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "'Yesterday'"
        } else {
            formatter.dateFormat = "M/d/yy"
        }
        return formatter.string(from: date)
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        // Notes puts the way back to the folders above the
                        // title. The edge swipe is gone: it kept stealing the
                        // system's back-swipe out of a note.
                        Button {
                            openSidebar()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("Folders")
                                    .font(.system(size: 17, weight: .regular))
                            }
                            .foregroundStyle(palette.accentText)
                            .frame(height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        CircleIconButton(systemName: "ellipsis", palette: palette) { isShowingSettings = true }
                    }
                    Text(libraryTitle)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.bottom, 2)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)

                searchField

                if let error = vault.errorMessage {
                    Text(error)
                        .font(LeveeFont.snippet())
                        .foregroundStyle(palette.accentText)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                noteList
            }
            .background(palette.background)

            if isSidebarOpen {
                Color.black.opacity(0.16)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { closeSidebar() }

                sidebar
            }
        }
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
        .sheet(isPresented: $isShowingTrash) {
            TrashView(palette: palette)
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
            if arguments.contains("--show-sidebar") {
                isSidebarOpen = true
            }
            if let argument = arguments.first(where: { $0.hasPrefix("--pin=") }) {
                vault.togglePin(path: String(argument.dropFirst("--pin=".count)))
            }
            #endif
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isSidebarOpen)
    }

    // MARK: - Pieces

    private var searchField: some View {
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
    }

    /// Grouped cards, the way Notes groups them: a bold heading per date range,
    /// the notes of that range in one rounded card, and the swipe actions that
    /// only a `List` provides.
    private var noteList: some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.notes) { note in
                        row(note)
                    }
                } header: {
                    Text(section.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(palette.text)
                        .textCase(nil)
                        .padding(.leading, 4)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                }
            }

            if filteredNotes.isEmpty && !vault.notes.isEmpty {
                emptyResultRow
            }

            if vault.notes.isEmpty {
                emptyStateRow
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .listRowSeparatorTint(palette.hairline)
        .refreshable { vault.refresh() }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    /// The count on the left, the compose button on the right — Notes' bottom
    /// bar, in this app's colours.
    private var bottomBar: some View {
        HStack(spacing: 12) {
            Text("\(filteredNotes.count) Note\(filteredNotes.count == 1 ? "" : "s")")
                .font(.system(size: 13))
                .foregroundStyle(palette.secondaryText)
            Spacer()
            Button {
                if let created = vault.createNote() { path.append(created) }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(palette.accentText)
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(palette.background)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.hairline).frame(height: 0.5)
        }
    }

    private func row(_ note: NoteSummary) -> some View {
        let pinned = vault.isPinned(path: note.path)
        return Button {
            path.append(note.path)
        } label: {
            NoteRow(note: note,
                    palette: palette,
                    timestamp: Self.stamp(for: note.modified),
                    folderName: note.folder.isEmpty ? (vault.vaultName ?? "Notes") : note.folder,
                    isPinned: pinned)
        }
        .buttonStyle(.plain)
        .listRowBackground(palette.field)
        // Delete is the first action, so a full swipe deletes without a
        // question — the note goes to the trash and can come back from there.
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                vault.deleteNote(path: note.path)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            // The app tints everything amber, which also coloured this button;
            // deleting has to be unmistakably red.
            .tint(.red)
            Button {
                renameText = note.title
                renaming = note
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            .tint(palette.accent)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                vault.togglePin(path: note.path)
            } label: {
                Label(pinned ? "Unpin" : "Pin",
                      systemImage: pinned ? "pin.slash.fill" : "pin.fill")
            }
            .tint(palette.accent)
        }
        .contextMenu {
            Button {
                renameText = note.title
                renaming = note
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                vault.togglePin(path: note.path)
            } label: {
                Label(pinned ? "Remove Favourite" : "Favourite",
                      systemImage: pinned ? "heart.slash" : "heart")
            }
            Button {
                if let copy = vault.duplicate(path: note.path) {
                    path.append(copy)
                }
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            if let url = vault.fileURL(for: note.path) {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            Divider()
            Button(role: .destructive) {
                vault.deleteNote(path: note.path)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            // The app's amber tint reached this row too.
            .tint(.red)
        }
    }

    private var emptyResultRow: some View {
        Group {
            if vault.notes.isEmpty {
                EmptyView()
            } else {
                Text(query.isEmpty
                     ? "No note in this selection."
                     : "No note contains \(query.trimmingCharacters(in: .whitespaces))")
                    .font(LeveeFont.snippet())
                    .foregroundStyle(palette.secondaryText)
                    .padding(20)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(palette.background)
        .listRowSeparator(.hidden)
    }

    private var emptyStateRow: some View {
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
        .listRowInsets(EdgeInsets())
        .listRowBackground(palette.background)
        .listRowSeparator(.hidden)
    }

    private var sidebar: some View {
        SidebarPanel(palette: palette,
                     folders: vault.folders,
                     tags: vault.allTags,
                     noteCount: vault.notes.count,
                     selectedFolder: $selectedFolder,
                     selectedTag: $selectedTag,
                     onPickFolder: { isPickingFolder = true },
                     onSettings: { isShowingSettings = true },
                     onTrash: { isShowingTrash = true },
                     onClose: { closeSidebar() })
            .frame(width: 306)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(palette.background.ignoresSafeArea())
            .transition(.move(edge: .leading))
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { value in
                        if value.translation.width < -40 { closeSidebar() }
                    }
            )
    }

    private func openSidebar() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            isSidebarOpen = true
        }
    }

    private func closeSidebar() {
        withAnimation(.easeOut(duration: 0.2)) {
            isSidebarOpen = false
        }
    }
}

struct NoteRow: View {
    let note: NoteSummary
    let palette: LeveePalette
    let timestamp: String
    var folderName: String = "Notes"
    var isPinned: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accentText)
                }
                Text(note.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            if !note.snippet.isEmpty {
                HStack(spacing: 5) {
                    if !timestamp.isEmpty {
                        Text(timestamp)
                            .foregroundStyle(palette.text.opacity(0.6))
                    }
                    Text(note.snippet)
                }
                .font(.system(size: 15))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
            }

            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                Text(folderName)
            }
            .font(.system(size: 13))
            .foregroundStyle(palette.tertiaryText)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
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
    @StateObject private var bridge = EditorBridge()
    @State private var tableEdit: TableEdit?
    @State private var isEditing = false

    /// A table waiting in the editor sheet.
    struct TableEdit: Identifiable {
        let id = UUID()
        let range: NSRange
        let rows: [[String]]
    }

    /// Writes an edited table back into the text, in place.
    private func replaceTable(_ edit: TableEdit, with rows: [[String]]) {
        let ns = text as NSString
        guard edit.range.location <= ns.length,
              NSMaxRange(edit.range) <= ns.length else { return }
        var replacement = TableMarkdown.lines(from: rows).joined(separator: "\n")
        if edit.range.length == 0 {
            // A new table needs a line of its own, or it fuses with the
            // paragraph the caret was in.
            let previous = edit.range.location > 0
                ? ns.substring(with: NSRange(location: edit.range.location - 1, length: 1))
                : "\n"
            if previous != "\n" { replacement = "\n" + replacement }
            replacement += "\n"
        }
        text = ns.replacingCharacters(in: edit.range, with: replacement)
        scheduleAutosave()
    }

    /// The first line is the title, so the header follows the text while it is
    /// being written instead of freezing on the file name.
    private var liveTitle: String {
        VaultTree.title(of: text, path: note.path)
    }

    var body: some View {
        VStack(spacing: 0) {
            LeveeHeader(title: liveTitle, palette: palette, onBack: { saveIfNeeded(); dismiss() }) {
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
                             noteTitles: vault.notes.map(\.title),
                             bridge: bridge,
                             isEditing: $isEditing,
                             onTableEdit: { range, rows in
                                 tableEdit = TableEdit(range: range, rows: rows)
                             })
                .background(palette.background)
                // `overlay`, not `safeAreaInset`: the bar has to float above the
                // page, not shorten it. With an inset the last line was clipped
                // at the bar's edge.
                .overlay(alignment: .bottom) {
                    if settings.showsFormattingBar && isEditing {
                        FormattingBar(palette: palette) { command in
                            bridge.perform(command)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.9), value: isEditing)
        }
        .background(palette.background)
        .background(PopGestureEnabler().frame(width: 0, height: 0))
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task {
            load()
            #if DEBUG
            if let argument = ProcessInfo.processInfo.arguments
                .first(where: { $0.hasPrefix("--command=") }),
               let command = EditorCommand(named: String(argument.dropFirst("--command=".count))) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    bridge.perform(command)
                }
            }
            #endif
        }
        .onDisappear {
            autosave?.cancel()
            saveIfNeeded()
            // A table sheet belongs to this note only.
            tableEdit = nil
        }
        .onChange(of: text) { _ in scheduleAutosave() }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                autosave?.cancel()
                saveIfNeeded()
            }
        }
        .sheet(item: $tableEdit) { edit in
            TableEditorSheet(palette: palette,
                             rows: edit.rows,
                             onSave: { rows in
                                 replaceTable(edit, with: rows)
                                 tableEdit = nil
                             },
                             onCancel: { tableEdit = nil })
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

                Section {
                    Toggle("Formatting bar", isOn: $settings.showsFormattingBar)
                } footer: {
                    Text("The floating bar above the keyboard: bold, italic, underline, lists, checklists and tables.")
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

// MARK: - Sidebar

/// The library drawer: the vault's folders first, its tags below — the same
/// arrangement as the sidebar in Notes. There is deliberately no button for it:
/// it opens with a swipe from the left edge of the list.
struct SidebarPanel: View {
    let palette: LeveePalette
    let folders: [String]
    let tags: [String]
    let noteCount: Int
    @Binding var selectedFolder: String?
    @Binding var selectedTag: String?
    let onPickFolder: () -> Void
    let onSettings: () -> Void
    let onTrash: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Library")
                .font(LeveeFont.listTitle())
                .foregroundStyle(palette.text)
                .padding(.horizontal, 16)
                .padding(.top, 72)
                .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    item(title: "All Notes",
                         systemImage: "tray.full",
                         count: noteCount,
                         isSelected: selectedFolder == nil && selectedTag == nil) {
                        selectedFolder = nil
                        selectedTag = nil
                        onClose()
                    }

                    ForEach(folders, id: \.self) { folder in
                        item(title: folder,
                             systemImage: "folder",
                             count: nil,
                             isSelected: selectedFolder == folder) {
                            selectedFolder = folder
                            selectedTag = nil
                            onClose()
                        }
                    }

                    if !tags.isEmpty {
                        Text("TAGS")
                            .font(LeveeFont.meta())
                            .foregroundStyle(palette.tertiaryText)
                            .padding(.horizontal, 16)
                            .padding(.top, 22)
                            .padding(.bottom, 6)

                        ForEach(tags, id: \.self) { tag in
                            item(title: "#\(tag)",
                                 systemImage: "number",
                                 count: nil,
                                 isSelected: selectedTag == tag) {
                                selectedTag = tag
                                selectedFolder = nil
                                onClose()
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }

            Rectangle()
                .fill(palette.hairline)
                .frame(height: 0.5)
                .padding(.horizontal, 16)

            Button {
                onTrash()
                onClose()
            } label: {
                Label("Recently Deleted", systemImage: "trash")
                    .font(LeveeFont.body())
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                onSettings()
                onClose()
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .font(LeveeFont.body())
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                onPickFolder()
                onClose()
            } label: {
                Label("Open vault…", systemImage: "folder.badge.plus")
                    .font(LeveeFont.body())
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func item(title: String,
                      systemImage: String,
                      count: Int?,
                      isSelected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                Text(title)
                    .font(LeveeFont.body())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if let count {
                    Text("\(count)")
                        .font(LeveeFont.meta())
                        .foregroundStyle(palette.tertiaryText)
                }
            }
            .foregroundStyle(isSelected ? palette.accentText : palette.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? palette.field : Color.clear))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }
}

// MARK: - Trash

/// Notes that were deleted and can still come back. The files sit in the
/// vault's `.trash/` folder, so what this screen shows is simply what is on
/// disk — nothing is remembered in a second place.
struct TrashView: View {
    @EnvironmentObject private var vault: VaultStore
    @EnvironmentObject private var settings: EditorSettings
    let palette: LeveePalette
    @Environment(\.dismiss) private var dismiss

    @State private var isConfirmingEmpty = false

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d/yy h:mm a"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            Group {
                if vault.trashed.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "trash")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(palette.tertiaryText)
                        Text(vault.isDemo ? "Open a vault to use the trash" : "Nothing deleted")
                            .font(LeveeFont.listTitle())
                            .foregroundStyle(palette.text)
                        Text("A note you delete is kept here until you restore it or empty the trash.")
                            .font(LeveeFont.snippet())
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(vault.trashed) { item in
                            row(item)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.background)
            .navigationTitle("Recently Deleted")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if !vault.trashed.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Empty") { isConfirmingEmpty = true }
                            .foregroundStyle(palette.accentText)
                    }
                }
            }
            .confirmationDialog("Delete everything in the trash?",
                                isPresented: $isConfirmingEmpty,
                                titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { vault.emptyTrash() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone.")
            }
        }
        .tint(palette.accent)
        .task { vault.refreshTrash() }
    }

    private func row(_ item: TrashItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(LeveeFont.listTitle())
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let date = item.deletedAt {
                        Text(Self.formatter.string(from: date))
                    }
                    Text(item.originalPath)
                }
                .font(LeveeFont.meta())
                .foregroundStyle(palette.tertiaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Restore") { vault.restore(item) }
                .font(LeveeFont.snippet())
                .foregroundStyle(palette.accentText)
                .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .listRowBackground(palette.background)
        .swipeActions(edge: .trailing) {
            Button {
                vault.restore(item)
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            .tint(palette.accent)
        }
    }
}


/// Hiding the navigation bar also switches off the interactive pop gesture, so
/// swiping out of a note did nothing. This puts it back, and only lets it run
/// while there is something to pop.
struct PopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        DispatchQueue.main.async { attach(controller, coordinator: context.coordinator) }
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        DispatchQueue.main.async { attach(controller, coordinator: context.coordinator) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func attach(_ controller: UIViewController, coordinator: Coordinator) {
        guard let navigation = controller.navigationController else { return }
        coordinator.navigation = navigation
        navigation.interactivePopGestureRecognizer?.isEnabled = true
        navigation.interactivePopGestureRecognizer?.delegate = coordinator
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navigation: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigation?.viewControllers.count ?? 0) > 1
        }
    }
}
