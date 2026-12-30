import AppKit

enum Way { case left, right, up, down }

@MainActor @Observable final class Panes {
    static let shared = Panes()
    private(set) var board: Board?
    private(set) var focused: String? {
        didSet { if focused != oldValue, let oldValue { editors[oldValue]?.text.normal() } }
    }
    @ObservationIgnored private var editors: [String: PadEditor] = [:]
    @ObservationIgnored private var owner: UUID?

    var order: [String] { board?.columns.flatMap { $0 } ?? [] }
    var names: Set<String> { Set(order) }
    var editor: PadEditor? { focused.flatMap { names.contains($0) ? editors[$0] : nil } }

    func editor(_ name: String) -> PadEditor {
        if let made = editors[name] { return made }
        let new = PadEditor(pane: true)
        new.text.home = name
        new.text.claims = { [unowned self] in focused == name }
        new.text.focusedNow = { [unowned self] in if focused != name { focused = name } }
        new.text.leave = { [unowned self] in go($0) }
        editors[name] = new
        return new
    }

    func lay(_ board: Board, owner: UUID, start: String?) {
        let old = names
        self.owner = owner
        if self.board != board { self.board = board }
        for name in order where !old.contains(name) {
            let editor = editor(name)
            Task { await editor.open(name, list: false) }
        }
        guard editor == nil else { return }
        focused = start ?? order.first
        editor?.text.claim()
    }

    func hide(owner: UUID) {
        guard owner == self.owner else { return }
        let shown = names
        board = nil
        Task { for name in shown { await editors[name]?.flush() } }
    }

    func flush() async {
        for editor in editors.values { await editor.flush() }
    }

    func go(_ way: Way) -> Bool {
        guard let board, let focused, let from = editor?.text else { return false }
        let y = from.cursor.midY, to: String?
        switch way {
        case .up, .down:
            let at = order.firstIndex(of: focused).map { way == .down ? $0 + 1 : $0 - 1 }
            to = at.flatMap { order.indices.contains($0) ? order[$0] : nil }
        case .left, .right:
            let at = board.columns.firstIndex { $0.contains(focused) }.map { way == .right ? $0 + 1 : $0 - 1 }
            func gap(_ name: String) -> CGFloat {
                let view = editor(name).view, frame = view.convert(view.bounds, to: nil)
                return max(frame.minY - y, y - frame.maxY, 0)
            }
            to = at.flatMap { board.columns.indices.contains($0) ? board.columns[$0].min { gap($0) < gap($1) } : nil }
        }
        guard let to else { return false }
        let text = editor(to).text
        text.enter(way, y: y, column: from.column)
        guard text.window?.makeFirstResponder(text) == true else { return false }
        text.follow()
        return true
    }
}
