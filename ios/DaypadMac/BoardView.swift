import SwiftUI

struct BoardView: View {
    let snapshot: Snapshot
    let scope: Set<String>
    let group: (String) -> Binding<String>
    let update: (Prefs) -> Bool
    @State private var id = UUID()
    @AppStorage("vim") private var vim = false
    @Environment(\.prefs) private var prefs

    private struct Shape: Equatable {
        let n: Int
        let size: CGSize
        let scope: Set<String>
        let places: [String: String]?
        let order: [String]?
        let groups: [[String]]
    }

    private var panes: Panes { .shared }
    private var gap: CGFloat { 16 * Theme.scale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { space in
                let width = space.size.width - 2 * gap
                let n = max(Int((width + gap) / (240 * Theme.scale + gap)), 1)
                ZStack {
                    if let board = panes.board {
                        if board.columns.isEmpty {
                            ContentUnavailableView("No sections shown", systemImage: "rectangle.3.group",
                                                   description: Text("Use Sections on the board in the toolbar to show one."))
                        } else {
                            ScrollView {
                                layout(board, share(board.count, of: width))
                                    .padding(gap)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .frame(width: space.size.width, height: space.size.height)
                .onChange(of: Shape(n: n, size: space.size, scope: scope, places: prefs.board, order: prefs.sectionOrder,
                                    groups: snapshot.groups.map { $0.sections.map(\.name) }), initial: true) {
                    lay(n, space.size)
                }
            }
            if let error = panes.order.lazy.compactMap({ panes.editor($0).error }).first {
                Text(error).font(Theme.type(.footnote)).foregroundStyle(Theme.red).padding(.horizontal)
            }
            if vim, let editor = panes.editor {
                NativeHost(view: editor.bar).frame(height: editor.bar.fittingSize.height).id(panes.focused)
            }
        }
        .paper()
        .commands("text", []) { command, _ in
            guard command == .foldAll || command == .unfoldAll else { return panes.editor?.act(command) ?? false }
            return panes.order.map { panes.editor($0).act(command) }.contains(true)
        }
        .clears(snapshot.sections(in: []).filter { $0.openCount == 0 && !$0.tasks.isEmpty }.map(\.name))
        .onChange(of: prefs) { dress() }
        .onChange(of: vim) { dress() }
        .onChange(of: snapshot) { old, new in
            let was = Dictionary(old.sections(in: []).map { ($0.name, $0) }) { a, _ in a }
            for section in new.sections(in: []) where panes.names.contains(section.name) && was[section.name] != section {
                Task { await panes.editor(section.name).sync() }
            }
        }
        .onDisappear { panes.hide(owner: id) }
        .navigationTitle("Tasks")
        .toolbar {
            Menu {
                ForEach(ranked(snapshot.sections(in: []), prefs.sectionOrder ?? [], by: \.name)) { section in
                    PlacePicker(title: section.name, place: place(section.name))
                }
            } label: { Label("Sections on the board", systemImage: "rectangle.3.group") }
                .help("Sections on the board")
            Button { Rows.add() } label: { Label("Add task", systemImage: "plus") }
        }
    }

    private func place(_ name: String) -> Binding<Prefs.Place> {
        Binding(get: { prefs.place(name) }, set: { place in
            var new = prefs
            new.board = (prefs.board ?? [:]).merging([name: place.rawValue]) { $1 }
            _ = update(new)
        })
    }

    private func share(_ count: Int, of width: CGFloat) -> CGFloat { min((width + gap) / CGFloat(count) - gap, 680 * Theme.scale) }

    private func height(_ section: Snapshot.Section, _ width: CGFloat) -> CGFloat {
        let scale = Theme.scale, items = section.cards().flatMap { [$0.top] + $0.subs }
        guard !items.isEmpty else { return 58 * scale + NSLayoutManager().defaultLineHeight(for: Theme.native(.body)) }
        let lines = items.map { String(repeating: "  ", count: $0.depth) + ($0.done ? "- [x] " : "- [ ] ") + $0.text }
        let folds = Outline.folds(lines), heads = Dictionary(folds.map { ($0.head, $0) }) { a, _ in a }
        let shut = Outline.hidden(folds, panes.editor(section.name).closed(section.name, in: lines.joined(separator: "\n")))
        return items.indices.reduce(52 * scale) { sum, row in
            guard !shut.contains(where: { $0.lowerBound < row && row <= $0.upperBound }) else { return sum }
            let depth = items[row].depth
            let tail = PadText.tail(heads[row].flatMap { PadText.count(lines, $0) })
            let room = max(1, width - (48 + 24 * CGFloat(depth)) * scale - tail)
            let box = (items[row].text as NSString).boundingRect(
                with: NSSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: Theme.native(depth == 0 ? .body : .subheadline)])
            return sum + (depth == 0 ? 6 : 3) * scale + box.height
        }
    }

    private func tall(_ board: Board, _ width: CGFloat) -> CGFloat {
        let sizes = Dictionary(snapshot.sections(in: scope).map { ($0.name, height($0, width)) }) { a, _ in a }
        func sum(_ names: [String]) -> CGFloat { names.reduce(0) { $0 + (sizes[$1] ?? 0) } }
        let heading = board.titled ? 31 * Theme.scale : 0
        let lanes = board.lanes.map { lane in
            lane.reduce(28 * Theme.scale * CGFloat(lane.count - 1)) { $0 + heading + ($1.columns.map(sum).max() ?? 0) }
        }
        return max(board.side.isEmpty ? 0 : heading + sum(board.side), lanes.max() ?? 0) + 2 * gap
    }

    private func lay(_ most: Int, _ size: CGSize) {
        let width = size.width - 2 * gap
        func board(_ n: Int) -> Board {
            snapshot.board(n, in: scope, prefs: prefs, size: { height($0, share($1, of: width)) })
        }
        let full = board(most)
        let least = min(most, (full.side.isEmpty ? 0 : 1) + max(1, full.groups.filter { $0.name != "Both" }.count))
        let best = (least..<most).lazy.map(board).first { tall($0, share($0.count, of: width)) <= size.height } ?? full
        dress(best.columns.flatMap { $0 })
        let busy = Set(snapshot.sections(in: scope).filter { $0.openCount > 0 }.map(\.name))
        panes.lay(best, owner: id, start: best.columns.flatMap { $0 }.first(where: busy.contains))
    }

    private func dress(_ names: [String]? = nil) {
        for name in names ?? panes.order {
            let editor = panes.editor(name)
            editor.setVim(vim)
            editor.style(prefs.color(name), hidesBench: true)
        }
    }

    private func layout(_ board: Board, _ width: CGFloat) -> some View {
        let shape = board.stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 28 * Theme.scale))
            : AnyLayout(HStackLayout(alignment: .top, spacing: gap))
        return shape {
            if !board.side.isEmpty {
                VStack(alignment: .leading, spacing: 10 * Theme.scale) {
                    if board.titled { heading("Pinned") }
                    column(board.side, width)
                }
                .frame(width: width, alignment: .leading)
            }
            ForEach(board.lanes, id: \.[0].id) { lane in
                let k = CGFloat(lane[0].columns.count)
                VStack(alignment: .leading, spacing: 28 * Theme.scale) {
                    ForEach(lane) { group in
                        VStack(alignment: .leading, spacing: 10 * Theme.scale) {
                            if board.titled { heading(group.name) }
                            HStack(alignment: .top, spacing: gap) {
                                ForEach(group.columns.indices, id: \.self) { column(group.columns[$0], width) }
                            }
                        }
                    }
                }
                .frame(width: k * width + (k - 1) * gap, alignment: .leading)
            }
        }
    }

    private func heading(_ name: String) -> some View {
        HStack(spacing: 10 * Theme.scale) {
            Text(name).font(Theme.type(.title3, .bold)).accessibilityAddTraits(.isHeader)
            Rectangle().fill(Theme.muted.opacity(0.4)).frame(height: 1).accessibilityHidden(true)
        }
    }

    private func column(_ names: [String], _ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12 * Theme.scale) {
            ForEach(names, id: \.self) { name in
                BoardPane(name: name, section: snapshot.sections(in: []).first { $0.name == name }, group: group(name),
                          place: place(name), update: update)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

private struct BoardPane: View {
    let name: String
    let section: Snapshot.Section?
    let group: Binding<String>
    let place: Binding<Prefs.Place>
    let update: (Prefs) -> Bool
    @State private var hovered = false
    @State private var coloring = false
    @Environment(\.prefs) private var prefs
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let editor = Panes.shared.editor(name), focused = Panes.shared.focused == name
        let shape = RoundedRectangle(cornerRadius: 8 * Theme.scale)
        VStack(alignment: .leading, spacing: 2 * Theme.scale) {
            HStack(spacing: 8 * Theme.scale) {
                Button { Rows.shared.send(.page("/" + name)) } label: {
                    Text(name).font(Theme.type(.headline)).foregroundStyle(prefs.color(name)).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Open \(name)")
                .accessibilityAddTraits(.isHeader)
                .contextMenu { items }
                Spacer(minLength: 0)
                Menu { items } label: {
                    Image(systemName: "ellipsis").font(Theme.type(.headline)).foregroundStyle(Theme.muted)
                        .frame(width: 28 * Theme.scale).contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")
                .accessibilityLabel("More for \(name)")
                .popover(isPresented: $coloring) { Swatches(name: name, update: update) }
                .opacity(hovered || coloring || voiceOver ? 1 : 0)
            }
            NativeHost(view: editor.view).frame(height: editor.height)
        }
        .padding(8 * Theme.scale)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: shape)
        .overlay { shape.strokeBorder(focused ? prefs.color(name) : Theme.muted.opacity(0.3), lineWidth: focused ? 2 : 1) }
        .onHover { hovered = $0 }
    }

    @ViewBuilder private var items: some View {
        if let section {
            SectionItems(section: section, group: group) { coloring = true }
            PlacePicker(title: "Show as", place: place).pickerStyle(.menu)
        }
    }
}

private struct PlacePicker: View {
    let title: String
    @Binding var place: Prefs.Place

    var body: some View {
        Picker(title, selection: $place) {
            Text("Pinned").tag(Prefs.Place.left)
            Text("Board").tag(Prefs.Place.main)
            Text("Hidden").tag(Prefs.Place.hidden)
        }
    }
}
