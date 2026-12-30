import SwiftUI

struct RowField: View {
    var body: some View {
        Text(Rows.shared.text.isEmpty ? " " : Rows.shared.text).sized().opacity(0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .overlay { Host(turn: Rows.shared.turn, font: Theme.native(.body)) }
    }

    private struct Host: NSViewRepresentable {
        let turn: Int
        let font: NSFont

        func makeNSView(context: Context) -> Home { Home() }
        func updateNSView(_ home: Home, context: Context) { RowText.shared.move(to: home, font) }
        static func dismantleNSView(_ home: Home, coordinator: ()) { RowText.shared.lose(home) }
    }

    final class Home: NSView {
        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            RowText.shared.focus(in: self)
        }
    }
}

final class RowText: NSTextView, NSTextViewDelegate {
    static let shared: RowText = {
        let text = RowText(frame: .zero)
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = .zero
        text.isVerticallyResizable = false
        text.isRichText = false
        text.drawsBackground = false
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.autoresizingMask = [.width, .height]
        text.insertionPointColor = NSColor(Theme.accent)
        text.delegate = text
        text.setAccessibilityLabel("Task")
        return text
    }()
    private var homes: [RowField.Home] = []
    private var turn = 0
    private var click: NSPoint?
    private let undo = UndoManager()

    func move(to home: RowField.Home, _ font: NSFont) {
        if self.font != font { self.font = font }
        load()
        if !homes.contains(home) { homes.append(home) }
        settle()
    }

    private func load() {
        if turn != Rows.shared.turn {
            turn = Rows.shared.turn
            string = Rows.shared.text
            textColor = NSColor(Theme.fg)
            undo.removeAllActions()
            let event = NSApp.currentEvent
            click = event.flatMap { [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0.locationInWindow : nil }
            setSelectedRange(NSRange(location: string.utf16.count, length: 0))
        }
    }

    func lose(_ home: RowField.Home) {
        homes.removeAll { $0 === home }
        settle()
    }

    private func settle() {
        guard let home = homes.last, superview !== home else { return }
        frame = home.bounds
        home.addSubview(self)
        focus(in: home)
    }

    func focus(in home: RowField.Home) {
        guard superview === home, let window = home.window else { return }
        window.makeFirstResponder(self)
        let turn = turn
        DispatchQueue.main.async { [self] in
            guard turn == self.turn, self.window != nil else { return }
            if let at = click {
                setSelectedRange(NSRange(location: characterIndexForInsertion(at: convert(at, from: nil)), length: 0))
                click = nil
            }
            scrollToVisible(bounds)
        }
    }

    func clicked(_ event: NSEvent) {
        guard Rows.shared.typing != nil, let window, event.window === window,
              !bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        leave { true }
    }

    private func leave(_ gone: @escaping @MainActor () -> Bool) {
        let turn = Rows.shared.turn
        Task {
            repeat { try? await Task.sleep(for: .milliseconds(30)) } while NSEvent.pressedMouseButtons != 0
            try? await Task.sleep(for: .milliseconds(30))
            if turn == Rows.shared.turn, gone() { Rows.shared.commit() }
        }
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok, Rows.shared.typing != nil { leave { [self] in window?.firstResponder !== self } }
        return ok
    }

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    func textDidChange(_ notification: Notification) { Rows.shared.text = string }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline), #selector(insertNewlineIgnoringFieldEditor), #selector(insertLineBreak),
             #selector(cancelOperation), #selector(insertTab), #selector(insertBacktab): Rows.shared.leave()
        default: return false
        }
        load()
        return true
    }
}
