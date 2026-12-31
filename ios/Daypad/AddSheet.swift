import SwiftUI

struct AddSheet: View {
    let groups: [Snapshot.Group]
    let fixed: Bool
    let list: Bool
    let feel: (SensoryFeedback) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sub = ""
    @State private var subs: [String] = []
    @State private var section: String
    @State private var error: String?
    @State private var parent = ""
    @AppStorage("lastParent") private var lastParent = ""
    @State private var last = false
    @AppStorage("addsLast") private var addsLast = ""
    @FocusState private var focused: Bool
    @FocusState private var subFocused: Bool
    @Environment(\.prefs) private var prefs
    @ScaledMetric(relativeTo: .caption2) private var mark: CGFloat = 12

    init(groups: [Snapshot.Group], section: String?, list: Bool, feel: @escaping (SensoryFeedback) -> Void) {
        self.groups = groups
        self.list = list
        self.feel = feel
        let names = Set(groups.flatMap(\.sections).map(\.name))
        let recent = byEdit(groups.flatMap(\.sections)).first?.name
        fixed = list || (section.map(names.contains) ?? false)
        let start = (fixed ? section : nil) ?? recent ?? "Errands"
        _section = State(initialValue: start)
        _last = State(initialValue: Theme.touch ? lows.contains(start) : list)
    }

    private var lows: [String] { addsLast.split(separator: "\n").map(String.init) }

    private var sections: [Snapshot.Section] {
        var seen = Set<String>()
        let all = groups.flatMap(\.sections).filter { seen.insert($0.name).inserted }
        return byEdit(ranked(all, prefs.sectionOrder ?? [], by: \.name))
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var kids: [String] {
        let text = squeeze(sub)
        return text.isEmpty || subs.contains { $0.lowercased() == text.lowercased() } ? subs : subs + [text]
    }

    private var parents: [Snapshot.Item] {
        groups.flatMap(\.sections).first { $0.name == section }?.parents ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(list ? "Item" : "Task", text: $text)
                        .focused($focused)
                        .onSubmit(add)
                    TextField(list ? "Add detail" : "Add subtask", text: $sub)
                        .focused($subFocused)
                        .onSubmit {
                            if kids.count > subs.count {
                                feel(.impact(weight: .light))
                                subs = kids
                                sub = ""
                            }
                            subFocused = true
                        }
                    ForEach(subs, id: \.self) { kid in
                        HStack(spacing: 12) {
                            Text(kid)
                            Spacer(minLength: 0)
                            Button { subs.removeAll { $0 == kid } } label: {
                                Label("Remove \(kid)", systemImage: "xmark.circle").labelStyle(.iconOnly)
                                    .dynamicTypeSize(...DynamicTypeSize.accessibility1).swell(10, 8)
                            }
                            .swell(-10, -8)
                            .buttonStyle(.borderless)
                            .foregroundStyle(Theme.muted)
                        }
                        .padding(.leading, 24 * Theme.scale)
                    }
                    if !parents.isEmpty {
                        Picker("Subtask of", selection: $parent) {
                            Text("None").tag("")
                            ForEach(parents, id: \.label) { item in
                                Text(String(repeating: "    ", count: item.depth) + item.text).tag(item.label)
                            }
                        }
                    }
                    if Theme.touch {
                        LabeledContent("Add to") {
                            Picker("Add to", selection: $last) {
                                Text("Top").tag(false)
                                Text("Bottom").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if let error {
                        Text(error).foregroundStyle(Theme.red)
                    }
                }
                .listRowBackground(Theme.surface)
                .listRowSeparator(.hidden)
                if !fixed {
                    Section {
                        Wrap {
                            ForEach(sections) { s in
                                let picked = s.name == section
                                Button { section = s.name } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: picked ? "checkmark" : "circle.fill")
                                            .font(Theme.type(.caption2, .bold))
                                            .foregroundStyle(picked ? Theme.fg : prefs.color(s.name))
                                            .frame(width: mark * max(1, Theme.scale * 14 / 18))
                                            .accessibilityHidden(true)
                                        Text(s.name).font(Theme.type(.subheadline)).multilineTextAlignment(.leading).foregroundStyle(Theme.fg)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 40)
                                    .washed(prefs.color(s.name), on: picked, in: Capsule())
                                    .background(picked ? .clear : Theme.surface, in: Capsule())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityAddTraits(picked ? .isSelected : [])
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .spacedRows()
            .paper()
            .sheetSized()
            .interactiveDismissDisabled(!kids.isEmpty)
            .onChange(of: parents.map(\.label)) { _, labels in
                if !labels.contains(parent) { parent = "" }
            }
            .onChange(of: section, initial: true) {
                parent = parents.contains(where: { $0.label == lastParent }) ? lastParent : ""
            }
            .onChange(of: section) { last = lows.contains(section) }
            .onChange(of: error) { _, text in
                if let text { AccessibilityNotification.Announcement(text).post() }
            }
            .navigationTitle(fixed ? "Add to \(section)" : "Add Task")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(trimmed.isEmpty)
                }
            }
            .onAppear { focused = true }
        }
    }

    private func add() {
        guard !trimmed.isEmpty else { return }
        let request = parent.isEmpty ? Request.add(trimmed, to: section, last: last) : Request.sub(trimmed, under: parent, last: last)
        let task = squeeze(trimmed), home = parent.isEmpty ? section : nil
        let host = parents.first { $0.label == parent }
        let twin = Pad.Twin(task: task, home: host?.text ?? section)
        let more = kids.isEmpty ? nil : (kids: kids, label: host?.child(task) ?? Request.label(task, in: section), home: host?.text ?? section)
        Task {
            do {
                try await Task.detached {
                    if let home { try Box.refuseBenched(task, in: home) }
                    _ = try Box.send(request, then: more, lost: twin)
                }.value
                if !list { lastParent = parent }
                if Theme.touch {
                    addsLast = ((last ? [section] : []) + lows.filter { $0 != section }).joined(separator: "\n")
                }
                feel(.success)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                feel(.error)
            }
        }
    }
}

func wrapped(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var row: CGFloat = 0
    return sizes.map { size in
        let w = min(size.width, width)
        if x > 0, x + w > width {
            x = 0
            y += row + spacing
            row = 0
        }
        let frame = CGRect(x: x, y: y, width: w, height: size.height)
        x += w + spacing
        row = max(row, size.height)
        return frame
    }
}

private struct Wrap: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(subviews, width)
        return CGSize(width: width.isFinite ? width : frames.map(\.maxX).max() ?? 0,
                      height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        wrapped(subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            return size.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : size
        }, width: width, spacing: 8)
    }
}
