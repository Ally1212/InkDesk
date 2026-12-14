import AppKit
import SwiftUI

struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var onSelection: (String) -> Void
    var editable: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        guard let editor = scroll.documentView as? NSTextView else { return scroll }
        editor.delegate = context.coordinator
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.setAccessibilityIdentifier("note-body")
        editor.setAccessibilityLabel("文档正文")
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.font = .systemFont(ofSize: 16)
        editor.textColor = .labelColor
        editor.textContainerInset = NSSize(width: 0, height: 15)
        editor.textContainer?.lineFragmentPadding = 0
        editor.defaultParagraphStyle = Self.paragraphStyle
        editor.typingAttributes[.paragraphStyle] = Self.paragraphStyle
        editor.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        editor.isEditable = editable
        if editor.string != text {
            let original = editor.selectedRange()
            let length = (text as NSString).length
            editor.string = text
            let start = min(original.location, length)
            editor.setSelectedRange(NSRange(location: start, length: min(original.length, length - start)))
        }
    }

    private static var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 7
        return style
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor

        init(_ parent: MarkdownEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            parent.text = editor.string
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            let range = editor.selectedRange()
            let content = editor.string as NSString
            let selection = range.location <= content.length && NSMaxRange(range) <= content.length
                ? content.substring(with: range) : ""
            DispatchQueue.main.async { [weak self] in self?.parent.onSelection(selection) }
        }
    }
}
