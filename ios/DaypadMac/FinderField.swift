import SwiftUI

struct FinderField: View {
    @Binding var query: String
    let missing: Bool
    let open: () -> Void
    let close: () -> Void
    @State private var letters: [Letter] = []
    @State private var caret: Int?
    @State private var focused = false
    @State private var misses = 0
    @State private var room: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Letter: Identifiable {
        let id = UUID()
        let text: String
        let width: CGFloat

        init(_ character: Character) {
            text = String(character)
            width = (text as NSString).size(withAttributes: [.font: Theme.native(.body)]).width
        }
    }

    private var tint: Color { missing ? Theme.red : Theme.accent }
    private var bar: CGFloat { 2 * Theme.scale }
    private var x: CGFloat { letters.prefix(caret ?? letters.count).reduce(0) { $0 + $1.width } }

    var body: some View {
        HStack(spacing: 8 * Theme.scale) {
            Image(systemName: "magnifyingglass").sized().foregroundStyle(focused ? tint : Theme.muted).accessibilityHidden(true)
            line
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").sized().foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 10 * Theme.scale)
        .padding(.vertical, 6 * Theme.scale)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8 * Theme.scale)
            shape.fill(Theme.bg)
                .overlay { shape.strokeBorder(focused ? tint : Theme.muted.opacity(0.3), lineWidth: focused ? 2 : 1) }
                .shadow(color: tint.opacity(focused ? 0.45 : 0), radius: 6)
                .padding(focused ? -3 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { FinderText.shared.focus() }
        .phaseAnimator([0, -7, 6, -4, 3, 0], trigger: misses) { $0.offset(x: $1) } animation: { _ in .linear(duration: 0.05) }
        .animation(still ? nil : .bouncy(duration: 0.3), value: focused)
        .animation(still ? nil : .easeOut(duration: 0.2), value: missing)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.surface)
        .onChange(of: query, initial: true) {
            letters = letters.applying(query.map(Letter.init).difference(from: letters) { $0.text == $1.text }) ?? query.map(Letter.init)
        }
    }

    private var line: some View {
        let slide = min(0, room - x - bar), wide = max(room, letters.reduce(bar) { $0 + $1.width })
        return Text(" ").sized().frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .overlay(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Host(query: query, typed: { query = $0 }, moved: { caret = $0 }, focused: { focused = $0 }, enter: enter, leave: close)
                    if query.isEmpty {
                        Text("Find a page (⌘F)").sized().lineLimit(1).foregroundStyle(Theme.muted)
                            .frame(width: room, alignment: .leading)
                            .allowsHitTesting(false).accessibilityHidden(true)
                            .transition(.identity)
                    }
                    HStack(spacing: 0) {
                        ForEach(letters) { letter in
                            Text(letter.text).sized().fixedSize().frame(width: letter.width, alignment: .leading)
                                .transition(.asymmetric(insertion: .scale(scale: 0.3, anchor: .bottom).combined(with: .opacity), removal: .opacity))
                        }
                    }
                    .foregroundStyle(Theme.fg)
                    .animation(still ? nil : .bouncy(duration: 0.22, extraBounce: 0.15), value: letters.map(\.id))
                    .allowsHitTesting(false).accessibilityHidden(true)
                    Capsule().fill(tint).frame(width: bar).offset(x: x)
                        .opacity(focused && caret != nil ? 1 : 0)
                        .animation(still ? nil : .snappy(duration: 0.14), value: x)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                .frame(width: wide, alignment: .leading)
                .offset(x: slide)
                .animation(still ? nil : .snappy(duration: 0.14), value: slide)
            }
            .clipped()
    }

    private func enter() {
        guard missing else { return open() }
        Rows.beep()
        if !still { misses += 1 }
    }

    private struct Host: NSViewRepresentable {
        let query: String
        let typed: (String) -> Void
        let moved: (Int?) -> Void
        let focused: (Bool) -> Void
        let enter: () -> Void
        let leave: () -> Void

        func makeNSView(context: Context) -> NSView {
            let host = NSView(), text = FinderText.shared
            text.font = Theme.native(.body)
            text.frame = host.bounds
            host.addSubview(text)
            return host
        }

        func updateNSView(_ host: NSView, context: Context) {
            let text = FinderText.shared
            guard text.superview === host else { return }
            (text.typed, text.moved, text.focused, text.enter, text.leave) = (typed, moved, focused, enter, leave)
            text.show(query)
        }
    }
}

final class FinderText: NSTextView, NSTextViewDelegate {
    static let shared: FinderText = {
        let text = FinderText(frame: .zero)
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.textContainerInset = .zero
        text.isVerticallyResizable = false
        text.isRichText = false
        text.drawsBackground = false
        text.allowsUndo = true
        text.isContinuousSpellCheckingEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextCompletionEnabled = false
        text.inlinePredictionType = .no
        text.autoresizingMask = [.width, .height]
        text.textColor = .clear
        text.insertionPointColor = .clear
        text.selectedTextAttributes = [.backgroundColor: NSColor(Theme.accent).withAlphaComponent(0.3)]
        text.delegate = text
        text.setAccessibilitySubrole(.searchField)
        text.setAccessibilityLabel("Find a page")
        return text
    }()
    var typed: (String) -> Void = { _ in }
    var moved: (Int?) -> Void = { _ in }
    var focused: (Bool) -> Void = { _ in }
    var enter: () -> Void = {}
    var leave: () -> Void = {}
    private var quiet = false
    private let undo = UndoManager()

    @discardableResult func focus() -> Bool {
        guard let window, !isHiddenOrHasHiddenAncestor, window.makeFirstResponder(self) else { return false }
        selectAll(nil)
        return true
    }

    func show(_ query: String) {
        guard string != query else { return }
        quiet = true
        string = query
        quiet = false
        undo.removeAllActions()
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { focused(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { focused(false) }
        return ok
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        report()
    }

    private func report() {
        typed(string.components(separatedBy: .newlines).joined(separator: " "))
        textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification))
    }

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    func textDidChange(_ notification: Notification) { report() }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !quiet else { return }
        let range = selectedRange()
        moved(range.length > 0 ? nil : (string as NSString).substring(to: range.location).count)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline), #selector(insertNewlineIgnoringFieldEditor), #selector(insertLineBreak): enter()
        case #selector(cancelOperation): leave()
        case #selector(insertTab): window?.selectNextKeyView(self)
        case #selector(insertBacktab): window?.selectPreviousKeyView(self)
        default: return false
        }
        return true
    }
}
