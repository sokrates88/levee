import SwiftUI
import VaultKit

struct RootView: View {
    @EnvironmentObject private var library: NoteLibrary
    @EnvironmentObject private var settings: EditorSettings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = LeveePalette.current(scheme)
        NavigationStack {
            NoteListView(palette: palette)
                .background(palette.background)
        }
        .tint(palette.accent)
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
                    CircleIconButton(systemName: "chevron.left",
                                     palette: palette,
                                     action: onBack)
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
    @EnvironmentObject private var library: NoteLibrary
    let palette: LeveePalette

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d/yy h:mm a"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            LeveeHeader(title: "All Notes (\(library.notes.count))", palette: palette) {
                CircleIconButton(systemName: "ellipsis", palette: palette) {}
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(library.notes) { note in
                        NavigationLink(value: note.id) {
                            NoteRow(note: note, palette: palette,
                                    timestamp: Self.dateFormatter.string(from: note.modified))
                        }
                        .buttonStyle(.plain)
                        Rectangle()
                            .fill(palette.hairline)
                            .frame(height: 0.5)
                            .padding(.leading, 16)
                    }
                }
                .padding(.bottom, 120)
            }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    // M1: create a real file in the vault.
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
        .navigationDestination(for: String.self) { id in
            EditorScreen(noteID: id, palette: palette)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct NoteRow: View {
    let note: Note
    let palette: LeveePalette
    let timestamp: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.title)
                .font(LeveeFont.listTitle())
                .foregroundStyle(palette.text)
                .lineLimit(1)
            Text(note.snippet)
                .font(LeveeFont.snippet())
                .foregroundStyle(palette.secondaryText)
                .lineLimit(2)
            Text(timestamp)
                .font(LeveeFont.meta())
                .foregroundStyle(palette.tertiaryText)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Editor

struct EditorScreen: View {
    @EnvironmentObject private var library: NoteLibrary
    @EnvironmentObject private var settings: EditorSettings

    let noteID: String
    let palette: LeveePalette

    var body: some View {
        VStack(spacing: 0) {
            if let note = library.note(id: noteID) {
                LeveeHeader(title: note.title, palette: palette) {
                    CircleIconButton(systemName: "info.circle", palette: palette) {}
                    CircleIconButton(systemName: "ellipsis", palette: palette) {}
                }
                MarkdownTextView(text: Binding(
                    get: { library.note(id: noteID)?.text ?? "" },
                    set: { library.update(id: noteID, text: $0) }
                ),
                hideActiveLineMarkers: settings.hideActiveLineMarkers,
                palette: palette)
                .background(palette.background)
            } else {
                Text("Note not found")
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .background(palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}

