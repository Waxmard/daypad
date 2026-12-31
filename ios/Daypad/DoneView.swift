import SwiftUI

struct TaskLines: View {
    let items: [Snapshot.Item]
    let done: Bool
    var toggle: ((Snapshot.Item) -> Void)?
    var day = ""

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            let id = day + "\n" + item.label
            HStack(spacing: 12) {
                if let toggle {
                    TickButton(item: item) {
                        if Rows.shared.typing == nil { toggle(item) } else { Rows.shared.click(.tick, on: id) }
                    }
                    .tint(Theme.fg)
                } else {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .font(Theme.type(.title3)).foregroundStyle(Theme.muted)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .accessibilityLabel(item.done ? "Finished" : "Open")
                }
                let text = Text(Rows.shared.shown(item, id)).foregroundStyle(item.done == done ? Theme.fg : Theme.muted)
                if Theme.touch || toggle == nil {
                    text
                } else {
                    text.types(id)
                    Spacer(minLength: 0)
                }
            }
            .sized()
            .modifier(Picked(id: Theme.touch || toggle == nil ? nil : id))
            .marked(id)
            .padding(.leading, CGFloat(item.depth) * 24 * Theme.scale)
        }
    }
}

private struct Picked: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        if let id {
            content.contentShape(Rectangle()).onTapGesture { Rows.shared.pick(id) }
        } else {
            content
        }
    }
}

struct DoneView: View {
    let today: Day
    let history: [Day]
    let toggle: (Snapshot.Item, Day) -> Void
    @State private var day: String?

    private func items(_ d: Day, _ s: Snapshot.Section) -> [Snapshot.Item] {
        Theme.touch || day == nil ? s.tree(done: true) : s.tasks
    }

    var body: some View {
        let days = [today] + history
        let shown = days.filter { d in
            (day == nil || d.id == day) && d.sections.contains { !items(d, $0).isEmpty }
        }
        let rows = shown.flatMap { d in
            d.sections.flatMap { s in
                items(d, s).map { TaskRow(id: d.id + "\n" + $0.label, item: $0, card: d.id + "\n" + s.name, section: s.name, spot: d.spot) }
            }
        }
        Group {
            if shown.isEmpty {
                ContentUnavailableView("Nothing finished", systemImage: "checkmark.circle",
                                       description: Text("Finished tasks appear here."))
                    .fitted()
            } else {
                ScrollViewReader { proxy in
                    List(shown) { d in
                        Section {
                            ForEach(d.sections) { section in
                                let items = items(d, section)
                                if !items.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        SectionChip(name: section.name)
                                        TaskLines(items: items, done: true, toggle: Theme.touch && d.id != today.id ? nil : { toggle($0, d) }, day: d.id)
                                    }
                                    .id(d.id + "\n" + section.name)
                                    .listRowBackground(Theme.row)
                                    .listRowSeparator(.hidden)
                                }
                            }
                        } header: {
                            Text(title(d)).listHeader()
                        }
                    }
                    .spacedRows()
                    .column()
                    .follows(rows) { proxy.scrollTo($0) }
                }
            }
        }
        .paper()
        .commands("done", rows) { command, row in
            guard let row, let d = days.first(where: { $0.spot == row.spot }) else { return false }
            switch command {
            case .tick: toggle(row.item, d)
            case .delete: Rows.shared.doomed = row
            default: return false
            }
            return true
        }
        .navigationTitle("Done")
        .toolbar {
            Menu {
                Picker("Day", selection: $day) {
                    Text("All days").tag(String?.none)
                    ForEach(days) { Text(title($0)).tag(String?.some($0.id)) }
                }
            } label: {
                Label("Day", systemImage: day == nil ? "calendar" : "calendar.badge.checkmark")
            }
            .accessibilityValue(days.first { $0.id == day }.map(title) ?? "All days")
        }
    }

    private func title(_ d: Day) -> String { d.id == today.id ? "Today" : d.day }
}

struct StandupSheet: View {
    let section: Snapshot.Section
    let history: [Day]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let last = history.lastDone(section.name)
        NavigationStack {
            List {
                Section {
                    lines(section.tasks, done: false, empty: "Nothing open.")
                } header: {
                    Text("Today").listHeader()
                }
                Section {
                    lines(last?.items ?? [], done: true, empty: "Nothing finished recently.")
                } header: {
                    Text(last.map { "Done \($0.day)" } ?? "Done").listHeader()
                }
            }
            .paper()
            .sheetSized()
            .navigationTitle("\(section.name) Standup")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func lines(_ items: [Snapshot.Item], done: Bool, empty: String) -> some View {
        Group {
            if items.isEmpty {
                Text(empty).sized().foregroundStyle(Theme.muted)
            } else {
                VStack(alignment: .leading, spacing: 10) { TaskLines(items: items, done: done) }
            }
        }
        .listRowBackground(Theme.surface)
        .listRowSeparator(.hidden)
    }
}
