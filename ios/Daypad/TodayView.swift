import SwiftUI
import WidgetKit

struct TodayView: View {
    private struct Buzz: Equatable {
        var feedback = SensoryFeedback.success
        var count = 0
    }

    private static let nudge = SensoryFeedback.impact(weight: .light)
    private static let query: NSMetadataQuery = {
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        return q
    }()

    @State private var state: Box.State = .loading
    @State private var buzz = Buzz()
    @State private var error: String?
    @State private var stuck: String?
    @AppStorage("tab") private var tab = "next"
    @AppStorage("openSection") private var page = ""
    #if os(macOS)
    @AppStorage("textSize") private var textSize = 18.0
    @AppStorage("groupFilter") private var groupFilter = ""
    @State private var helping = false
    @Environment(\.controlActiveState) private var active
    private var startText: Color { active == .inactive ? Theme.fg : Theme.bg }
    #else
    private let startText = Theme.bg
    #endif
    @State private var prefs = Prefs()
    @State private var settled = false
    @State private var saving = 0
    @State private var clear = FileManager.default.ubiquityIdentityToken == nil
    @State private var history: [Day] = []
    #if !os(macOS)
    @State private var editing: Edit?
    @State private var doomed: Edit?
    @State private var dooming = false
    @AppStorage("openList") private var listPage = ""
    @AppStorage("addsLast") private var addsLast = ""
    #endif
    @State private var finishing: [Snapshot.Item] = []
    @State private var finishingDay: Day.Spot?
    @State private var queue: Task<Void, Never>?
    @State private var writes = 0
    @State private var asking = false
    @State private var creating = false
    @Bindable private var router = Router.shared
    @Environment(\.scenePhase) private var scenePhase

    private var order: [String] { snapshot?.order(prefs) ?? [] }

    private var live: Bool {
        #if os(macOS)
        true
        #else
        scenePhase == .active
        #endif
    }

    var body: some View {
        content
            .task(id: live) {
                while live, !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(5))
                }
            }
            .task(id: live) {
                guard live, FileManager.default.ubiquityIdentityToken != nil else { return }
                Self.query.start()
                defer { Self.query.stop() }
                let updates = NotificationCenter.default
                    .notifications(named: .NSMetadataQueryDidUpdate).map { _ in () }
                for await _ in updates { await load() }
            }
            .task(id: [live ? "live" : "", snapshot?.day ?? ""]) {
                if live { await loadHistory() }
            }
            .sheet(isPresented: $router.adding, onDismiss: {
                Task { await load() }
            }) {
                let name = here
                AddSheet(groups: sheetGroups, section: name, list: name.flatMap { snapshot?.list($0) } != nil, feel: feel)
                    .themed(prefs)
            }
            #if os(macOS)
            .onAppear {
                Rows.shared.save = type
                PadEditor.landed = land
                PadEditor.submit = { send($0) }
            }
            .onChange(of: movable, initial: true) { Rows.shared.sections = movable }
            .onChange(of: home, initial: true) { Rows.shared.home = home }
            .onChange(of: tab) { _, tab in
                if tab == "done" { Task { await loadHistory() } }
            }
            .onChange(of: Rows.shared.sent) { _, sent in if let sent { run(sent.command) } }
            .sheet(isPresented: $helping) { KeysView().themed(prefs) }
            .confirmationDialog("Delete \"\(Rows.shared.doomed?.item.text ?? "")\"?",
                                isPresented: Binding(get: { Rows.shared.doomed != nil }, set: { if !$0 { Rows.shared.doomed = nil } }),
                                presenting: Rows.shared.doomed) { row in
                Button("Delete") { remove(row.item.label, from: row.spot) }
                    .keyboardShortcut(.defaultAction)
            } message: { row in
                if !kids(row.item.label, on: row.spot).isEmpty { Text("Its subtasks are deleted too.") }
            }
            #endif
            #if !os(macOS)
            .onChange(of: tab, initial: true) { _, new in if new == "sections" { tab = "next" } }
            .onChange(of: snapshot?.day) { dropOldFolds() }
            .onChange(of: snapshot?.list(page)?.name, initial: true) { _, name in
                guard let name else { return }
                listPage = name
                page = ""
                if tab == "next" { tab = "lists" }
            }
            .onChange(of: router.editing) { _, label in
                guard let label else { return }
                router.editing = nil
                editing = snapshot.flatMap { Edit(label, in: $0) }
            }
            .sheet(item: $editing) { edit in
                EditSheet(edit: edit, sections: snapshot?.sections(in: []).map(\.name) ?? [],
                          done: apply, delete: { remove($0) })
                    .themed(prefs)
            }
            .confirmationDialog(doomed?.list == true ? "Delete this item and its details?" : "Delete this task and its subtasks?",
                                isPresented: $dooming, titleVisibility: .visible, presenting: doomed) { edit in
                Button(edit.list ? "Delete Item" : "Delete Task", role: .destructive) { remove(edit.top.label) }
            }
            #endif
            .sheet(isPresented: $creating) {
                SectionSheet(taken: Set((snapshot?.tiles(in: []) ?? []).map { $0.name.lowercased() }),
                             list: tab == "lists" || here.flatMap { snapshot?.list($0) } != nil) { name, kind in
                    creating = false
                    send(Request.section(name, kind: kind))
                    enqueue {
                        guard snapshot?.tiles(in: []).contains(where: { $0.name == name }) == true else { return }
                        #if os(macOS)
                        Rows.shared.send(.page("/" + name))
                        #else
                        if kind == "list" { listPage = name } else { page = name }
                        tab = kind == "list" ? "lists" : "next"
                        #endif
                    }
                }
                .themed(prefs)
            }
            .sheet(item: $router.renaming) { section in
                SectionSheet(taken: Set(((snapshot?.tiles(in: []) ?? []) + (snapshot?.bench ?? [])).map { $0.name.lowercased() }), old: section.name, list: section.list == true) { name, _ in
                    router.renaming = nil
                    guard update(prefs.renamed(section.name, to: name)) else { return }
                    if page == section.name { page = name }
                    #if !os(macOS)
                    if listPage == section.name { listPage = name }
                    addsLast = addsLast.split(separator: "\n").map { $0 == section.name ? name : String($0) }.joined(separator: "\n")
                    #endif
                    send(Request.retitle(section.name, to: name))
                }
                .themed(prefs)
            }
            .tickPrompt($asking, open: finishing.dropFirst().map(\.text)) { all in
                let kids = finishing.dropFirst().filter { $0.depth == (finishing.first?.depth ?? 0) + 1 }.map(\.label)
                flip(Array(finishing.prefix(all ? .max : 1)), done: true, on: finishingDay,
                     then: all || kids.isEmpty ? [] : [Request.promote(kids.reversed())])
            }
            .onOpenURL { url in
                guard let tag = linked(url) else { router.adding = true; return }
                #if os(macOS)
                visit(tag)
                #else
                if tag.hasPrefix("/") {
                    tab = "next"
                    page = String(tag.dropFirst())
                } else {
                    if tag == "next" { page = "" }
                    tab = tag
                }
                #endif
            }
            .sensoryFeedback(trigger: buzz) { _, new in new.feedback }
            .onChange(of: error ?? stuck) { _, text in
                if let text { AccessibilityNotification.Announcement(text).post() }
            }
            .themed(prefs)
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .noICloud:
            ContentUnavailableView("iCloud Drive is off", systemImage: "icloud.slash",
                                   description: Text("Sign in to iCloud and turn on iCloud Drive for Daypad."))
                .fitted()
                .paper()
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).paper()
        case .empty where !clear:
            ContentUnavailableView("Checking iCloud…", systemImage: "icloud",
                                   description: Text("Looking for a pad from your other devices."))
                .fitted()
                .paper()
        case .empty:
            ContentUnavailableView {
                Label("No pad yet", systemImage: "square.and.pencil")
            } description: {
                Text("If you already use Daypad on another device, wait for iCloud to finish syncing.")
            } actions: {
                Button(action: start) { Text("Start today's pad").foregroundStyle(startText) }.buttonStyle(.borderedProminent)
            }
            .fitted()
            .paper()
            .safeAreaInset(edge: .bottom) { status() }
        case .ready(let snapshot):
            #if os(macOS)
            main(snapshot).id(textSize)
            #else
            TabView(selection: $tab) {
                Tab("Tasks", systemImage: "square.grid.2x2", value: "next") {
                    NavigationStack(path: path($page)) {
                        TasksPage(day: snapshot.day, sections: ranked(snapshot.sections(in: snapshot.scope(prefs.sectionsFilter)), order, by: \.name),
                                  toggle: { toggle($0) }, open: { page = $0 }, move: prefs.sortsByEdited == true ? nil : arrange,
                                  group: { group($0, snapshot) }, update: update, show: show)
                            .clears(snapshot.sections(in: []).filter { $0.openCount == 0 && !$0.tasks.isEmpty }.map(\.name))
                            .navigationDestination(for: String.self) { sectionPage($0, snapshot) }
                            .refreshable { await load() }
                            .safeAreaInset(edge: .bottom) { status() }
                            .toolbar {
                                ToolbarItemGroup(placement: .primaryAction) {
                                    FilterMenu(snapshot: snapshot, picked: snapshot.scope(prefs.sectionsFilter), pick: filter)
                                    Button { creating = true } label: { Label("New section", systemImage: "rectangle.badge.plus") }
                                    Button { router.adding = true } label: { Label("Add task", systemImage: "plus") }
                                }
                            }
                    }
                }
                Tab("Lists", systemImage: "list.bullet", value: "lists") {
                    NavigationStack(path: path($listPage)) {
                        listGrid(snapshot)
                            .navigationTitle("Lists")
                            .toolbar {
                                Button { creating = true } label: { Label("New list", systemImage: "plus") }
                            }
                    }
                }
                Tab("Done", systemImage: "checkmark.circle", value: "done") {
                    NavigationStack {
                        donePage(snapshot)
                            .refreshable {
                                await load()
                                await loadHistory()
                            }
                            .safeAreaInset(edge: .bottom) { status() }
                    }
                }
            }
            #endif
        }
    }

    private func donePage(_ snapshot: Snapshot) -> some View {
        DoneView(today: snapshot.today.sorted(by: prefs.sectionOrder ?? []),
                 history: past(snapshot).map { $0.sorted(by: prefs.sectionOrder ?? []) }, toggle: { toggle($0, on: $1.spot) })
    }

    private func group(_ name: String, _ snapshot: Snapshot) -> Binding<String> {
        Binding(get: { snapshot.group(name).lowercased() }, set: { send(Request.regroup(name, to: $0)) })
    }

    @ViewBuilder private func sectionPage(_ name: String, _ snapshot: Snapshot) -> some View {
        #if os(macOS)
        SectionPage(name: name, section: snapshot.tiles(in: []).first { $0.name == name }, shelf: snapshot.shelf(name),
                    history: past(snapshot), group: group(name, snapshot), update: update)
            .tint(prefs.color(name))
        #else
        if let list = snapshot.list(name) {
            ListView(section: list, send: { send($0, feel: Self.nudge) }, remove: doom)
                .safeAreaInset(edge: .bottom) { status() }
                .tint(prefs.color(name))
        } else {
            SectionView(section: snapshot.groups.flatMap(\.sections).first { $0.name == name },
                        shelf: snapshot.shelf(name),
                        history: past(snapshot), group: group(name, snapshot), toggle: { toggle($0) }, update: update, send: { send($0, feel: Self.nudge) },
                        others: snapshot.sections(in: []).map(\.name).filter { $0 != name }, remove: doom)
            .safeAreaInset(edge: .bottom) { status() }
            .tint(prefs.color(name))
        }
        #endif
    }

    #if os(macOS)
    private var scope: Set<String> { snapshot?.scope(groupFilter.components(separatedBy: "\n")) ?? [] }

    private func filter(_ groups: [String]?) { groupFilter = (groups ?? []).joined(separator: "\n") }
    #else
    private func filter(_ groups: [String]?) {
        var new = prefs
        new.sectionsFilter = groups
        update(new)
    }

    private func show(_ n: Int, in section: String) {
        withAnimation(Theme.motion(.snappy)) { _ = update(prefs.showing(n, in: section)) }
    }
    #endif

    private func arrange(_ next: [String]) {
        guard let snapshot else { return }
        var new = prefs
        new.sectionOrder = reordered(ranked(snapshot.tiles(in: []), prefs.sectionOrder ?? [], by: \.name).map(\.name), visible: next)
        if update(new) { feel(Self.nudge) }
    }

    #if os(macOS)
    private var selection: Binding<String?> {
        Binding(get: { tab == "sections" ? page.isEmpty ? nil : "/" + page : tab == "done" ? tab : "next" }, set: { new in
            guard let new else { return }
            tab = new.hasPrefix("/") ? "sections" : new
            if new.hasPrefix("/") { page = String(new.dropFirst()) }
        })
    }

    private func main(_ snapshot: Snapshot) -> some View {
        MainView(snapshot: snapshot, scope: scope, selection: selection, filter: filter, order: order,
                 arrange: prefs.sortsByEdited == true ? nil : arrange, update: update, create: { creating = true }) {
            Group {
                switch selection.wrappedValue {
                case "next": BoardView(snapshot: snapshot, scope: scope, group: { group($0, snapshot) }, update: update)
                case "done": donePage(snapshot)
                case nil: ContentUnavailableView("Pick a section", systemImage: "square.grid.2x2").paper()
                default: sectionPage(page, snapshot).id(page).navigationTitle("Daypad")
                }
            }
            .safeAreaInset(edge: .bottom) { status() }
        }
    }

    private func visit(_ tag: String) {
        Task { @MainActor in
            for _ in 0..<20 where NSApp.mainWindow == nil { try? await Task.sleep(for: .milliseconds(50)) }
            if NSApp.mainWindow?.attachedSheet == nil { Rows.shared.send(.page(tag)) } else { Rows.beep() }
        }
    }

    private func run(_ command: RowCommand) {
        switch command {
        case .page(let tag): selection.wrappedValue = tag
        case .keys: helping = true
        case .add:
            let text = PadEditor.current.text
            if text.isEditable, tab == "next" ? Panes.shared.editor != nil : tab == "sections" && snapshot?.tiles(in: []).contains(where: { $0.name == page }) == true {
                NSApp.mainWindow?.enterPage()
                text.add()
            } else {
                router.adding = true
            }
        case .section: creating = true
        case .filter: if let snapshot { filter(snapshot.cycled(scope)) }
        default: break
        }
    }

    private var home: String { (tab == "next" ? Panes.shared.focused : tab == "sections" ? page : nil) ?? "" }

    private var movable: [String] {
        guard tab != "done", let names = snapshot?.sections(in: []).map(\.name), names.contains(home) else { return [] }
        return names
    }

    private func land(_ new: Box.State) {
        writes += 1
        guard new != state else { return }
        state = new
        WidgetCenter.shared.reloadAllTimelines()
    }
    #endif

    private func status() -> some View {
        VStack(spacing: 4) {
            if let text = error ?? stuck {
                Text(text).font(Theme.type(.caption)).foregroundStyle(Theme.red)
            }
        }
        .padding(8)
    }

    #if !os(macOS)
    private func listGrid(_ snapshot: Snapshot) -> some View {
        let sections = ranked(snapshot.tiles(in: []), order, by: \.name).filter { $0.list == true }
        let total = sections.reduce(0) { $0 + $1.tasks.filter { $0.depth == 0 }.count }
        let summary = sections.isEmpty ? "No lists yet"
            : "\(total) \(total == 1 ? "item" : "items") in \(sections.count) \(sections.count == 1 ? "list" : "lists")"
        return SectionGrid(sections: sections, summary: summary, open: { listPage = $0 }, move: prefs.sortsByEdited == true ? nil : arrange,
                           group: { _ in nil }, update: update) { section, step in
            SectionTile(section: section, step: step)
        }
        .navigationDestination(for: String.self) { sectionPage($0, snapshot) }
        .refreshable { await load() }
        .safeAreaInset(edge: .bottom) { status() }
    }

    private func path(_ page: Binding<String>) -> Binding<[String]> {
        Binding(get: { page.wrappedValue.isEmpty ? [] : [page.wrappedValue] }, set: { page.wrappedValue = $0.last ?? "" })
    }
    #endif

    private var here: String? {
        var name = ""
        switch tab {
        #if os(macOS)
        case "sections": name = page
        #else
        case "next": name = page
        case "lists": name = listPage
        #endif
        default: break
        }
        return name.isEmpty ? nil : name
    }

    private var snapshot: Snapshot? {
        if case .ready(let snapshot) = state { return snapshot }
        return nil
    }

    private var sheetGroups: [Snapshot.Group] {
        snapshot?.groups ?? [Snapshot.Group(name: "Personal", sections: [Snapshot.Section(name: "Errands", tasks: [])])]
    }

    private func kids(_ label: String, on spot: Day.Spot?) -> [Snapshot.Item] {
        if let spot { return history.first { $0.spot == spot }?.kids(label) ?? [] }
        return snapshot.flatMap { Edit(label, in: $0) }?.was ?? []
    }

    private func toggle(_ item: Snapshot.Item, on spot: Day.Spot? = nil) {
        let open = kids(item.label, on: spot).filter { !$0.done }
        if item.done || open.isEmpty {
            flip([item], done: !item.done, on: spot)
        } else {
            finishing = [item] + open
            finishingDay = spot
            asking = true
        }
    }

    #if !os(macOS)
    private func apply(_ draft: Edit, then after: EditSheet.After) {
        editing = nil
        var parts = draft.requests()
        if after == .top, let home = snapshot?.sections(in: []).first(where: { $0.name == draft.section }) {
            parts.append(home.order(draft.label))
        }
        if after == .bench {
            parts.append(draft.benched ? Request.unbench(draft.label, to: draft.from) : Request.bench([draft.label]))
        }
        if !parts.isEmpty { send(Request.batch(parts), item: draft.list ? draft.top : nil, task: draft.list ? nil : draft.top) }
    }

    private func doom(_ label: String) {
        guard let edit = snapshot.flatMap({ Edit(label, in: $0) }) else { return }
        if edit.was.isEmpty {
            remove(label)
        } else {
            doomed = edit
            dooming = true
        }
    }
    #endif

    private func remove(_ label: String, from spot: Day.Spot? = nil) {
        #if !os(macOS)
        editing = nil
        #endif
        send(Request.rm([label]), to: spot, feel: Self.nudge)
    }

    private func flip(_ items: [Snapshot.Item], done: Bool, on spot: Day.Spot? = nil, then extra: [String] = []) {
        let labels = items.map(\.label).joined(separator: "\n")
        let request = done ? Request.tick(labels) : Request.untick(labels)
        let home = spot == nil ? snapshot.flatMap { Edit(items[0].label, in: $0) } : nil
        let back = home?.benched == true && items[0].depth == 0 ? [Request.unbench(items[0].label, to: home?.from ?? "")] : []
        send(Request.batch(back + [request] + extra), to: spot, feel: done ? .success : Self.nudge)
    }

    private func send(_ request: String, to spot: Day.Spot? = nil, item: Snapshot.Item? = nil, task: Snapshot.Item? = nil, feel feedback: SensoryFeedback = .success) {
        var request = request
        if let typed = Rows.shared.commit(), typed.spot == spot {
            request = request.components(separatedBy: "\n").map(typed.moved).joined(separator: "\n")
        }
        let sent = request
        enqueue {
            _ = await submit(feel: feedback) { try spot.map { try Box.send(sent, to: $0) } ?? Box.send(sent, item: item, task: task) }
            if spot != nil { await loadHistory() }
        }
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let before = queue
        queue = Task {
            await before?.value
            #if os(macOS)
            await PadEditor.flushAll()
            #endif
            await work()
        }
    }

    #if os(macOS)
    private func type(_ typed: Typed) {
        enqueue {
            let ok = await submit(animated: false) { try Box.send(typed) }
            if typed.spot != nil { await loadHistory() }
            if ok {
                Rows.shared.done(typed)
            } else if !Rows.shared.restore(typed) {
                error = [error, "Your edit \"\(typed.text)\" was not saved."].compactMap(\.self).joined(separator: " ")
            }
        }
    }
    #endif

    private func feel(_ feedback: SensoryFeedback) {
        buzz = Buzz(feedback: feedback, count: buzz.count + 1)
    }

    private func fail(_ message: String) {
        error = message
        feel(.error)
    }

    private func submit(animated: Bool = true, feel feedback: SensoryFeedback = .success, _ work: @escaping @Sendable () throws -> Box.State) async -> Bool {
        writes += 1
        defer { writes += 1 }
        do {
            let new = try await Task.detached(operation: work).value
            withAnimation(animated ? Theme.motion(.default) : nil) { state = new }
            error = nil
            feel(feedback)
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            fail(error.localizedDescription)
            await load()
            return false
        }
    }

    private func start() {
        Task {
            do {
                state = try await Task.detached { try Box.start() }.value
                error = nil
                feel(.success)
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    @discardableResult private func update(_ new: Prefs) -> Bool {
        guard settled else { fail("Still syncing with iCloud. Try again in a moment."); return false }
        prefs = new
        saving += 1
        save { try Box.save(prefs: new) }
        return true
    }

    private func save(_ write: @escaping @Sendable () throws -> Void) {
        Task {
            defer { saving -= 1 }
            do {
                try await Task.detached(operation: write).value
                error = nil
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private static var listsPad: Bool {
        query.disableUpdates()
        defer { query.enableUpdates() }
        return (0..<query.resultCount).contains {
            (query.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemFSNameKey) as? String == "sprintpad.md"
        }
    }

    private func load() async {
        let before = prefs
        if saving == 0, let saved = await Task.detached(operation: { Box.prefs() }).value, saving == 0, prefs == before {
            if prefs != saved { prefs = saved }
            settled = true
        }
        let mark = writes
        let (new, failure) = await Task.detached {
            var failure: String?
            let new = Box.load(writing: true) { failure = $0.localizedDescription }
            return (new, failure)
        }.value
        guard mark == writes else { return }
        stuck = failure
        clear = FileManager.default.ubiquityIdentityToken == nil
            || (Self.query.isStarted && !Self.query.isStopped && !Self.query.isGathering && !Self.listsPad)
        if new != state {
            state = new
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func past(_ snapshot: Snapshot) -> [Day] { history.filter { $0.day != snapshot.day } }

    private func loadHistory() async {
        history = await Task.detached { Box.history(open: !Theme.touch) }.value
    }

    #if !os(macOS)
    private func dropOldFolds() {
        guard let snapshot else { return }
        router.folded.formIntersection((snapshot.tiles(in: []) + (snapshot.bench ?? [])).flatMap { $0.tasks.map(\.label) })
    }
    #endif
}
