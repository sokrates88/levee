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

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: true)
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 12,
                                               left: LeveeMetrics.screenMargin,
                                               bottom: 120,
                                               right: LeveeMetrics.screenMargin)
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.text = text
        view.typingAttributes = MarkdownRenderer.baseAttributes(palette: palette)
        context.coordinator.apply(to: view, text: text,
                                  hideActiveLineMarkers: hideActiveLineMarkers,
                                  palette: palette)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text {
            view.text = text
        }
        context.coordinator.apply(to: view, text: text,
                                  hideActiveLineMarkers: hideActiveLineMarkers,
                                  palette: palette)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MarkdownTextView
        private var lastCaret: Int = 0

        init(parent: MarkdownTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            lastCaret = textView.selectedRange.location
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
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

            storage.beginEditing()
            MarkdownRenderer.apply(document: document,
                                   to: storage,
                                   range: full,
                                   caret: selection.location,
                                   hideActiveLineMarkers: hideActiveLineMarkers,
                                   palette: palette)
            storage.endEditing()

            if textView.selectedRange != selection {
                textView.selectedRange = selection
            }
            textView.typingAttributes = MarkdownRenderer.baseAttributes(palette: palette)
        }
    }
}
