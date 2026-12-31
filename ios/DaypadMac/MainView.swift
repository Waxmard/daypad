import SwiftUI

extension NSWindow {
    var inSidebar: Bool { (firstResponder as? NSTableView).map { $0.selectedRow >= 0 } ?? false }

    func enterPage() {
        let text = PadEditor.current.text
        makeFirstResponder(text.window === self ? text : nil)
    }

    var sidebar: NSTableView? {
        func table(in view: NSView) -> NSTableView? {
            view as? NSTableView ?? view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        var view = FinderText.shared.window === self ? FinderText.shared.superview : nil
        while let up = view {
            if let hit = table(in: up) { return hit }
            view = up.superview
        }
        return nil
    }

    func enterSidebar() -> Bool {
        guard let sidebar, !sidebar.isHiddenOrHasHiddenAncestor else { return false }
        return sidebar.selectedRow >= 0 && makeFirstResponder(sidebar)
    }

    func leaveSidebar() {
        Rows.shared.unpark()
        enterPage()
    }
}

extension Rows {
    func handle(_ e: NSEvent, in window: NSWindow?) -> Bool {
        guard let window, window.isMainWindow, window.attachedSheet == nil, !(window.firstResponder is NSText),
              e.modifierFlags.isDisjoint(with: [.command, .option]) else { return false }
        let key = Self.name(e), sidebar = window.inSidebar
        if key == "tab" {
            pick(nil)
            return false
        }
        let vim = UserDefaults.standard.bool(forKey: "vim")
        if sidebar {
            if ["return", "right", "escape"].contains(key) || vim && keys.typed.isEmpty && ["l", "^l"].contains(key) {
                keys = RowKeys()
                window.leaveSidebar()
                return true
            }
            guard RowKeys.always[key] == nil else {
                keys = RowKeys()
                return false
            }
            let (command, used) = keys.press(key, vim: vim)
            switch command {
            case .down: send(.browse(.down))
            case .up: send(.browse(.up))
            case .first: send(.browse(.first))
            case .last: send(.browse(.last))
            case let command? where command.global: send(command)
            default: break
            }
            return used
        }
        if keys.typed.isEmpty {
            if ["escape", "space", "return", "delete"].contains(key), selected == nil { return false }
        }
        let (command, used) = keys.press(key, vim: vim)
        if page == "text", command?.global != true { return used && command == nil && !keys.typed.isEmpty }
        if let command { send(command) }
        return used
    }

    private static func name(_ e: NSEvent) -> String {
        let names: [UInt16: String] = [
            125: "down", 126: "up", 115: "home", 119: "end", 49: "space", 36: "return", 76: "return", 51: "delete", 117: "delete",
            53: "escape", 48: "tab", 124: "right",
        ]
        return names[e.keyCode] ?? (e.modifierFlags.contains(.control) ? "^" : "") + (e.charactersIgnoringModifiers ?? "")
    }
}

private func hit(_ query: String, in name: String) -> (rank: Int, range: Range<String.Index>)? {
    let start: String.CompareOptions = [.caseInsensitive, .anchored]
    if let range = name.range(of: query, options: start) { return (0, range) }
    for word in name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
        if let range = name.range(of: query, options: start, range: word.startIndex..<word.endIndex) { return (1, range) }
    }
    return name.range(of: query, options: .caseInsensitive).map { (2, $0) }
}

private func matches<T>(_ items: [T], _ query: String, by name: (T) -> String) -> [T] {
    guard !query.isEmpty else { return items }
    let ranks = items.map { hit(query, in: name($0))?.rank }
    return (0...2).flatMap { rank in zip(items, ranks).filter { $0.1 == rank }.map(\.0) }
}

private struct ShortcutsRow: View {
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Button { Rows.shared.send(.keys) } label: {
                HStack(spacing: 8 * Theme.scale) {
                    Image(systemName: "keyboard").sized()
                    Text("Keyboard Shortcuts").sized().lineLimit(2)
                    Spacer(minLength: 0)
                    Text("⌘?").sized()
                }
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 16)
                .padding(.vertical, 10 * Theme.scale)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Keyboard Shortcuts")
        }
        .background(Theme.surface)
    }
}

struct MainView<Detail: View>: View {
    let snapshot: Snapshot
    let scope: Set<String>
    @Binding var selection: String?
    let filter: ([String]?) -> Void
    let order: [String]
    let arrange: (([String]) -> Void)?
    let update: (Prefs) -> Bool
    let create: () -> Void
    @ViewBuilder let detail: () -> Detail
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var query = ""
    @State private var monitor: Any?
    @Environment(\.prefs) private var prefs
    @Environment(\.accessibilityReduceMotion) private var still

    private var sidebar: CGFloat { min(280 * Theme.scale, 420) }
    private var search: Binding<String> { $query.animation(still ? nil : .snappy(duration: 0.25)) }
    private let fixed = [("Tasks", "list.bullet", "next"), ("Done", "checkmark.circle", "done")]

    private func tiles(_ query: String) -> (sections: [Snapshot.Section], lists: [Snapshot.Section]) {
        let scope = query.isEmpty ? self.scope : []
        let all = matches(ranked(snapshot.tiles(in: scope), order, by: \.name), query, by: \.name)
        return (all.filter { $0.list != true }, all.filter { $0.list == true })
    }

    private func fixed(_ query: String) -> [(String, String, String)] { matches(fixed, query, by: \.0) }

    private func best(_ query: String) -> String? {
        let tiles = tiles(query)
        let firsts = fixed(query).prefix(1).map { ($0.0, $0.2) } + (tiles.sections.prefix(1) + tiles.lists.prefix(1)).map { ($0.name, "/" + $0.name) }
        return matches(firsts, query, by: \.0).first?.1
    }

    var body: some View {
        let tiles = tiles(query), fixed = fixed(query), missing = !query.isEmpty && fixed.isEmpty && tiles.sections.isEmpty && tiles.lists.isEmpty
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $selection) {
                ForEach(fixed, id: \.2) { page($0, $1, $2) }
                group("Sections", tiles.sections)
                group("Lists", tiles.lists)
                if missing {
                    Text("No matches").sized().foregroundStyle(Theme.muted)
                }
            }
            .environment(\.defaultMinListRowHeight, 24 * Theme.scale)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) {
                FinderField(query: search, missing: missing, open: {
                    if !query.isEmpty, let best = best(query) { selection = best }
                    leave()
                }, close: leave)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { ShortcutsRow() }
            .background(Theme.surface)
            .font(Theme.type(.body))
            .navigationSplitViewColumnWidth(min: 220, ideal: sidebar, max: 400 * Theme.scale)
            .toolbar {
                FilterMenu(snapshot: snapshot, picked: scope, pick: filter)
                Button(action: create) { Label("New section or list", systemImage: "rectangle.badge.plus") }
                    .help("New section or list")
            }
        } detail: {
            detail()
                .font(Theme.type(.body))
        }
        .font(.body)
        .onChange(of: Rows.shared.sent) { _, sent in
            switch sent?.command {
            case .find: find()
            case .next: step(1)
            case .previous: step(-1)
            case .sidebar: toggle()
            case .enterSidebar: enterSidebar()
            case .browse(let move): browse(move)
            case .page: enter()
            default: break
            }
        }
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { e in
                MainActor.assumeIsolated {
                    if e.type == .keyDown { return Rows.shared.handle(e, in: e.window) }
                    RowText.shared.clicked(e)
                    clicked(e)
                    return false
                } ? nil : e
            }
        }
        .onDisappear { monitor.map(NSEvent.removeMonitor) }
    }

    private func clicked(_ e: NSEvent) {
        guard e.type == .leftMouseDown, !e.modifierFlags.contains(.control), let window = e.window else { return }
        var view = window.contentView?.superview?.hitTest(e.locationInWindow)
        while let up = view, !(up is NSTableView) { view = up.superview }
        guard let table = view as? NSTableView else { return }
        let row = table.row(at: table.convert(e.locationInWindow, from: nil))
        guard row >= 0 else { return }
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { if table.selectedRow == row { window.enterPage() } }
        }
    }

    private func enter() {
        DispatchQueue.main.async { NSApp.windows.first(where: \.isMainWindow)?.enterPage() }
    }

    private func find() {
        columns = .all
        Task { @MainActor in
            for _ in 0..<10 where !FinderText.shared.focus() { try? await Task.sleep(for: .milliseconds(30)) }
        }
    }

    private func pages(_ query: String) -> [String] {
        let tiles = tiles(query)
        return fixed(query).map(\.2) + (tiles.sections + tiles.lists).map { "/" + $0.name }
    }

    private func toggle() {
        guard columns != .detailOnly else { return enterSidebar() }
        let window = NSApp.mainWindow, finding = window?.firstResponder === FinderText.shared, inside = window?.inSidebar == true
        withAnimation(Theme.motion(.default)) { columns = .detailOnly }
        if finding { leave() } else if inside { window?.leaveSidebar() }
    }

    private func enterSidebar() {
        guard let window = NSApp.mainWindow, columns == .detailOnly || !window.inSidebar else { return }
        Rows.shared.park()
        withAnimation(Theme.motion(.default)) { columns = .all }
        let pages = pages(query)
        if !pages.contains(selection ?? "") { selection = pages.first }
        Task { @MainActor in
            for _ in 0..<20 {
                if window.enterSidebar() { return }
                try? await Task.sleep(for: .milliseconds(30))
            }
            Rows.shared.unpark()
            Rows.beep()
        }
    }

    private func browse(_ move: SidebarMove) {
        let pages = pages(query), at = selection.flatMap(pages.firstIndex)
        guard let last = pages.indices.last else { return Rows.beep() }
        let to = switch move {
        case .down: at.map { min($0 + 1, last) } ?? 0
        case .up: at.map { max($0 - 1, 0) } ?? last
        case .first: 0
        case .last: last
        }
        selection = pages[to]
        DispatchQueue.main.async {
            if let table = NSApp.mainWindow?.sidebar, table.selectedRow >= 0 { table.scrollRowToVisible(table.selectedRow) }
        }
    }

    private func leave() {
        FinderText.shared.window?.makeFirstResponder(nil)
        DispatchQueue.main.async { search.wrappedValue = "" }
        settle()
    }

    private func settle() {
        Task { @MainActor in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(30))
                guard let window = NSApp.mainWindow, window.attachedSheet == nil, window.firstResponder !== FinderText.shared else { return }
                if window.firstResponder !== PadEditor.current.text { window.enterPage() }
            }
        }
    }

    private func step(_ by: Int) {
        let tiles = tiles(""), tags = (tiles.sections + tiles.lists).map { "/" + $0.name }
        guard !tags.isEmpty else { return Rows.beep() }
        let at = selection.flatMap(tags.firstIndex)
        selection = tags[at.map { ($0 + by + tags.count) % tags.count } ?? (by > 0 ? 0 : tags.count - 1)]
        enter()
    }

    private func page(_ title: String, _ image: String, _ tag: String) -> some View {
        Label { Text(lit(title)).sized() } icon: { Image(systemName: image).sized() }.tag(tag)
    }

    @ViewBuilder private func group(_ title: String, _ sections: [Snapshot.Section]) -> some View {
        if !sections.isEmpty {
            Section {
                ForEach(sections) { section in
                    row(section)
                        .accessibilityActions {
                            if let arrange, query.isEmpty {
                                Button("Move Earlier") { shift(section.name, -1, in: sections.map(\.name), arrange) }
                                Button("Move Later") { shift(section.name, 1, in: sections.map(\.name), arrange) }
                            }
                        }
                        .tag("/" + section.name)
                }
                .onMove(perform: query.isEmpty ? arrange.map { arrange in
                    { from, to in
                        var names = sections.map(\.name)
                        names.move(fromOffsets: from, toOffset: to)
                        if names != sections.map(\.name) { arrange(names) }
                    }
                } : nil)
            } header: {
                HStack {
                    Text(title).font(Theme.type(.subheadline, .semibold)).layoutPriority(1)
                    if title == "Sections" {
                        Spacer(minLength: 0)
                        SortMenu(update: update).padding(.trailing, 12)
                    }
                }
            }
        }
    }

    private func shift(_ name: String, _ by: Int, in names: [String], _ arrange: ([String]) -> Void) {
        guard let at = names.firstIndex(of: name), names.indices.contains(at + by) else { return }
        var names = names
        names.swapAt(at, at + by)
        arrange(names)
    }

    private func lit(_ name: String) -> AttributedString {
        var text = AttributedString(name)
        if let range = hit(query, in: name)?.range, let range = Range(range, in: text) {
            text[range].foregroundColor = Theme.accent
            text[range].font = Theme.type(.body, .bold)
        }
        return text
    }

    private func row(_ section: Snapshot.Section) -> some View {
        let list = section.list == true
        let count = list ? section.tasks.filter { $0.depth == 0 }.count : section.openCount
        return HStack(spacing: 8 * Theme.scale) {
            if !list {
                Circle().fill(prefs.color(section.name)).frame(width: 10 * Theme.scale, height: 10 * Theme.scale)
            }
            Text(lit(section.name)).sized().lineLimit(2).contentTransition(.identity)
            Spacer(minLength: 0)
            Text("\(count)").sized().foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.name)
        .accessibilityValue(list ? "\(count) \(count == 1 ? "item" : "items")" : "\(count) open")
    }
}
