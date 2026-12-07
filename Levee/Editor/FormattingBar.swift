import SwiftUI

/// What a formatting button asks the editor to do. The bar never touches the
/// text itself — it hands one of these to the text view, which owns the buffer
/// and the caret.
enum EditorCommand: Equatable {
    case bold
    case italic
    case underline
    case bulletList
    case numberedList
    case checklist
    case table
    case dismissKeyboard
}

/// Carries a tap on the bar straight into the live text view.
///
/// The bar used to hand its command to SwiftUI state, which was then picked up
/// inside `updateUIView`. Changing the buffer from there made SwiftUI drop the
/// change, so the button looked dead while the caret jumped — the view is
/// addressed directly now.
final class EditorBridge: ObservableObject {
    var send: ((EditorCommand) -> Void)?
    func perform(_ command: EditorCommand) { send?(command) }
}

#if DEBUG
extension EditorCommand {
    /// Lets a launch argument exercise the bar without a finger: the simulator
    /// cannot be tapped.
    init?(named name: String) {
        switch name {
        case "bold": self = .bold
        case "italic": self = .italic
        case "underline": self = .underline
        case "bulletList": self = .bulletList
        case "numberedList": self = .numberedList
        case "checklist": self = .checklist
        case "table": self = .table
        default: return nil
        }
    }
}
#endif

/// The floating bar above the keyboard: the six edits worth a finger's reach.
/// Rounded, floating and only there while writing.
struct FormattingBar: View {
    let palette: LeveePalette
    var onCommand: (EditorCommand) -> Void

    var body: some View {
        HStack(spacing: 4) {
            symbol(.bold, "bold")
            symbol(.italic, "italic")
            symbol(.underline, "underline")

            divider

            symbol(.bulletList, "list.bullet")
            symbol(.numberedList, "list.number")
            symbol(.checklist, "checklist")
            symbol(.table, "tablecells")

            divider

            symbol(.dismissKeyboard, "keyboard.chevron.compact.down")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(palette.field)
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(palette.hairline, lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        )
        .contentShape(Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.hairline)
            .frame(width: 0.5, height: 22)
            .padding(.horizontal, 4)
    }

    private func symbol(_ command: EditorCommand, _ name: String) -> some View {
        icon(command) {
            Image(systemName: name)
                .font(.system(size: 16, weight: .medium))
        }
    }

    private func icon<Label: View>(_ command: EditorCommand,
                                   @ViewBuilder label: () -> Label) -> some View {
        Button {
            onCommand(command)
        } label: {
            label()
                .foregroundStyle(palette.text)
                .frame(width: 40, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
