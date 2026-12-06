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
    @AppStorage("editor.hideActiveLineMarkers") var hideActiveLineMarkers: Bool = true
    @AppStorage("editor.attachmentFolder") var attachmentFolder: String = Attachments.defaultFolder
}
