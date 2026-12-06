import SwiftUI
import VaultKit

@main
struct LeveeApp: App {
    @StateObject private var settings = EditorSettings()
    @StateObject private var library = NoteLibrary()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(library)
                .tint(LeveeColor.accent)
                .preferredColorScheme(nil)
        }
    }
}

/// Editor preferences. `hideActiveLineMarkers` is on by default: Levee is a
/// pure WYSIWYG editor unless the user turns the behaviour off.
final class EditorSettings: ObservableObject {
    private enum Key {
        static let hideActiveLineMarkers = "editor.hideActiveLineMarkers"
        static let attachmentFolder = "editor.attachmentFolder"
    }

    private let defaults: UserDefaults

    @Published var hideActiveLineMarkers: Bool {
        didSet { defaults.set(hideActiveLineMarkers, forKey: Key.hideActiveLineMarkers) }
    }

    @Published var attachmentFolder: String {
        didSet { defaults.set(attachmentFolder, forKey: Key.attachmentFolder) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // No stored value means a fresh install: markers are hidden.
        self.hideActiveLineMarkers = defaults.object(forKey: Key.hideActiveLineMarkers) as? Bool ?? true
        self.attachmentFolder = defaults.string(forKey: Key.attachmentFolder) ?? Attachments.defaultFolder
    }
}
