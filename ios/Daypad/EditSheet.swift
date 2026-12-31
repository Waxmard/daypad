import SwiftUI

#if !os(macOS)
struct EditSheet: View {
    enum After { case close, top, bench }

    let sections: [String]
    let done: (Edit, After) -> Void
    let delete: (String) -> Void
    private let bare: Bool
    @State private var draft: Edit
    @State private var new = ""
    @State private var confirming = false
    @State private var finishing: (id: UUID, open: [String])?
    @State private var asking = false
    @State private var under: UUID?
    @State private var taps = 0
    @Environment(\.dismiss) private var dismiss

    init(edit: Edit, sections: [String], done: @escaping (Edit, After) -> Void, delete: @escaping (String) -> Void) {
        _draft = State(initialValue: edit)
        self.sections = sections
        self.done = done
        self.delete = delete
        bare = edit.was.isEmpty
    }

    private var hosts: [Edit.Sub] { draft.subs.filter { !$0.item.done && !squeeze($0.text).isEmpty } }

    private var untitled: Bool { squeeze(draft.title).isEmpty }

    private var ready: Edit {
        var ready = draft
        ready.add(new, under: under)
        return ready
    }

    var body: some View {
        let ready = ready
        let dirty = !ready.requests().isEmpty
        return NavigationStack {
            form
                .navigationTitle(draft.list ? "Edit Item" : "Edit Task")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { done(ready, .close) }.disabled(untitled)
                    }
                }
                .interactiveDismissDisabled(dirty)
        }
    }

    private var form: some View {
        Form {
            Section {
                TextField(draft.list ? "Item" : "Task", text: $draft.title)
                if !draft.list {
                    Picker("Section", selection: $draft.section) {
                        ForEach(sections, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(draft.benched)
                }
            }
            .listRowBackground(Theme.surface)
            .listRowSeparator(.hidden)
            Section(draft.list ? "Details" : "Subtasks") {
                TextField(draft.list ? "Add detail" : "Add subtask", text: $new)
                    .onSubmit {
                        let count = draft.subs.count
                        draft.add(new, under: under)
                        if draft.subs.count > count { taps += 1 }
                        new = ""
                    }
                if !hosts.isEmpty {
                    Picker("Under", selection: $under) {
                        Text(draft.title).tag(UUID?.none)
                        ForEach(hosts) { sub in
                            Text(String(repeating: "    ", count: sub.item.depth - draft.top.depth) + sub.text).tag(UUID?.some(sub.id))
                        }
                    }
                }
                ForEach($draft.subs) { $sub in
                    HStack(spacing: 12) {
                        if !draft.list {
                            TickButton(item: sub.item) {
                                let open = draft.open(under: sub.id).map(\.text)
                                if sub.item.done || open.isEmpty {
                                    sub.item.done.toggle()
                                    taps += 1
                                } else {
                                    finishing = (sub.id, open)
                                    asking = true
                                }
                            }
                            .tint(Theme.fg)
                        }
                        TextField(draft.list ? "Detail" : "Subtask", text: $sub.text).labelsHidden()
                            .strikethrough(sub.item.done)
                            .foregroundStyle(sub.item.done ? Theme.muted : Theme.fg)
                        Menu {
                            if let host = draft.host(sub.id) {
                                Button { draft.nest(sub.id) } label: {
                                    Label("\(draft.list ? "Move Under" : "Make Subtask of") \(squeeze(host.text).isEmpty ? host.item.text : host.text)", systemImage: "arrow.turn.down.right")
                                }
                            }
                            if !sub.item.label.isEmpty {
                                Button { draft.promote(sub.id) } label: { Label("Move Up a Level", systemImage: "arrow.up.left") }
                            }
                            Button(role: .destructive) { draft.remove(sub.id) } label: { Label("Delete", systemImage: "trash") }
                        } label: {
                            Label("Actions for \(sub.text)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1).swell(10, 8)
                        }
                        .swell(-10, -8)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.muted)
                    }
                    .padding(.leading, CGFloat(sub.item.depth - draft.top.depth - 1) * 24 * Theme.scale)
                }
                .onMove { draft.move($0, to: $1) }
            }
            .listRowBackground(Theme.surface)
            .listRowSeparator(.hidden)
            Section {
                if !draft.list {
                    if !draft.benched {
                        Button { done(ready, .top) } label: { Label("Move to Top of Section", systemImage: "arrow.up.to.line").sized() }
                            .disabled(untitled)
                    }
                    Button { done(ready, .bench) } label: {
                        Label(draft.benched ? "Bring Back from Bench" : "Send to Bench", systemImage: draft.benched ? "arrow.uturn.backward" : "chair.lounge").sized()
                    }
                    .disabled(untitled)
                }
                Button(role: .destructive) { confirming = true } label: { Text(draft.list ? "Delete Item" : "Delete Task").sized() }
                    .foregroundStyle(Theme.red)
            }
            .listRowBackground(Theme.surface)
            .listRowSeparator(.hidden)
        }
        .spacedRows()
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onChange(of: hosts.map(\.id)) { _, ids in if let under, !ids.contains(under) { self.under = nil } }
        .reordering()
        .paper()
        .confirmationDialog("Delete this \(draft.list ? "item" : "task")\(bare ? "" : draft.list ? " and its details" : " and its subtasks")?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(draft.list ? "Delete Item" : "Delete Task", role: .destructive) { delete(draft.top.label) }
        }
        .tickPrompt($asking, open: finishing?.open ?? []) { all in
            if let finishing {
                draft.tick(finishing.id, all: all)
                taps += 1
            }
        }
    }
}
#endif
