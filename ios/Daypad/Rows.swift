import SwiftUI

enum RowMove: String {
    case earlier = "Move Earlier", later = "Move Later", nest = "Make Subtask of Previous Task", promote = "Move Up a Level"
}

enum SidebarMove { case down, up, first, last }

enum RowCommand: Equatable {
    case down, up, first, last, clear
    case type, tick, delete, bench, fold, foldAll, unfoldAll, move(RowMove), sub, top, send(String)
    case add, section, find, next, previous, sidebar, keys, page(String), enterSidebar, browse(SidebarMove), filter

    var global: Bool {
        switch self {
        case .add, .section, .find, .next, .previous, .sidebar, .keys, .page, .enterSidebar, .browse, .filter: true
        default: false
        }
    }
}

struct TaskRow: Equatable {
    let id: String
    let item: Snapshot.Item
    let card: String
    var section = ""
    var spot: Day.Spot?

    var prefix: String { String(id.dropLast(item.label.count)) }
}

struct RowKeys {
    static let always: [String: RowCommand] = [
        "down": .down, "up": .up, "home": .first, "end": .last, "space": .tick, "return": .type, "delete": .delete, "escape": .clear,
    ]
    private static let vim: [String: RowCommand] = [
        "j": .down, "k": .up, "f": .filter, "gg": .first, "G": .last, "i": .type, "dd": .delete, "o": .add,
        "/": .find, "^n": .next, "^b": .previous, "?": .keys, "gt": .next, "gT": .previous, "^p": .find, "^h": .enterSidebar,
    ]
    private(set) var typed = ""

    mutating func press(_ key: String, vim: Bool) -> (command: RowCommand?, used: Bool) {
        let before = typed
        typed = ""
        if before.isEmpty, let hit = Self.always[key] { return (hit, true) }
        guard vim else { return (nil, !before.isEmpty) }
        if let hit = Self.vim[before + key] { return (hit, true) }
        if before.isEmpty, ["g", "d"].contains(key) {
            typed = key
            return (nil, true)
        }
        return (nil, !before.isEmpty)
    }
}

func landed(_ id: String?, _ old: [TaskRow], _ new: [TaskRow]) -> String? {
    guard let id else { return nil }
    if new.contains(where: { $0.id == id }) { return id }
    guard let at = old.firstIndex(where: { $0.id == id }), !new.isEmpty else { return nil }
    let same = old.count == new.count ? new.indices.filter { new[$0].item.text == old[at].item.text } : []
    return new[same.min { abs($0 - at) < abs($1 - at) } ?? min(at, new.count - 1)].id
}

@MainActor @Observable final class Rows {
    struct Sent: Equatable {
        let command: RowCommand
        let id: String
        let n: Int
    }

    static let shared = Rows()
    private(set) var page = ""
    private(set) var selected: String?
    private(set) var sent: Sent?
    private(set) var typing: Typed?
    private(set) var waiting: [Typed] = []
    private(set) var renamed: Typed?
    private(set) var turn = 0
    private(set) var prefix = ""
    var text = ""
    var doomed: TaskRow?
    var sections: [String] = []
    var home = ""
    @ObservationIgnored var keys = RowKeys()
    @ObservationIgnored var save: (Typed) -> Void = { _ in }
    @ObservationIgnored private var rows: [TaskRow] = []
    @ObservationIgnored private var after: (id: String, command: RowCommand?)?
    @ObservationIgnored private var parked: String?

    #if os(macOS)
    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Rows.shared.quit() }
        }
    }
    #endif

    static func add() {
        if Theme.touch { Router.shared.adding = true } else { shared.send(.add) }
    }

    func show(_ page: String, _ rows: [TaskRow]) {
        guard !Theme.touch else { return }
        var seen = Set<String>()
        let new = rows.filter { seen.insert($0.id).inserted }
        if page == self.page { settle(new) } else { commit() }
        pick(page == self.page ? landed(selected, self.rows, new) : nil)
        self.rows = new
        if page != self.page {
            self.page = page
            keys = RowKeys()
            after = nil
            parked = nil
        }
        if let hit = after, rows.contains(where: { $0.id == hit.id }) {
            after = nil
            pick(hit.id)
            if let command = hit.command { fire(command) }
        }
    }

    private func settle(_ new: [TaskRow]) {
        guard var typed = typing, waiting.isEmpty else { return }
        let target = typed.old, id = prefix + target.label
        guard !new.contains(where: { $0.id == id }) else { return }
        guard let next = landed(id, rows, new), let row = new.first(where: { $0.id == next }), row.item.text == target.text else {
            commit()
            return
        }
        typed.old = row.item
        typing = typed
    }

    func pick(_ id: String?) {
        if !Theme.touch, id != selected { selected = id }
    }

    func park() {
        parked = selected
        pick(nil)
    }

    func unpark() {
        pick(rows.contains { $0.id == parked } ? parked : rows.first?.id)
        parked = nil
    }

    func send(_ command: RowCommand) {
        guard let was = typing else { return fire(command) }
        let id = prefix + was.old.label, typed = commit()
        run(command, on: typed.map { prefix + $0.item.label } ?? id)
    }

    func click(_ command: RowCommand, on id: String) {
        let typed = commit() ?? (rows.contains { $0.id == id } ? nil : renamed)
        run(command, on: typed.map { prefix + $0.moved(String(id.dropFirst(prefix.count))) } ?? id)
    }

    private func run(_ command: RowCommand, on id: String?) {
        guard let id, !command.global, !rows.contains(where: { $0.id == id }) else {
            if let id { pick(id) }
            return fire(command)
        }
        after = (id, command)
    }

    private func fire(_ command: RowCommand) {
        let at = rows.firstIndex { $0.id == selected }
        switch command {
        case .down: pick(at.map { rows[min($0 + 1, rows.count - 1)].id } ?? rows.first?.id)
        case .up: pick(at.map { rows[max($0 - 1, 0)].id } ?? rows.last?.id)
        case .first: pick(rows.first?.id)
        case .last: pick(rows.last?.id)
        case .clear: pick(nil)
        default:
            sent = Sent(command: command, id: selected ?? "", n: (sent?.n ?? 0) + 1)
            if command == .type, let at { type(rows[at]) }
        }
    }

    private func type(_ row: TaskRow) {
        prefix = row.prefix
        text = row.item.text
        after = nil
        turn += 1
        typing = Typed(old: row.item, section: row.section, spot: row.spot)
        pick(row.id)
    }

    @discardableResult func commit() -> Typed? {
        guard var typed = typing else { return nil }
        typing = nil
        typed.text = squeeze(text)
        guard !typed.text.isEmpty, typed.text != typed.old.text else { return nil }
        waiting.append(typed)
        renamed = typed
        save(typed)
        return typed
    }

    func leave() {
        guard let was = typing else { return }
        let typed = commit()
        let id = prefix + (typed?.item ?? was.old).label
        if rows.contains(where: { $0.id == id }) { pick(id) } else { after = (id, nil) }
    }

    func done(_ typed: Typed) {
        if let at = waiting.firstIndex(of: typed) { waiting.remove(at: at) }
    }

    func restore(_ typed: Typed) -> Bool {
        done(typed)
        guard typing == nil, let row = rows.first(where: { $0.item.label == typed.old.label && $0.spot == typed.spot }) else { return false }
        type(row)
        text = typed.text
        return true
    }

    func quit() {
        commit()
        for typed in waiting { _ = try? Box.send(typed) }
    }

    func shown(_ item: Snapshot.Item, _ id: String) -> String {
        waiting.last { id == prefix + $0.old.label }?.text ?? item.text
    }

    func types(_ id: String) -> Bool { typing.map { prefix + $0.old.label == id } ?? false }

    static func beep() {
        #if os(macOS)
        NSSound.beep()
        #endif
    }
}

extension View {
    func commands(_ page: String, _ rows: [TaskRow], act: @escaping (RowCommand, TaskRow?) -> Bool) -> some View {
        onChange(of: rows, initial: true) { Rows.shared.show(page, rows) }
            .onChange(of: Rows.shared.sent) { _, sent in
                guard let sent, !sent.command.global, sent.command != .type else { return }
                if !act(sent.command, rows.first { $0.id == sent.id }) { Rows.beep() }
            }
    }

    func marked(_ id: String) -> some View {
        let on = Rows.shared.selected == id
        return washed(Theme.accent, on: on, in: RoundedRectangle(cornerRadius: 8).inset(by: -6))
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    func follows(_ rows: [TaskRow], scroll: @escaping (String) -> Void) -> some View {
        onChange(of: Rows.shared.selected) { _, id in
            if let row = rows.first(where: { $0.id == id }) { scroll(row.card) }
        }
    }

    @ViewBuilder func types(_ id: String) -> some View {
        #if os(macOS)
        if Rows.shared.types(id) {
            RowField()
        } else {
            onTapGesture { Rows.shared.click(.type, on: id) }
                .accessibilityAction { Rows.shared.click(.type, on: id) }
        }
        #else
        self
        #endif
    }
}

@MainActor extension Card {
    var shown: [Snapshot.Item] { Router.shared.folded.contains(id) ? [top] : [top] + subs }
}
