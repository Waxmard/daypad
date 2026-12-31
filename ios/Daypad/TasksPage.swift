import SwiftUI

#if !os(macOS)
struct TasksPage: View {
    let day: String
    let sections: [Snapshot.Section]
    let toggle: (Snapshot.Item) -> Void
    let open: (String) -> Void
    let move: (([String]) -> Void)?
    let group: (String) -> Binding<String>?
    let update: (Prefs) -> Bool
    let show: (Int, String) -> Void
    @State private var kept: String?
    @Environment(\.prefs) private var prefs
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let total = sections.reduce(0) { $0 + $1.tasks.count }
        let left = sections.reduce(0) { $0 + $1.openCount }
        SectionGrid(sections: sections, summary: "\(day) · \(total - left) of \(total) done", stacked: true,
                    open: open, move: move, group: group, update: update, show: show) { section, step in
            SectionCard(section: section, kept: kept, limit: prefs.limit(section.name), tick: flip,
                        open: { open(section.name) }, step: step, show: { show($0, section.name) })
        }
        .navigationTitle("Tasks")
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { kept = nil }
        }
        .onDisappear { kept = nil }
    }

    private func flip(_ item: Snapshot.Item) {
        if item.done {
            kept = nil
        } else if sections.contains(where: { s in s.upcoming(prefs.limit(s.name)).contains { $0.id == item.label } }) {
            kept = item.label
        }
        toggle(item)
    }
}

struct Handle: View {
    var body: some View {
        Image(systemName: "line.3.horizontal").foregroundStyle(Theme.muted)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityHidden(true)
    }
}

private struct SectionCard: View {
    let section: Snapshot.Section
    let kept: String?
    let limit: Int
    let tick: (Snapshot.Item) -> Void
    let open: () -> Void
    let step: ((Int) -> Void)?
    let show: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let left = section.openCount
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(section.name).font(Theme.type(.headline)).lineLimit(size.isAccessibilitySize ? nil : 1)
                        .accessibilityLabel("\(section.name), \(left) open")
                        .accessibilityHint("Opens the section")
                        .accessibilityAddTraits([.isButton, .isHeader])
                        .accessibilityAction { open() }
                        .accessibilityActions {
                            if let step {
                                Button("Move Earlier") { step(-1) }
                                Button("Move Later") { step(1) }
                            }
                            ForEach(Prefs.limits, id: \.self) { n in
                                if n != limit {
                                    Button(n == .max ? "Show All Tasks" : n == 1 ? "Show 1 Task" : "Show \(n) Tasks") { show(n) }
                                }
                            }
                        }
                    Spacer(minLength: 0)
                    Text("\(left)")
                        .font(Theme.type(.title2, .bold).monospaced())
                        .foregroundStyle(left == 0 ? AnyShapeStyle(Theme.muted) : AnyShapeStyle(.tint))
                        .fixedSize()
                        .accessibilityHidden(true)
                    if step != nil { Handle() }
                }
                ForEach(section.upcoming(limit, kept: kept)) { CardRow(card: $0, flip: tick, tap: open) }
            }
            ProgressView(value: Double(section.tasks.count - left), total: Double(max(section.tasks.count, 1)))
                .accessibilityHidden(true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
#endif

struct FilterMenu: View {
    let snapshot: Snapshot
    let picked: Set<String>
    let pick: ([String]?) -> Void

    var body: some View {
        Menu {
            Toggle("All", isOn: Binding(get: { picked.isEmpty }, set: { _ in pick(nil) }))
            ForEach(snapshot.groups) { row($0.name) }
        } label: {
            Label("Filter", systemImage: picked.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .staysOpen()
        .accessibilityValue(picked.isEmpty ? "All" : picked.sorted().joined(separator: ", "))
    }

    private func row(_ name: String) -> some View {
        Toggle(name, isOn: Binding(
            get: { picked.contains(name) },
            set: { _ in pick(picked.symmetricDifference([name]).sorted()) }))
    }
}

struct SortMenu: View {
    let update: (Prefs) -> Bool
    @Environment(\.prefs) private var prefs

    private var recent: Bool { prefs.sortsByEdited == true }

    var body: some View {
        Menu {
            Picker("Sort Sections", selection: Binding(get: { recent }, set: {
                var new = prefs
                new.sortsByEdited = $0
                _ = update(new)
            })) {
                Text("My Order").tag(false)
                Text("Last Edited").tag(true)
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6 * Theme.scale) {
                Image(systemName: "arrow.up.arrow.down")
                Text(recent ? "Last Edited" : "My Order")
            }
            .font(Theme.type(.subheadline))
            #if os(macOS)
            .lineLimit(1)
            .foregroundStyle(Theme.muted)
            .contentShape(Rectangle())
            #endif
            .swell(8, 12)
        }
        .swell(-8, -12)
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Sort sections")
        #endif
        .accessibilityLabel("Sort sections")
        .accessibilityValue(recent ? "Last Edited" : "My Order")
    }
}

private struct Clears: ViewModifier {
    let names: [String]
    @State private var clear: String?
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let clear {
                    Text("\(clear) is clear")
                        .font(Theme.type(.subheadline, .semibold))
                        .foregroundStyle(Theme.bg)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Theme.fg, in: Capsule())
                        .padding(.bottom, 16)
                        .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.default, value: clear)
            .onChange(of: names) { old, new in
                guard let name = new.last(where: { !old.contains($0) }) else { return }
                clear = name
                AccessibilityNotification.Announcement("\(name) is clear").post()
            }
            .task(id: clear) {
                guard clear != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                clear = nil
            }
            .onDisappear { clear = nil }
    }
}

extension View {
    func clears(_ names: [String]) -> some View { modifier(Clears(names: names)) }
}

#if !os(macOS)
struct Grip {
    let lifted: String?
    let target: String?
    let frame: (String, CGRect) -> Void
    let actions: (Snapshot.Item) -> [(move: RowMove, request: String)]
    let send: (String) -> Void
}

struct RowMenu: View {
    let item: Snapshot.Item
    let section: Snapshot.Section
    var benched = false
    var others: [String] = []
    let send: (String) -> Void
    let remove: (String) -> Void

    var body: some View {
        if item.depth > 0 {
            Button { send(Request.promote([item.label])) } label: { Label(RowMove.promote.rawValue, systemImage: "arrow.up.left") }
        } else {
            if !benched, section.cards().first?.id != item.label {
                Button { send(section.order(item.label)) } label: { Label("Move to Top", systemImage: "arrow.up.to.line") }
            }
            if section.list != true {
                if !benched, !others.isEmpty {
                    Menu {
                        ForEach(others, id: \.self) { name in
                            Button(name) { send(Request.move(item.label, to: name)) }
                        }
                    } label: { Label("Move to Section", systemImage: "folder") }
                }
                Button { send(benched ? Request.unbench(item.label, to: section.name) : Request.bench([item.label])) } label: {
                    Label(benched ? "Bring Back from Bench" : "Send to Bench", systemImage: benched ? "arrow.uturn.backward" : "chair.lounge")
                }
            }
        }
        Button(role: .destructive) { remove(item.label) } label: { Label("Delete", systemImage: "trash") }
    }
}

struct CardRow: View {
    let card: Card
    let flip: (Snapshot.Item) -> Void
    var grip: Grip?
    var tap: (() -> Void)?
    var list = false
    var menu: ((Snapshot.Item) -> RowMenu)?
    @Environment(\.dynamicTypeSize) private var size

    private var big: Bool { size.isAccessibilitySize }

    var body: some View {
        let item = card.top
        let open = !Router.shared.folded.contains(card.id)
        let line = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: list ? .firstTextBaseline : .center, spacing: 12))
        VStack(alignment: .leading, spacing: 8) {
            row(item) {
                if !list { TickButton(item: item) { flip(item) } }
                line {
                    title(item).font(Theme.type(.body)).frame(maxWidth: big ? .infinity : nil, alignment: .leading)
                    if !big { Spacer(minLength: 0) }
                    if card.benched || card.children > 0 { extras(item, open) }
                }
            }
            if open {
                ForEach(card.subs, id: \.label) { sub in
                    held(sub, row(sub) {
                        if list {
                            Text("•").foregroundStyle(Theme.muted).accessibilityHidden(true)
                        } else {
                            TickButton(item: sub, small: true) { flip(sub) }
                        }
                        title(sub).font(Theme.type(.subheadline))
                        Spacer(minLength: 0)
                    })
                    .opacity(grip?.lifted == sub.label ? 0 : 1)
                    .padding(.leading, CGFloat(max(sub.depth - item.depth, 1) * 24 - (list ? 12 : 0)) * Theme.scale)
                }
            }
        }
    }

    private func extras(_ item: Snapshot.Item, _ open: Bool) -> some View {
        HStack(spacing: 12) {
            if card.benched {
                Image(systemName: "chair.lounge").font(Theme.type(.footnote)).foregroundStyle(Theme.muted)
                    .accessibilityLabel("On the Bench")
            }
            if card.children > 0 {
                Button {
                    withAnimation(Theme.motion(.snappy)) { Router.shared.folded.formSymmetricDifference([card.id]) }
                } label: {
                    HStack(spacing: 4) {
                        Text(list ? "\(card.children)" : "\(card.childrenDone)/\(card.children)").font(Theme.type(.footnote).monospacedDigit())
                        if !card.subs.isEmpty {
                            Image(systemName: open ? "chevron.down" : "chevron.right").font(Theme.type(.caption2, .semibold))
                        }
                    }
                    .foregroundStyle(Theme.muted)
                    .frame(minWidth: 44, minHeight: 28, alignment: big ? .leading : .trailing)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(card.subs.isEmpty)
                .accessibilityLabel("\(list ? "Details" : "Subtasks") of \(item.text)")
                .accessibilityValue("\(list ? "\(card.children)" : "\(card.childrenDone) of \(card.children) done"), \(open ? "expanded" : "collapsed")")
            }
        }
    }

    @ViewBuilder private func held(_ item: Snapshot.Item, _ line: some View) -> some View {
        if let menu {
            line
                .background(grip?.lifted == nil ? Theme.surface : .clear, in: RoundedRectangle(cornerRadius: 8).inset(by: -6))
                .contentShape(Rectangle().inset(by: -4))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 8).inset(by: -6))
                .contextMenu { menu(item) }
        } else {
            line
        }
    }

    private func title(_ item: Snapshot.Item) -> some View {
        Text(item.text)
            .lineLimit(tap == nil || big ? nil : 2)
            .strikethrough(item.done)
            .foregroundStyle(item.done ? Theme.muted : Theme.fg)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(tap != nil ? "Opens the section" : list ? "Edits the item" : "Edits the task")
            .accessibilityAction { press() }
            .accessibilityActions {
                ForEach(Array((grip?.actions(item) ?? []).enumerated()), id: \.offset) { _, action in
                    Button(action.move.rawValue) { grip?.send(action.request) }
                }
            }
    }

    private func press() {
        guard grip?.lifted == nil else { return }
        if let tap { tap() } else { Router.shared.editing = card.top.label }
    }

    @ViewBuilder private func row(_ item: Snapshot.Item, @ViewBuilder _ content: () -> some View) -> some View {
        let line = HStack(alignment: list ? .firstTextBaseline : .center, spacing: 12) {
            content()
            if grip != nil {
                Handle().frame(width: 36, height: 28)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { press() }
        if let grip {
            line
                .background(TintShapeStyle().opacity(grip.target == item.label ? 0.25 : 0), in: RoundedRectangle(cornerRadius: 8).inset(by: -6))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { grip.frame(item.label, $0) }
        } else {
            line
        }
    }
}

#endif

struct SectionChip: View {
    let name: String
    @Environment(\.prefs) private var prefs
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Text(name).font(Theme.type(.caption, .semibold)).lineLimit(size.isAccessibilitySize ? nil : 1)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .washed(prefs.color(name), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityAddTraits(.isHeader)
    }
}

struct TickButton: View {
    let item: Snapshot.Item
    var small = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    private var x: CGFloat { small ? 12 : 10 }
    private var y: CGFloat { small ? 4 : 8 }

    var body: some View {
        Button(action: action) {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(Theme.type(small ? .body : .title3)).foregroundStyle(.tint)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .contentTransition(still ? .identity : .symbolEffect(.replace))
                .symbolEffect(.bounce, value: !still && item.done)
                .swell(x, y)
                .contentShape(Rectangle())
        }
        .swell(-x, -y)
        .buttonStyle(.borderless)
        .accessibilityLabel(item.done ? "Untick \(item.text)" : "Tick \(item.text)")
    }
}

extension View {
    func tickPrompt(_ shown: Binding<Bool>, open: [String], tick: @escaping (Bool) -> Void) -> some View {
        confirmationDialog("Tick open subtasks too?", isPresented: shown, titleVisibility: .visible) {
            Button("Tick All Subtasks") { tick(true) }
            Button("Tick This, Move Subtasks Up") { tick(false) }
        } message: {
            Text(open.joined(separator: "\n"))
        }
    }
}
