import AppKit
import SwiftUI

/// The source text area: a plain `NSTextView` (15 pt, 1.5 line pitch via `lineSpacing`, 12x14 padding) so the caret, focus and
/// IME behave natively and `⌘←/→` can be overridden by the window's key monitor. The placeholder is drawn
/// by the SwiftUI side. Spec 03 §4.
struct SourceTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// Changes when the editor should take focus; the caret goes to the end.
    var focusRequest: Int
    var onFocusChange: (Bool) -> Void

    static let font = NSFont.systemFont(ofSize: 15)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = FocusReportingTextView()
        textView.delegate = context.coordinator
        textView.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.parent.onFocusChange(focused)
        }
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = Self.font
        textView.textColor = NSColor(Tokens.Palette.text)
        textView.insertionPointColor = NSColor(Tokens.Palette.accent)
        textView.selectedTextAttributes = [.backgroundColor: NSColor(Tokens.Palette.selection)]
        // The line spacing goes below each line, so the first line moves up by it; the inset puts it back.
        textView.textContainerInset = NSSize(width: 14, height: 12 + Self.extraLineSpacing)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel("Text to translate")

        textView.defaultParagraphStyle = Self.paragraphStyle
        textView.typingAttributes = Self.attributes

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.documentView = textView
        textView.string = text
        context.coordinator.handledFocusRequest = focusRequest
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
            textView.textStorage?.setAttributes(Self.attributes, range: NSRange(location: 0, length: (text as NSString).length))
        }
        if context.coordinator.handledFocusRequest != focusRequest {
            context.coordinator.handledFocusRequest = focusRequest
            // Next turn: on the first open the view isn't in the window yet.
            DispatchQueue.main.async { [weak textView] in
                guard let textView, let window = textView.window else { return }
                window.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
                textView.scrollRangeToVisible(textView.selectedRange())
            }
        }
    }

    /// Half a line of extra space between lines (the look of `lineHeightMultiple = 1.5`). `lineSpacing` and not
    /// `lineHeightMultiple`: TextKit sizes the caret to the line fragment, so a 1.5 multiple drew a caret half a
    /// line taller than the text, while `lineSpacing` is added outside the caret's height.
    static let extraLineSpacing: CGFloat = (font.ascender - font.descender + font.leading).rounded(.up) * 0.5

    private static var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = extraLineSpacing
        return style
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor(Tokens.Palette.text), .paragraphStyle: paragraphStyle]
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SourceTextEditor
        var handledFocusRequest = 0

        init(_ parent: SourceTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}

/// Reports first-responder changes so the pane can draw its focus border.
final class FocusReportingTextView: NSTextView {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange?(false) }
        return resigned
    }
}
