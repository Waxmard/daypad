import SwiftUI

#if !os(macOS)
struct SectionTile: View {
    let section: Snapshot.Section
    let step: ((Int) -> Void)?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let left = section.tasks.filter { $0.depth == 0 }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Text(section.name).font(Theme.type(.headline)).lineLimit(size.isAccessibilitySize ? nil : 2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if step != nil { Handle() }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(left)")
                    .font(Theme.type(.largeTitle, .bold).monospaced())
                    .foregroundStyle(left == 0 ? AnyShapeStyle(Theme.muted) : AnyShapeStyle(.tint))
                Text(left == 1 ? "item" : "items").font(Theme.type(.subheadline)).foregroundStyle(Theme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityActions {
            if let step {
                Button("Move Earlier") { step(-1) }
                Button("Move Later") { step(1) }
            }
        }
    }
}

@MainActor @Observable private final class Frames {
    var at: [String: CGRect] = [:]
}

struct SectionGrid<Tile: View>: View {
    let sections: [Snapshot.Section]
    let summary: String
    var stacked = false
    let open: (String) -> Void
    let move: (([String]) -> Void)?
    let group: (String) -> Binding<String>?
    let update: (Prefs) -> Bool
    var show: ((Int, String) -> Void)?
    @ViewBuilder let tile: (Snapshot.Section, ((Int) -> Void)?) -> Tile
    @State private var names: [String] = []
    @State private var frames = Frames()
    @State private var port = CGRect.zero
    @State private var lifted: String?
    @State private var raised = false
    @State private var home = CGPoint.zero
    @State private var start = CGPoint.zero
    @State private var spot = CGPoint.zero
    @State private var edge = 0
    @State private var coloring: String?
    @State private var drops = 0
    @Environment(\.prefs) private var prefs
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .headline) private var reach: CGFloat = 52

    private var shown: [Snapshot.Section] { ranked(sections, names, by: \.name) }
    private var tall: Bool { stacked || size.isAccessibilitySize }

    var body: some View {
        let head = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    head {
                        Text(summary).font(Theme.type(.subheadline)).foregroundStyle(Theme.muted)
                        if !size.isAccessibilitySize { Spacer(minLength: 0) }
                        SortMenu(update: update)
                    }
                    Group {
                        if tall {
                            VStack(spacing: stacked ? 20 : 12) { tiles }
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 12)], spacing: 12) { tiles }
                        }
                    }
                    .overlay { layer }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
                .column(900)
            }
            .scrollDisabled(raised)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { port = $0 }
            .sensoryFeedback(trigger: raised) { _, up in up ? .impact(weight: .medium) : nil }
            .sensoryFeedback(trigger: names) { _, new in new.isEmpty ? nil : .selection }
            .task(id: edge) {
                while edge != 0, !Task.isCancelled {
                    let order = shown.map(\.name)
                    let next = edge < 0 ? order.last { frames.at[$0].map { $0.minY < port.minY - 1 } ?? false }
                        : order.first { frames.at[$0].map { $0.maxY > port.maxY + 1 } ?? true }
                    if let next { withAnimation(Theme.motion(.linear(duration: 0.25))) { proxy.scrollTo(next, anchor: edge < 0 ? .top : .bottom) } }
                    guard (try? await Task.sleep(for: .seconds(0.3))) != nil, edge != 0, raised else { return }
                    settle()
                }
            }
        }
        .paper()
    }

    private var tiles: some View {
        ForEach(shown) { section in
            tile(section, move == nil ? nil : { step(section.name, $0) })
                .id(drops)
                .tint(prefs.color(section.name))
                .contentShape(Rectangle())
                .onTapGesture { open(section.name) }
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: stacked ? 26 : 16, style: .continuous))
                .contextMenu { menu(section) }
                .popover(isPresented: Binding(get: { coloring == section.name }, set: { if !$0 { coloring = nil } })) {
                    Swatches(name: section.name, update: update)
                }
                .opacity(lifted == section.name ? 0 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.at[section.name] = $0 }
        }
    }

    @ViewBuilder private func menu(_ section: Snapshot.Section) -> some View {
        if let show {
            Section("Tasks Shown") {
                ForEach(Prefs.limits, id: \.self) { n in
                    Toggle(n == .max ? "All" : "\(n)", isOn: Binding(
                        get: { prefs.limit(section.name) == n },
                        set: { _ in
                            Task {
                                try? await Task.sleep(for: .seconds(1))
                                show(n, section.name)
                            }
                        }))
                }
            }
        }
        SectionItems(section: section, group: group(section.name)) { coloring = section.name }
    }

    private var layer: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let height = max(52, min(reach, 88))
            if move != nil {
                ForEach(shown) { section in
                    if let frame = frames.at[section.name] {
                        Color.clear.frame(width: 52, height: height).contentShape(Rectangle())
                            .gesture(Lift { drag(section.name, to: $0) } ended: { drop() })
                            .onTapGesture {}
                            .position(x: frame.maxX - 26 - origin.x, y: frame.minY + height / 2 - origin.y)
                            .accessibilityHidden(true)
                    }
                }
            }
            if let lifted, let section = sections.first(where: { $0.name == lifted }), let frame = frames.at[lifted] {
                tile(section, { _ in })
                    .tint(prefs.color(lifted))
                    .frame(width: frame.width, height: frame.height)
                    .scaleEffect(raised ? 1.04 : 1)
                    .shadow(color: .black.opacity(raised ? 0.2 : 0), radius: 12, y: 6)
                    .position(x: spot.x - origin.x, y: spot.y - origin.y)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func drag(_ name: String, to point: CGPoint) {
        if lifted == nil, move != nil, let frame = frames.at[name] {
            home = CGPoint(x: frame.midX, y: frame.midY)
            start = point
            lifted = name
            withAnimation(Theme.motion(.snappy)) { raised = true }
        }
        guard lifted == name else { return }
        spot = CGPoint(x: home.x + point.x - start.x, y: home.y + point.y - start.y)
        settle()
        edge = point.y < port.minY + 60 ? -1 : point.y > port.maxY - 60 ? 1 : 0
    }

    private func settle() {
        guard let name = lifted, let to = tileIndex(name, at: spot, frames.at, shown.map(\.name), stacked: tall) else { return }
        let next = shifted(name, to: to)
        if next != shown.map(\.name) { withAnimation(Theme.motion(.snappy)) { names = next } }
    }

    private func drop() {
        guard let name = lifted else { return }
        edge = 0
        let order = shown.map(\.name)
        withAnimation(Theme.motion(.snappy)) {
            spot = frames.at[name].map { CGPoint(x: $0.midX, y: $0.midY) } ?? spot
            raised = false
        } completion: {
            lifted = nil
            names = []
            drops += 1
        }
        if order != sections.map(\.name) { move?(order) }
    }

    private func shifted(_ name: String, to: Int) -> [String] {
        let order = shown.map(\.name)
        guard let from = order.firstIndex(of: name), from != to, order.indices.contains(to) else { return order }
        return moved(order, [name], before: to > from ? order.dropFirst(to + 1).first : order[to])
    }

    private func step(_ name: String, _ by: Int) {
        guard let from = shown.firstIndex(where: { $0.name == name }) else { return }
        let next = shifted(name, to: from + by)
        if next != shown.map(\.name) { move?(next) }
    }
}

struct Lift: UIGestureRecognizerRepresentable {
    let moved: (CGPoint) -> Void
    let ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let lift = UILongPressGestureRecognizer()
        lift.minimumPressDuration = 0
        return lift
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: moved(context.converter.location(in: .global))
        default: ended()
        }
    }
}

private struct PageTitle: View {
    let name: String
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Text(name).font(Theme.type(.largeTitle, .bold)).lineLimit(size.isAccessibilitySize ? nil : 1).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}

struct SectionView: View {
    let section: Snapshot.Section?
    let shelf: [Card]
    let history: [Day]
    let group: Binding<String>
    let toggle: (Snapshot.Item) -> Void
    let update: (Prefs) -> Bool
    let send: (String) -> Void
    let others: [String]
    let remove: (String) -> Void
    @State private var standup = false
    @State private var kept: Set<String> = []
    @State private var coloring = false
    @State private var frames: [String: CGRect] = [:]
    @State private var port = CGRect.zero
    @State private var lifted: Snapshot.Item?
    @State private var raised = false
    @State private var home = CGPoint.zero
    @State private var start = CGPoint.zero
    @State private var spot = CGPoint.zero
    @State private var aim: Drop?
    @State private var edge = 0
    @State private var rest: CGFloat?
    @State private var into: String?
    @State private var drops = 0
    private static let hold = 0.4
    private static let inset: CGFloat = 15
    private static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.prefs) private var prefs

    var body: some View {
        let rows = section.map(self.rows) ?? []
        VStack(spacing: 0) {
            if let section {
                PageTitle(name: section.name)
                if rows.isEmpty {
                    ContentUnavailableView(
                        section.tasks.isEmpty ? "No tasks yet" : "All done",
                        systemImage: "checkmark.circle",
                        description: Text(section.tasks.isEmpty ? "Use + to add one." : "Finished tasks are in the Done tab."))
                        .fitted()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 8) {
                                ForEach(display(rows), id: \.?.id) { row in
                                    if let card = row {
                                        CardRow(card: card, flip: flip, grip: grip(rows, in: section), menu: { menu($0, card, in: section) })
                                            .id(drops)
                                            .padding(.horizontal, 16).padding(.vertical, Self.inset)
                                            .background(Theme.surface, in: Self.shape)
                                            .contentShape(.contextMenuPreview, Self.shape)
                                            .contextMenu { menu(card.top, card, in: section) }
                                            .opacity(lifted?.label == card.id ? 0 : 1)
                                    } else {
                                        line(section.name)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, Theme.titleGap).padding(.bottom, 12)
                            .overlay { layer(rows, in: section) }
                        }
                        .scrollDisabled(raised)
                        .sensoryFeedback(trigger: raised) { _, up in up ? .impact(weight: .medium) : nil }
                        .sensoryFeedback(trigger: aim) { old, new in raised && old != nil && new != nil ? .selection : nil }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { port = $0 }
                        .task(id: edge) {
                            while edge != 0, !Task.isCancelled {
                                let shown = display(rows)
                                let seen = shown.indices.filter { box(shown[$0])?.intersects(port) == true }
                                if let k = edge < 0 ? seen.first.map({ $0 - 1 }) : seen.last.map({ $0 + 1 }), shown.indices.contains(k) {
                                    withAnimation(Theme.motion(.linear(duration: 0.25))) { proxy.scrollTo(shown[k]?.id, anchor: edge < 0 ? .top : .bottom) }
                                }
                                guard (try? await Task.sleep(for: .seconds(0.3))) != nil, edge != 0, raised, let lifted else { return }
                                settle(lifted, rows, in: section)
                            }
                        }
                        .task(id: rest) {
                            guard rest != nil, (try? await Task.sleep(for: .seconds(Self.hold))) != nil, raised, edge == 0, let lifted else { return }
                            settle(lifted, rows, in: section, joining: Set(rows.compactMap { $0?.id }))
                        }
                    }
                }
            } else {
                ContentUnavailableView("Section not found", systemImage: "questionmark.folder",
                                       description: Text("This section is no longer in today's tasks."))
                    .fitted()
            }
        }
        .column()
        .paper()
        .inlineTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let section {
                    Button { standup = true } label: { Label("Standup", systemImage: "person.wave.2") }
                    Menu {
                        SectionItems(section: section, group: group) { coloring = true }
                    } label: { Label("More", systemImage: "ellipsis") }
                    .popover(isPresented: $coloring) { Swatches(name: section.name, update: update) }
                }
                Button { Rows.add() } label: { Label("Add task", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $standup) {
            if let section { StandupSheet(section: section, history: history).themed(prefs) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { kept = [] }
        }
        .onChange(of: section) { if !raised { aim = nil } }
        .onChange(of: shelf) { if !raised { aim = nil } }
    }

    private func menu(_ item: Snapshot.Item, _ card: Card, in section: Snapshot.Section) -> RowMenu {
        RowMenu(item: item, section: section, benched: card.benched, others: others, send: send, remove: remove)
    }

    private func flip(_ item: Snapshot.Item) {
        if item.done { kept.remove(item.label) } else { kept.insert(item.label) }
        toggle(item)
    }

    private func rows(_ section: Snapshot.Section) -> [Card?] {
        var seen = Set<String>()
        let top: [Card?] = section.cards(keep: kept).filter { seen.insert($0.id).inserted }
        let low: [Card?] = shelf.filter { seen.insert($0.id).inserted }
        return top + (low.isEmpty ? [] : [nil] + (prefs.showsBench(section.name) ? low : []))
    }

    private func line(_ name: String) -> some View {
        let shown = prefs.showsBench(name)
        return Button {
            _ = update(prefs.togglingBench(name))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chair.lounge")
                Rectangle().frame(height: 1)
                Image(systemName: shown ? "chevron.down" : "chevron.right")
            }
            .font(Theme.type(.footnote))
            .foregroundStyle(Theme.muted)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[""] = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bench tasks")
        .accessibilityValue(shown ? "Expanded" : "Collapsed")
        .accessibilityAddTraits(.isButton)
    }

    private func display(_ rows: [Card?]) -> [Card?] {
        guard let lifted, let aim else { return rows }
        return previewed(rows, lifted, aim)
    }

    private func grip(_ rows: [Card?], in section: Snapshot.Section) -> Grip {
        var parent: String?
        if raised, case .under(let label, _) = aim { parent = label }
        return Grip(lifted: lifted?.label, target: parent,
                    frame: { frames[$0] = $1 },
                    actions: { actions($0, rows, in: section) },
                    send: send)
    }

    private func box(_ row: Card?) -> CGRect? {
        guard let row else { return frames[""] }
        return row.shown.compactMap { frames[$0.label] }.reduce(CGRect?.none) { $0?.union($1) ?? $1 }
    }

    private func target(_ item: Snapshot.Item, _ rows: [Card?], in section: Snapshot.Section, into: Set<String>) -> Drop? {
        let shown = display(rows).flatMap { row in row.map { $0.shown.map(\.label) } ?? [""] }
        return landing(item, at: spot.y, frames, shown: shown, inset: Self.inset, rows, in: section, into: into, folded: Router.shared.folded) ?? aim
    }

    private func settle(_ item: Snapshot.Item, _ rows: [Card?], in section: Snapshot.Section, joining: Set<String>? = nil) {
        let next = target(item, rows, in: section, into: joining ?? Set([into].compactMap { $0 }))
        if next != aim { withAnimation(Theme.motion(.snappy)) { aim = next } }
        if case .under(let parent, _) = next {
            into = rows.compactMap { $0 }.first { !$0.tree(parent).isEmpty }?.id
        } else {
            into = nil
        }
    }

    private func drag(_ item: Snapshot.Item, to point: CGPoint, _ rows: [Card?], in section: Snapshot.Section) {
        if !raised {
            guard let frame = frames[item.label],
                  let real = rows.compactMap({ $0 }).flatMap({ [$0.top] + $0.subs }).first(where: { $0.label == item.label }) else { return }
            lifted = real
            aim = nil
            home = CGPoint(x: port.midX, y: frame.midY)
            start = point
            spot = home
            rest = spot.y
            into = nil
            withAnimation(Theme.motion(.snappy)) {
                raised = true
                aim = target(real, rows, in: section, into: [])
            }
        }
        guard let held = lifted, held.label == item.label else { return }
        spot = CGPoint(x: home.x + point.x - start.x, y: home.y + point.y - start.y)
        settle(held, rows, in: section)
        let now = point.y < port.minY + 60 ? -1 : point.y > port.maxY - 60 ? 1 : 0
        if now != edge || rest.map({ abs(spot.y - $0) > 10 }) ?? true { rest = spot.y }
        edge = now
    }

    private func drop(_ item: Snapshot.Item, _ rows: [Card?], in section: Snapshot.Section) {
        guard raised, let held = lifted, held.label == item.label else { return }
        let request = aim.flatMap { placed(held, $0, rows, in: section) }
        edge = 0
        rest = nil
        into = nil
        withAnimation(Theme.motion(.snappy)) {
            spot = CGPoint(x: port.midX, y: frames[held.label]?.midY ?? spot.y)
            raised = false
        } completion: {
            guard !raised else { return }
            lifted = nil
            aim = nil
            drops += 1
        }
        if let request { send(request) }
    }

    private func actions(_ item: Snapshot.Item, _ rows: [Card?], in section: Snapshot.Section) -> [(move: RowMove, request: String)] {
        guard let i = rows.firstIndex(where: { $0?.id == item.label }) else {
            guard let card = Daypad.home(of: item, in: rows), let parent = card.parent(item.label),
                  let at = card.kids(parent.label).firstIndex(where: { $0.label == item.label }) else { return [] }
            let all: [(RowMove, String?)] = [
                (.earlier, at > 0 ? placed(item, .under(parent.label, at - 1), rows, in: section) : nil),
                (.later, placed(item, .under(parent.label, at + 1), rows, in: section)),
                (.promote, section.tasks.contains { $0.label == item.label } ? Request.promote([item.label]) : nil),
            ]
            return all.compactMap { move, request in request.map { (move: move, request: $0) } }
        }
        let all: [(RowMove, String?)] = [
            (.earlier, i > 0 ? dragged(rows, i, to: i - 1, in: section.name) : nil),
            (.later, i + 1 < rows.count ? dragged(rows, i, to: i + 2, in: section.name) : nil),
            (.nest, i > 0 ? rows[i - 1].flatMap { placed(item, .under($0.top.label, $0.kids($0.top.label).count), rows, in: section) } : nil),
        ]
        return all.compactMap { move, request in request.map { (move: move, request: $0) } }
    }

    private func layer(_ rows: [Card?], in section: Snapshot.Section) -> some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            ForEach(display(rows).compactMap { $0 }.flatMap(\.shown), id: \.label) { item in
                if let frame = frames[item.label], frame.intersects(port) || item.label == lifted?.label {
                    Color.clear.frame(width: 36, height: 28).contentShape(Rectangle())
                        .gesture(Lift { drag(item, to: $0, rows, in: section) } ended: { drop(item, rows, in: section) })
                        .onTapGesture {}
                        .position(x: frame.maxX - 18 - origin.x, y: frame.midY - origin.y)
                        .accessibilityHidden(true)
                }
            }
            if let lifted {
                CardRow(card: Card(section: section.name, top: lifted), flip: { _ in })
                    .padding(.horizontal, 16).padding(.vertical, Self.inset)
                    .background(Theme.surface, in: Self.shape)
                    .frame(width: max(port.width - 32, 0))
                    .scaleEffect(raised ? 1.04 : 1)
                    .shadow(color: .black.opacity(raised ? 0.2 : 0), radius: 12, y: 6)
                    .position(x: spot.x - origin.x, y: spot.y - origin.y)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct ListView: View {
    let section: Snapshot.Section
    let send: (String) -> Void
    let remove: (String) -> Void

    private var cards: [Card] {
        var seen = Set<String>()
        return section.cards(keep: Set(section.tasks.map(\.label))).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        let cards = cards
        VStack(spacing: 0) {
            PageTitle(name: section.name)
            if cards.isEmpty {
                ContentUnavailableView("No items yet", systemImage: "list.bullet", description: Text("Use + to add one."))
                    .fitted()
            } else {
                List {
                    ForEach(cards) { card in
                        CardRow(card: card, flip: { _ in }, list: true)
                            .contentShape(Rectangle())
                            .listRowBackground(Theme.row)
                            .listRowSeparator(.hidden)
                            .contextMenu { RowMenu(item: card.top, section: section, send: send, remove: remove) }
                    }
                    .onMove { from, to in
                        var labels = cards.map(\.id)
                        labels.move(fromOffsets: from, toOffset: to)
                        if labels != cards.map(\.id) { send(Request.order(labels)) }
                    }
                }
                .spacedRows()
                .reordering()
                .contentMargins(.top, Theme.titleGap, for: .scrollContent)
            }
        }
        .column()
        .paper()
        .inlineTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { Router.shared.renaming = section } label: { Label("Rename list", systemImage: "pencil") }
                Button { Rows.add() } label: { Label("Add item", systemImage: "plus") }
            }
        }
    }
}
#endif

struct Swatches: View {
    let name: String
    let update: (Prefs) -> Bool
    @Environment(\.prefs) private var prefs

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<Prefs.hues, id: \.self) { i in
                Button {
                    var new = prefs
                    new.colors[name] = i
                    _ = update(new)
                } label: {
                    Image(systemName: prefs.hue(name) == i ? "checkmark.circle.fill" : "circle.fill")
                        .font(Theme.type(.title))
                        .foregroundStyle(Theme.hues[i])
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Theme.hueNames[i])
                .accessibilityAddTraits(prefs.hue(name) == i ? .isSelected : [])
            }
        }
        .padding()
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.surface)
    }
}

struct GroupPicker: View {
    @Binding var group: String

    var body: some View {
        Picker("Group", selection: $group) {
            ForEach(["Personal", "Work", "Both"], id: \.self) { Text($0).tag($0.lowercased()) }
        }
    }
}

struct SectionItems: View {
    let section: Snapshot.Section
    let group: Binding<String>?
    let color: () -> Void

    var body: some View {
        if section.name.lowercased() != "errands" {
            Button { Router.shared.renaming = section } label: { Label("Rename", systemImage: "pencil") }
            if let group { GroupPicker(group: group).pickerStyle(.menu) }
        }
        Button(action: color) { Label("Section color", systemImage: "paintpalette") }
    }
}

struct SectionSheet: View {
    let taken: Set<String>
    var old: String?
    @State var list = false
    let create: (String, String) -> Void
    @State private var name = ""
    @State private var group = "personal"
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var clash: Bool {
        let key = squeeze(name).lowercased()
        return key != old?.lowercased() && taken.contains(key)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).focused($focused)
                    if old == nil {
                        Picker("Type", selection: $list) {
                            Text("Tasks").tag(false)
                            Text("List").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if !list {
                            GroupPicker(group: $group).pickerStyle(.segmented)
                        }
                    }
                    if clash { Text("A section or list with this name already exists.").foregroundStyle(Theme.red) }
                } footer: {
                    if old == nil {
                        Text(list ? "A list holds items, each with optional details. There is nothing to tick."
                             : "The section is added to today's tasks.")
                    }
                }
                .listRowBackground(Theme.surface)
                .listRowSeparator(.hidden)
            }
            .paper()
            .sheetSized()
            .navigationTitle("\(old == nil ? "New" : "Rename") \(list ? "List" : "Section")")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(old == nil ? "Create" : "Rename") { create(squeeze(name), list ? "list" : group) }
                        .disabled(squeeze(name).isEmpty || clash || squeeze(name) == old)
                }
            }
            .onAppear {
                name = old ?? ""
                focused = true
            }
        }
    }
}
