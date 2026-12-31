import AppIntents
import SwiftUI
import WidgetKit

@main
struct DaypadWidgets: WidgetBundle {
    var body: some Widget {
        TasksWidget()
        AddControl()
    }
}

struct TasksEntry: TimelineEntry {
    struct Row {
        let text: String
        let section: String
    }
    let date: Date
    let day: String?
    let rows: [Row]
    var counts: [SectionCount] = []
    var prefs = Prefs()
    var open = 0
}

struct TasksProvider: TimelineProvider {
    func placeholder(in context: Context) -> TasksEntry {
        TasksEntry(date: .now, day: "Today", rows: [
            .init(text: "Buy milk", section: "Errands"),
            .init(text: "Review PR", section: "Work"),
        ], counts: [SectionCount(name: "Errands", open: 1), SectionCount(name: "Work", open: 1)], open: 2)
    }

    func getSnapshot(in context: Context, completion: @escaping (TasksEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TasksEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(15 * 60))))
    }

    private func entry() -> TasksEntry {
        guard case .ready(let snap) = Box.load() else { return TasksEntry(date: .now, day: nil, rows: []) }
        let prefs = Box.prefs() ?? Prefs()
        let cards = ranked(snap.sections(in: []), prefs.sectionOrder ?? [], by: \.name).map { $0.cards() }
        let all = cards.flatMap { $0 }
        let rows = cards.compactMap(\.first).map { TasksEntry.Row(text: $0.top.text, section: $0.section) }
        let edited = Dictionary(snap.groups.flatMap(\.sections).map { ($0.name, $0.edited ?? 0) }, uniquingKeysWith: max)
        return TasksEntry(date: .now, day: snap.day, rows: rows, counts: openCounts(all.map(\.section), edited: edited),
                          prefs: prefs, open: all.count)
    }
}

struct TasksView: View {
    let entry: TasksEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if let day = entry.day {
                let most = family == .systemSmall ? 2 : family == .systemLarge ? 10 : 4
                ViewThatFits(in: .vertical) {
                    ForEach(Array((0...most).reversed()), id: \.self) { count in
                        VStack(alignment: .leading, spacing: family == .systemMedium ? 4 : 6) {
                            if family == .systemSmall { overview(day, count) } else { list(day, count) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Text("Open Daypad once")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .themed(entry.prefs)
        .containerBackground(Theme.bg, for: .widget)
    }

    @ViewBuilder private func overview(_ day: String, _ count: Int) -> some View {
        Text(day).font(.headline)
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(entry.open)").font(.system(size: 44, weight: .bold, design: .rounded))
            Text("open").font(.caption).foregroundStyle(Theme.muted)
        }
        ForEach(entry.counts.prefix(count)) { c in
            HStack {
                Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(entry.prefs.color(c.name)).accessibilityHidden(true)
                Text(c.name).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(c.open)").foregroundStyle(Theme.muted)
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        }
        Spacer(minLength: 0)
    }

    @ViewBuilder private func list(_ day: String, _ count: Int) -> some View {
        HStack {
            Text(day).font(.headline)
            Text("\(entry.open) open").font(.caption).foregroundStyle(Theme.muted)
            Spacer()
            Link(destination: URL(string: "daypad://add")!) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
                    .frame(width: 44, alignment: .trailing).contentShape(Rectangle())
                    .accessibilityLabel("Add task")
            }
        }
        if entry.rows.isEmpty {
            Text("No open tasks").foregroundStyle(Theme.muted)
        }
        ForEach(Array(entry.rows.prefix(count).enumerated()), id: \.offset) { _, row in
            HStack {
                Image(systemName: "circle").foregroundStyle(entry.prefs.color(row.section)).accessibilityHidden(true)
                Text(row.text).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                let section = Text(row.section).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                if size > .large {
                    ViewThatFits(in: .horizontal) {
                        section
                        Color.clear.frame(width: 0, height: 0)
                    }
                } else {
                    section
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(row.text), \(row.section)")
        }
        Spacer(minLength: 0)
    }
}

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TasksWidget", provider: TasksProvider()) {
            TasksView(entry: $0)
        }
        .configurationDisplayName("Daypad")
        .description("Open tasks. Tap to open Daypad.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct AddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.waxmard.daypad.add") {
            ControlWidgetButton(action: AddTaskIntent()) {
                Label("Add Task", systemImage: "plus")
            }
        }
        .displayName("Add Daypad Task")
    }
}
