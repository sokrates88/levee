import SwiftUI
import UIKit
import MarkdownCore
import VaultKit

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
    /// Titles offered after a typed `[[`.
    var noteTitles: [String] = []
    /// The bar's live line into this view.
    var bridge: EditorBridge?
    /// Whether the keyboard is up, so the bar knows when to show.
    var isEditing: Binding<Bool> = .constant(false)
    /// Called with the table under the caret, so a sheet can edit its cells.
    var onTableEdit: ((NSRange, [[String]]) -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let view = PasteAwareTextView(usingTextLayoutManager: true)
        view.onImage = onImage
        // Tables and images are laid out from the width they have, and the
        // first pass runs before the view has any width at all.
        view.onLayout = { [weak coordinator = context.coordinator] textView in
            coordinator?.reapplyIfWidthChanged(textView)
        }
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
        view.inputAccessoryView = context.coordinator.suggestions
        context.coordinator.apply(to: view, text: text,
                                  hideActiveLineMarkers: hideActiveLineMarkers,
                                  palette: palette)
        context.coordinator.attach(bridge: bridge, to: view)
        #if DEBUG
        // The simulator cannot be typed into, so a launch argument opens the
        // keyboard to make the bar visible in a screenshot.
        if ProcessInfo.processInfo.arguments.contains("--focus-editor") {
            DispatchQueue.main.async {
                view.becomeFirstResponder()
                let end = (view.text as NSString).length
                view.selectedRange = NSRange(location: end, length: 0)
            }
        }
        #endif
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
        private var appliedWidth: CGFloat = 0

        /// Re-runs the layout once the view knows how wide it is.
        func reapplyIfWidthChanged(_ textView: UITextView) {
            let width = textView.bounds.width
            guard width > 0, abs(width - appliedWidth) > 0.5 else { return }
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
        }
        let suggestions = WikilinkSuggestionsView()

        init(parent: MarkdownTextView) {
            self.parent = parent
        }

        func attach(bridge: EditorBridge?, to view: UITextView) {
            bridge?.send = { [weak self, weak view] command in
                guard let self, let view else { return }
                self.applyCommand(command, in: view)
            }
        }

        /// Hands the buffer back to SwiftUI after the current run loop, never
        /// from inside a view update.
        private func publish(_ text: String) {
            let binding = parent.$text
            DispatchQueue.main.async {
                if binding.wrappedValue != text { binding.wrappedValue = text }
            }
        }

        // MARK: Insertion (picker embeds, dropped images)

        func insert(_ string: String, into textView: UITextView) {
            let range = textView.selectedRange
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end) else {
                textView.text += string
                publish(textView.text)
                return
            }
            textView.replace(textRange, withText: string)
            publish(textView.text)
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

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.isEditing.wrappedValue = true
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.isEditing.wrappedValue = false
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            lastCaret = textView.selectedRange.location
            updateSuggestions(in: textView)
            keepRoomBelowCaret(in: textView)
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
            updateSuggestions(in: textView)
            guard !parent.hideActiveLineMarkers else { return }
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
        }

        /// Scrolls the page up as soon as the caret comes near the bottom, so
        /// there are always about two empty lines between the line being
        /// written and the keyboard. Without this the caret ends up sitting on
        /// the keyboard the moment a long note reaches the bottom.
        func keepRoomBelowCaret(in textView: UITextView) {
            guard let end = textView.selectedTextRange?.end else { return }
            let caret = textView.caretRect(for: end)
            guard !caret.isNull, !caret.isInfinite, caret.height > 0 else { return }

            let insets = textView.adjustedContentInset
            let visibleBottom = textView.contentOffset.y + textView.bounds.height - insets.bottom
            let overflow = caret.maxY + caret.height * 2 - visibleBottom
            guard overflow > 0 else { return }

            let maxOffset = textView.contentSize.height + insets.top + insets.bottom
                - textView.bounds.height
            let target = min(textView.contentOffset.y + overflow, max(maxOffset, -insets.top))
            guard target > textView.contentOffset.y else { return }
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: target), animated: false)
        }

        // MARK: Formatting commands

        /// Carries out one button from the formatting bar. The buffer stays the
        /// source of truth: a command edits characters, it never stores styling.
        func applyCommand(_ command: EditorCommand, in textView: UITextView) {
            // A tap on the bar can leave the caret where the finger was, or the
            // view without one at all; work from the last real caret instead.
            let length = (textView.text as NSString).length
            if textView.selectedRange.location > length
                || NSMaxRange(textView.selectedRange) > length {
                textView.selectedRange = NSRange(location: min(lastCaret, length), length: 0)
            }
            switch command {
            case .bold:
                wrap("**", "**", in: textView)
            case .italic:
                wrap("*", "*", in: textView)
            case .underline:
                wrap("<u>", "</u>", in: textView)
            case .bulletList:
                prefixLines(in: textView) { _ in "- " }
            case .numberedList:
                prefixLines(in: textView) { index in "\(index + 1). " }
            case .checklist:
                prefixLines(in: textView) { _ in "- [ ] " }
            case .table:
                // Always through the sheet: an empty template on the page was
                // just an invisible band with no way to type into it.
                if let block = tableBlock(at: textView.selectedRange.location, in: textView.text) {
                    parent.onTableEdit?(block.range, TableMarkdown.rows(from: block.lines))
                } else {
                    // A new table starts as an empty two-by-two grid in the
                    // sheet, not as an invisible skeleton on the page.
                    parent.onTableEdit?(textView.selectedRange, [["", ""], ["", ""]])
                }
            case .dismissKeyboard:
                textView.resignFirstResponder()
            }
            apply(to: textView, text: textView.text,
                  hideActiveLineMarkers: parent.hideActiveLineMarkers,
                  palette: parent.palette)
            keepRoomBelowCaret(in: textView)
            lastCaret = textView.selectedRange.location
            publish(textView.text)
        }

        /// Wraps the selection — or the word under the caret — and unwraps it
        /// again when it is already wrapped.
        private func wrap(_ open: String, _ close: String, in textView: UITextView) {
            let ns = textView.text as NSString
            var target = textView.selectedRange
            if target.length == 0 {
                target = wordRange(at: target.location, in: ns)
            }
            let openLength = (open as NSString).length
            let closeLength = (close as NSString).length

            if target.location >= openLength,
               NSMaxRange(target) + closeLength <= ns.length {
                let openRange = NSRange(location: target.location - openLength, length: openLength)
                let closeRange = NSRange(location: NSMaxRange(target), length: closeLength)
                if ns.substring(with: openRange) == open,
                   ns.substring(with: closeRange) == close {
                    let inner = ns.substring(with: target)
                    let full = NSRange(location: openRange.location,
                                       length: openRange.length + target.length + closeLength)
                    textView.text = ns.replacingCharacters(in: full, with: inner)
                    textView.selectedRange = NSRange(location: full.location,
                                                     length: (inner as NSString).length)
                    publish(textView.text)
                    return
                }
            }

            let inner = ns.substring(with: target)
            textView.text = ns.replacingCharacters(in: target, with: open + inner + close)
            textView.selectedRange = NSRange(location: target.location + openLength,
                                             length: (inner as NSString).length)
            publish(textView.text)
        }

        private func wordRange(at location: Int, in ns: NSString) -> NSRange {
            var start = min(max(location, 0), ns.length)
            var end = start
            while start > 0, isWordUnit(ns.character(at: start - 1)) { start -= 1 }
            while end < ns.length, isWordUnit(ns.character(at: end)) { end += 1 }
            guard start < end else { return NSRange(location: location, length: 0) }
            return NSRange(location: start, length: end - start)
        }

        private func isWordUnit(_ code: unichar) -> Bool {
            if code == 0x2D || code == 0x5F { return true }  // - and _
            guard let scalar = UnicodeScalar(code) else { return false }
            return CharacterSet.alphanumerics.contains(scalar)
        }

        /// Prefixes every selected line — a line list becomes a bullet list.
        private func prefixLines(in textView: UITextView,
                               marker: (Int) -> String) {
            let ns = textView.text as NSString
            let paragraph = ns.paragraphRange(for: textView.selectedRange)
            let block = ns.substring(with: paragraph)
            let lines = block.components(separatedBy: "\n")
            let mapped = lines.enumerated()
                .map { index, line in line.isEmpty ? line : marker(index) + line }
                .joined(separator: "\n")
            textView.text = ns.replacingCharacters(in: paragraph, with: mapped)
            textView.selectedRange = NSRange(location: paragraph.location,
                                             length: (mapped as NSString).length)
            publish(textView.text)
        }

        /// The table the caret sits in — the whole block, so the sheet can
        /// rewrite every row at once.
        func tableBlock(at caret: Int, in text: String) -> (range: NSRange, lines: [String])? {
            func isTable(_ kind: BlockLine.Kind) -> Bool {
                kind == .tableHeader || kind == .tableRow || kind == .tableDelimiter
            }
            let document = DocumentScanner.scan(text)
            let ns = text as NSString
            for (index, line) in document.lines.enumerated() {
                guard isTable(line.kind),
                      caret >= line.range.location,
                      caret <= NSMaxRange(line.range) else { continue }
                var first = index
                while first > 0, isTable(document.lines[first - 1].kind) { first -= 1 }
                var last = index
                while last + 1 < document.lines.count, isTable(document.lines[last + 1].kind) { last += 1 }
                let from = document.lines[first].range.location
                let to = NSMaxRange(document.lines[last].range)
                let block = ns.substring(with: NSRange(location: from, length: to - from))
                return (NSRange(location: from, length: to - from),
                        block.components(separatedBy: "\n"))
            }
            return nil
        }


        // MARK: Wikilink suggestions

        /// Offers note titles while the caret sits behind an unclosed `[[`.
        func updateSuggestions(in textView: UITextView) {
            guard textView.selectedRange.length == 0,
                  let context = WikilinkEditor.context(in: textView.text,
                                                       caret: textView.selectedRange.location) else {
                suggestions.show([], palette: parent.palette) { _ in }
                return
            }
            let titles = WikilinkEditor.matches(parent.noteTitles, query: context.query)
            suggestions.show(titles, palette: parent.palette) { [weak self, weak textView] title in
                guard let self, let textView else { return }
                self.complete(title, in: textView)
            }
        }

        private func complete(_ title: String, in textView: UITextView) {
            guard let context = WikilinkEditor.context(in: textView.text,
                                                       caret: textView.selectedRange.location) else {
                return
            }
            let completed = WikilinkEditor.completing(text: textView.text,
                                                      context: context,
                                                      title: title)
            textView.text = completed.text
            textView.selectedRange = NSRange(location: completed.caret, length: 0)
            parent.text = completed.text
            suggestions.show([], palette: parent.palette) { _ in }
            apply(to: textView, text: completed.text,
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
            appliedWidth = textView.bounds.width
        }
    }
}

/// Plain `UITextView`, except that pasting an image stores it in the vault and
/// inserts the embed instead of dropping a bitmap into a text buffer.
final class PasteAwareTextView: UITextView {
    var onImage: ((Data, String?) -> String?)?
    /// Called after every layout pass with the view itself.
    var onLayout: ((UITextView) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(self)
    }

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

/// A thin strip above the keyboard that offers note titles for an open
/// `[[wikilink]]`. It collapses to nothing when there is nothing to offer, so
/// it does not eat a finger's width of the page while writing prose.
final class WikilinkSuggestionsView: UIInputView {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var heightConstraint: NSLayoutConstraint!

    init() {
        super.init(frame: .zero, inputViewStyle: .keyboard)
        allowsSelfSizing = true

        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        heightConstraint.isActive = true

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor,
                                           constant: LeveeMetrics.screenMargin),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor,
                                            constant: -LeveeMetrics.screenMargin),
            stack.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 34)
        ])
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ titles: [String],
              palette: LeveePalette,
              onPick: @escaping (String) -> Void) {
        backgroundColor = UIColor(palette.background)
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for title in titles {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            button.setTitleColor(UIColor(palette.accentText), for: .normal)
            button.backgroundColor = UIColor(palette.field)
            button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
            button.layer.cornerRadius = 8
            button.addAction(UIAction { _ in onPick(title) }, for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        let height: CGFloat = titles.isEmpty ? 0 : 46
        heightConstraint.constant = height
        scroll.isHidden = titles.isEmpty
        layer.opacity = titles.isEmpty ? 0 : 1
    }
}

