import SwiftUI

struct SectionPage: View {
    let name: String
    let section: Snapshot.Section?
    let shelf: [Card]
    let history: [Day]
    let group: Binding<String>
    let update: (Prefs) -> Bool
    @State private var standup = false
    @State private var coloring = false
    @AppStorage("vim") private var vim = false
    @Environment(\.prefs) private var prefs

    private var editor: PadEditor { .shared }
    private var list: Bool { section?.list == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let section {
                Text(section.name).font(Theme.type(.largeTitle, .bold)).foregroundStyle(prefs.color(name)).lineLimit(1).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .column()
                NativeHost(view: editor.view)
            } else {
                ContentUnavailableView("Section not found", systemImage: "questionmark.folder",
                                       description: Text("This section is no longer in today's tasks."))
            }
            if let error = editor.error {
                Text(error).font(Theme.type(.footnote)).foregroundStyle(Theme.red).padding(.horizontal).column()
            }
        }
        .paper()
        .commands("text", []) { command, _ in section != nil && editor.act(command) }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let section {
                    if list {
                        Button { Router.shared.renaming = section } label: { Label("Rename list", systemImage: "pencil") }
                    } else {
                        Button { standup = true } label: { Label("Standup", systemImage: "person.wave.2") }
                        Menu {
                            SectionItems(section: section, group: group) { coloring = true }
                        } label: { Label("More", systemImage: "ellipsis") }
                        .popover(isPresented: $coloring) { Swatches(name: section.name, update: update) }
                    }
                }
                Button { Rows.add() } label: { Label(list ? "Add item" : "Add task", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $standup) {
            if let section { StandupSheet(section: section, history: history).themed(prefs) }
        }
        .onChange(of: vim, initial: true) { editor.setVim(vim) }
        .onChange(of: prefs, initial: true) { style() }
        .onChange(of: section) { if section != nil { Task { await editor.sync() } } }
        .onChange(of: shelf) { Task { await editor.sync() } }
        .task(id: [name, section == nil ? "" : list ? "list" : "tasks"]) {
            guard section != nil else { return }
            await editor.open(name, list: list)
            while (try? await Task.sleep(for: .seconds(5))) != nil { await editor.sync() }
        }
        .onDisappear { Task { await editor.flush() } }
    }

    private func style() {
        editor.text.toggleBench = toggleBench
        editor.text.home = name
        editor.style(prefs.color(name), hidesBench: !prefs.showsBench(name))
    }

    private func toggleBench() { _ = update(prefs.togglingBench(name)) }
}

struct NativeHost: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        host.addSubview(view)
        return host
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
