import SwiftUI
import UIKit
import MarkdownCore

/// The editing surface.
///
/// Source of truth is `text` — the exact Markdown bytes of the file. Every
/// visual effect is an attribute applied over that string; nothing is ever
/// re-serialised. That is what makes saving lossless.
///
/// TextKit 2 (`UITextView(usingTextLayoutManager: true)`) gives us the modern
/// layout system: `NSTextLayoutManager` + `NSTextContentStorage`.
struct MarkdownTextView: UIViewRepresentable {
    @Binding var text: String
    var hideActiveLineMarkers: Bool
    var palette: LeveePalette
    /// Text to insert at the caret (image embeds from the photo picker).
    var pendingInsert: Binding<String?>
    /// Saves pasted/dropped image bytes and returns the Markdown to insert,
    /// or nil when no vault is open.
    var onImage: (Data, String?) -> String?
    /// Called when a `[[wikilink]]` is tapped.
    var onOpenWikilink: (String) -> Void
    /// Resolves an embed target (`x.png`, `attachments/x.png`) to an image.
    var imageProvider: (String) -> UIImage?

    func makeUIView(context: Context) -> UITextView {
        let view = PasteAwareTextView(usingTextLayoutManager: true)
        view.onImage = onImage
        view.delegate = context.coordinator
        view.addInteraction(UIDropInteraction(delegate: context.coordinator))
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 12,
                                               left: LeveeMetrics.screenMargin,
                                               bottom: 120,
                                               right: LeveeMetrics.screenMargin)
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.text = text
        view.linkTextAttributes = MarkdownRenderer.linkAttributes(palette: palette)
        view.typingAttributes = MarkdownRenderer.baseAttributes(palette: palette)
        context.coordinator.apply(to: view, text: text,
                                  hideActiveLineMarkers: hideActiveLineMarkers,
                                  palette: palette)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        (view as? PasteAwareTextView)?.onImage = onImage
        view.linkTextAttributes = MarkdownRenderer.linkAttributes(palette: palette)
        if view.text != text {
            view.text = text
        }
        context.coordinator.apply(to: view, text: text,
                                  hideActiveLineMarkers: hideActiveLineMarkers,
                                  palette: palette)

        if let insertion = pendingInsert.wrappedValue {
            pendingInsert.wrappedValue = nil
            context.coordinator.insert(insertion, into: view)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIDropInteractionDelegate {
        var parent: MarkdownTextView
        private var lastCaret: Int = 0

        init(parent: MarkdownTextView) {
            self.parent = parent
        }

        // MARK: Insertion (picker embeds, dropped images)

        func insert(_ string: String, into textView: UITextView) {
            let range = textView.selectedRange
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end) else {
                textView.text += string
                parent.text = textView.text
                return
            }
            textView.replace(textRange, withText: string)
            parent.text = textView.text
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
        }

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.hasItemsConforming(toTypeIdentifiers: ["public.image"])
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            UIDropProposal(operation: .copy)
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard let view = interaction.view as? UITextView,
                  let provider = session.items.first?.itemProvider else { return }
            ImageIngest.load(from: provider) { [weak self, weak view] data in
                guard let self, let view, let data else { return }
                if let markdown = self.parent.onImage(data, nil) {
                    self.insert("\n\(markdown)\n", into: view)
                }
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            lastCaret = textView.selectedRange.location
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
        }

        /// Turns a tap on a wikilink into navigation. Returning false keeps the
        /// text view from opening the pseudo-URL itself.
        func textView(_ textView: UITextView,
                      shouldInteractWith URL: URL,
                      in characterRange: NSRange,
                      interaction: UITextItemInteraction) -> Bool {
            guard URL.scheme == "levee-note" else { return true }
            let components = URLComponents(url: URL, resolvingAgainstBaseURL: false)
            if let target = components?.queryItems?.first(where: { $0.name == "target" })?.value {
                parent.onOpenWikilink(target)
            }
            return false
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            lastCaret = textView.selectedRange.location
            guard !parent.hideActiveLineMarkers else { return }
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
        }

        /// Rebuilds attributes in place so the caret and the scroll position
        /// survive. The buffer itself is never touched.
        func apply(to textView: UITextView,
                   text: String,
                   hideActiveLineMarkers: Bool,
                   palette: LeveePalette) {
            let storage = textView.textStorage
            let full = NSRange(location: 0, length: storage.length)
            let selection = textView.selectedRange
            let document = DocumentScanner.scan(text)

            let available = max(120, textView.bounds.width - 2 * LeveeMetrics.screenMargin - 8)
            storage.beginEditing()
            MarkdownRenderer.apply(document: document,
                                   to: storage,
                                   range: full,
                                   caret: selection.location,
                                   hideActiveLineMarkers: hideActiveLineMarkers,
                                   palette: palette,
                                   imageProvider: parent.imageProvider,
                                   maxImageWidth: available)
            storage.endEditing()

            if textView.selectedRange != selection {
                textView.selectedRange = selection
            }
            textView.typingAttributes = MarkdownRenderer.baseAttributes(palette: palette)
        }
    }
}

/// Plain `UITextView`, except that pasting an image stores it in the vault and
/// inserts the embed instead of dropping a bitmap into a text buffer.
final class PasteAwareTextView: UITextView {
    var onImage: ((Data, String?) -> String?)?

    override func paste(_ sender: Any?) {
        guard let onImage, let image = ImageIngest.imageFromPasteboard() else {
            super.paste(sender)
            return
        }
        guard let markdown = onImage(image.data, image.name) else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        let insertion = "\n\(markdown)\n"
        if let range = selectedTextRange {
            replace(range, withText: insertion)
        } else {
            text += insertion
        }
        if let delegate {
            delegate.textViewDidChange?(self)
        }
    }
}
