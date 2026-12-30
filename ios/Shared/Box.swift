import Foundation

enum Box {
    enum State: Equatable, Sendable { case noICloud, loading, empty, ready(Snapshot) }

    private static let lock = NSRecursiveLock()

    static func root() -> URL? {
        #if targetEnvironment(simulator) || (os(macOS) && DEBUG)
        let fixture = URL(fileURLWithPath: "/tmp/daypad-box")
        if FileManager.default.fileExists(atPath: fixture.path) { return fixture }
        #endif
        guard let base = FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.com.waxmard.daypad") else { return nil }
        let docs = base.appendingPathComponent("Documents")
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs
    }

    static func load(writing: Bool = false, root: URL? = root(), now: Date = .now, failed: (Error) -> Void = { _ in }) -> State {
        guard let root else { return .noICloud }
        lock.lock()
        defer { lock.unlock() }
        guard let pad = pads(root).last else { return .empty }
        if writing {
            resolve(pad)
            resolve(root.appendingPathComponent("bench.md"))
            resolve(root.appendingPathComponent("lists.md"), lists: true)
            keep(root.appendingPathComponent("prefs.json"))
            keep(root.appendingPathComponent("stamps.json"))
        }
        guard let text = read(pad) else { return .loading }
        var merged = text
        var folded: [URL] = []
        for copy in copies(of: pad) {
            guard let other = read(copy) else { continue }
            merged = Pad.merge(merged, other)
            folded.append(copy)
        }
        var seeded = Pad.seed(merged, on: now)
        if writing {
            do {
                if seeded != text { try write(seeded, to: pad) }
                for copy in folded { try remove(copy) }
                if Pad.folder(now) > month(of: pad) {
                    let next = home(root, now)
                    let (block, rest) = Pad.cutDay(seeded)
                    try write(block, to: next)
                    try write(rest, to: pad)
                    seeded = block
                }
            } catch { failed(error) }
        }
        guard let shelves = try? files(root, seeded) else { return .loading }
        var snapshot = Pad.snapshot(shelves)
        stamp(&snapshot, root: root, now: now, writing: writing)
        return .ready(snapshot)
    }

    static func send(
        _ request: String, item: Snapshot.Item? = nil, task: Snapshot.Item? = nil, root: URL? = root(), now: Date = .now, lost: Error? = nil
    ) throws -> State {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        _ = load(writing: true, root: root, now: now)
        guard let pad = pads(root).last, let text = read(pad) else { throw CocoaError(.fileNoSuchFile) }
        let was = try files(root, text)
        if let task, try !Pad.has(was, task.label) { throw Pad.Lost(task: task.text) }
        let new = try item.map { try Pad.patch(was, $0, request) } ?? Pad.apply(request, to: was)
        if new == was, let lost { throw lost }
        try store(new, was: was, root: root, pad: pad)
        return load(writing: true, root: root, now: now)
    }

    static func send(_ typed: Typed, root: URL? = root(), now: Date = .now) throws -> State {
        let request = Request.rename(typed.old.label, to: typed.text), lost = Pad.Lost(task: typed.old.text)
        guard let spot = typed.spot else { return try send(request, root: root, now: now, lost: lost) }
        return try send(request, to: spot, root: root, now: now, lost: lost)
    }

    static func send(_ request: String, to spot: Day.Spot, root: URL? = root(), now: Date = .now, lost: Pad.Lost? = nil) throws -> State {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        let pad = root.appendingPathComponent(spot.file).appendingPathComponent("sprintpad.md")
        resolve(pad)
        guard let text = read(pad) else { throw CocoaError(.fileReadUnknown) }
        let new = try Pad.patch(text, spot, request)
        if new == text, let lost { throw lost }
        if new != text { try write(new, to: pad) }
        return load(writing: true, root: root, now: now)
    }

    static func start(root: URL? = root(), now: Date = .now) throws -> State {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        if pads(root).isEmpty { try write(Pad.seed("", on: now), to: home(root, now)) }
        return load(writing: true, root: root, now: now)
    }

    static func today(root: URL, now: Date = .now) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let pad = pads(root).last, let text = read(pad) else { return nil }
        return Pad.seed(copies(of: pad).compactMap(read).reduce(text, Pad.merge), on: now)
    }

    static func edit(root: URL, now: Date = .now, _ change: (String) throws -> String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard case .ready = load(writing: true, root: root, now: now),
              let pad = pads(root).last, let text = read(pad) else { throw CocoaError(.fileReadUnknown) }
        let new = try change(text)
        if new != text { try write(new, to: pad) }
    }

    static func sync(
        _ section: String, list: Bool, base: Pad.Page?, mine: Pad.Page?, root: URL? = root(), now: Date = .now
    ) throws -> (page: Pad.Page, state: State) {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        var state = load(writing: true, root: root, now: now)
        guard case .ready = state, let pad = pads(root).last, let text = read(pad) else { throw CocoaError(.fileReadUnknown) }
        let was = try files(root, text)
        var new = was
        func part(_ file: String, _ base: String, _ mine: String, like head: String? = nil) throws -> String {
            let body = Pad.body(file, section) ?? ""
            let theirs = list ? Pad.plain(body) : body
            let merged = Pad.rebase(base, mine: mine, theirs: theirs)
            return merged == theirs ? file : try Pad.fill(file, section, list ? Pad.boxed(merged) : merged, like: head)
        }
        if let base, let mine, base != mine {
            if list {
                new.lists = try part(was.lists, base.tasks, mine.tasks)
            } else {
                new.pad = try part(was.pad, base.tasks, mine.tasks)
                new.bench = try part(was.bench, base.bench, mine.bench, like: Pad.heading(new.pad, section))
            }
        }
        if new != was {
            try store(new, was: was, root: root, pad: pad)
            state = load(writing: true, root: root, now: now)
        }
        let tasks = Pad.body(list ? new.lists : new.pad, section) ?? ""
        let page = list ? Pad.Page(tasks: Pad.plain(tasks)) : Pad.Page(tasks: tasks, bench: Pad.body(new.bench, section) ?? "")
        return (page, state)
    }

    static func prefs(root: URL? = root()) -> Prefs? {
        guard let file = root?.appendingPathComponent("prefs.json") else { return Prefs() }
        guard let text = read(file) else { return exists(file) ? nil : Prefs() }
        return (try? JSONDecoder().decode(Prefs.self, from: Data(text.utf8))) ?? Prefs()
    }

    static func history(open: Bool = false, root: URL? = root(), now: Date = .now) -> [Day] {
        guard let root else { return [] }
        let files = pads(root).suffix(2).reversed().map { (file: month(of: $0), text: read($0)) }
        guard let newest = files.first?.text else { return [] }
        let previous = files.dropFirst().compactMap { pad in pad.text.map { (file: pad.file, text: $0) } }
        return Pad.history([(file: files[0].file, text: Pad.seed(newest, on: now))] + previous, days: 30, open: open)
    }

    static func save(prefs: Prefs) throws {
        guard let root = root() else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(prefs).write(to: root.appendingPathComponent("prefs.json"), options: .atomic)
    }

    private static func pads(_ root: URL) -> [URL] {
        func names(_ dir: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }
        var out: [URL] = []
        for year in names(root) where year.first.map({ ("0"..."9").contains($0) }) == true {
            let parent = root.appendingPathComponent(year)
            for folder in names(parent) {
                let dir = parent.appendingPathComponent(folder)
                let inside = names(dir)
                if inside.contains("sprintpad.md") || inside.contains(".sprintpad.md.icloud") {
                    out.append(dir.appendingPathComponent("sprintpad.md"))
                }
            }
        }
        return out
    }

    private static func copies(of pad: URL) -> [URL] {
        let dir = pad.deletingLastPathComponent()
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).map {
            $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0
        }
        return Set(names).sorted().filter { name in
            let n = name.dropFirst(10).dropLast(3)
            return name.hasPrefix("sprintpad ") && name.hasSuffix(".md") && !n.isEmpty && n.allSatisfy(\.isNumber)
        }.map { dir.appendingPathComponent($0) }
    }

    private static func exists(_ url: URL) -> Bool {
        let stub = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: stub.path)
    }

    private static func month(of pad: URL) -> String {
        pad.deletingLastPathComponent().pathComponents.suffix(2).joined(separator: "/")
    }

    private static func home(_ root: URL, _ now: Date) -> URL {
        root.appendingPathComponent(Pad.folder(now), isDirectory: true).appendingPathComponent("sprintpad.md")
    }

    private static func read(_ url: URL) -> String? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        var text: String?
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { at in
            text = try? String(contentsOf: at, encoding: .utf8)
        }
        return text
    }

    private static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var failure: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { at in
            do { try text.write(to: at, atomically: true, encoding: .utf8) } catch { thrown = error }
        }
        if let error = thrown ?? failure { throw error }
    }

    private static func remove(_ url: URL) throws {
        var failure: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &failure) { at in
            do { try FileManager.default.removeItem(at: at) } catch { thrown = error }
        }
        if let error = thrown ?? failure { throw error }
    }

    private static func files(_ root: URL, _ pad: String) throws -> Pad.Files {
        func shelf(_ name: String, _ head: String) throws -> String {
            let url = root.appendingPathComponent(name)
            guard let text = read(url) ?? (exists(url) ? nil : "") else {
                throw CocoaError(.fileReadUnknown)
            }
            return text.hasPrefix("# ") ? text : head + text
        }
        return try Pad.Files(pad: pad, bench: shelf("bench.md", Pad.bench), lists: Pad.boxed(shelf("lists.md", Pad.lists)))
    }

    private static func store(_ new: Pad.Files, was: Pad.Files, root: URL, pad: URL) throws {
        let main = (url: pad, new: new.pad, was: was.pad)
        let shelf = (url: root.appendingPathComponent("bench.md"), new: new.bench, was: was.bench)
        for part in new.bench.utf8.count > was.bench.utf8.count ? [shelf, main] : [main, shelf] where part.new != part.was {
            try write(part.new, to: part.url)
        }
        if new.lists != was.lists { try write(Pad.plain(new.lists), to: root.appendingPathComponent("lists.md")) }
        let names = touched(Pad.snapshot(was), Pad.snapshot(new))
        guard !names.isEmpty else { return }
        let old = (UserDefaults.standard.string(forKey: "editedSections") ?? "").split(separator: "\n").map(String.init)
        let order = names.reversed().reduce(old) { remember($1, in: $0, max: 100) }
        if order != old { UserDefaults.standard.set(order.joined(separator: "\n"), forKey: "editedSections") }
    }

    private static func resolve(_ url: URL, lists: Bool = false) {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty,
              let current = read(url) else { return }
        var text = current
        var folded: [NSFileVersion] = []
        for version in conflicts {
            guard let other = read(version.url) else { continue }
            text = lists ? Pad.plain(Pad.merge(Pad.boxed(text), Pad.boxed(other))) : Pad.merge(text, other)
            folded.append(version)
        }
        guard !folded.isEmpty else { return }
        if text != current, (try? write(text, to: url)) == nil { return }
        for version in folded { version.isResolved = true }
        if folded.count == conflicts.count { try? NSFileVersion.removeOtherVersionsOfItem(at: url) }
    }

    private static func keep(_ url: URL) {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return }
        for version in conflicts { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    private static func stamp(_ snapshot: inout Snapshot, root: URL, now: Date, writing: Bool) {
        let file = root.appendingPathComponent("stamps.json")
        let old = read(file).flatMap { try? JSONDecoder().decode([String: [Int]].self, from: Data($0.utf8)) } ?? [:]
        let time = Int(now.timeIntervalSince1970)
        var new: [String: [Int]] = [:]
        for g in snapshot.groups.indices {
            for s in snapshot.groups[g].sections.indices {
                let section = snapshot.groups[g].sections[s]
                let hash = Int(truncatingIfNeeded: djb2(section.lines))
                let edited = old[section.name].flatMap { $0.count == 2 && $0[0] == hash ? $0[1] : nil } ?? time
                snapshot.groups[g].sections[s].edited = edited
                new[section.name] = [hash, edited]
            }
        }
        if writing, new != old { try? JSONEncoder().encode(new).write(to: file, options: .atomic) }
    }
}
