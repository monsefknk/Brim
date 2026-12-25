import AppKit
import SwiftUI

/// The text of the notes. SwiftUI's own multi-line field keeps a little memory each time it's shown,
/// and can't scroll a note that's longer than its box.
struct NoteText: NSViewRepresentable {
    @Binding var text: String
    static let font = NSFont.systemFont(ofSize: 13)

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NoteScroll {
        let scroll = NoteScroll()
        scroll.note.textStorage?.delegate = context.coordinator
        return scroll
    }

    func updateNSView(_ scroll: NoteScroll, context: Context) {
        context.coordinator.changed = { text = $0 }
        // Never while a character is still being composed (accents, Japanese and so on).
        guard scroll.note.string != text, !scroll.note.hasMarkedText() else { return }
        context.coordinator.isFilling = true
        scroll.note.string = text
        context.coordinator.isFilling = false
    }

    static func dismantleNSView(_ scroll: NoteScroll, coordinator: Coordinator) { scroll.note.textStorage?.delegate = nil }

    /// Listens to the text itself: an undo doesn't always send `textDidChange`, and then the saved note
    /// would keep what was just undone.
    @MainActor final class Coordinator: NSObject, @preconcurrency NSTextStorageDelegate {
        var changed: (String) -> Void = { _ in }
        /// The text is coming from the model, which needn't hear about it.
        var isFilling = false
        func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
            if mask.contains(.editedCharacters), !isFilling { changed(storage.string) }
        }
    }
}

final class NoteScroll: NSScrollView {
    let note = NoteView(frame: .zero)

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        scrollerKnobStyle = .light
        verticalScrollElasticity = .none
        note.dress()
        documentView = note
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Whether there's more than fits. A short note leaves swipes to the notch.
    var overflows: Bool { note.frame.height > contentSize.height + 1 }
}

final class NoteView: NSTextView {
    /// Plain text the way the rest of the notch looks. AppKit's own initialiser sets up the text system.
    func dress() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        font = NoteText.font
        textColor = .white
        insertionPointColor = .white
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        autoresizingMask = .width
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 1.5
        defaultParagraphStyle = style
        typingAttributes[.paragraphStyle] = style
        setAccessibilityLabel("Notes")
    }

    /// Files belong to the notch around it; here they would only leave their path in the note.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }
}
