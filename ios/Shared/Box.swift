import Foundation

enum Box {
    enum State: Equatable, Sendable { case noICloud, loading, empty, ready(Snapshot) }

    private struct Stamp: Codable, Equatable {
        var hash: Int
        var time: Int
        var made: Bool
    }

    private static let lock = NSRecursiveLock()

    private static let device: String = {
        if let id = UserDefaults.standard.string(forKey: "device") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "device")
        return id
    }()

    static let container = "iCloud.com.waxmard.daypad"

    static func root() -> URL? {
        #if targetEnvironment(simulator) || (os(macOS) && DEBUG)
        let fixture = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DAYPAD_BOX"] ?? "/tmp/daypad-box")
        if FileManager.default.fileExists(atPath: fixture.path) { return fixture }
        #endif
        guard let base = FileManager.default.url(forUbiquityContainerIdentifier: container) else { return nil }
        let docs = base.appendingPathComponent("Documents")
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs
    }

    static func load(
        writing: Bool = false, mine: Bool = false, root: URL? = root(), now: Date = .now, failed: (Error) -> Void = { _ in }
    ) -> State {
        guard let root else { return .noICloud }
        lock.lock()
        defer { lock.unlock() }
        guard let pad = pads(root).last else { return .empty }
        if writing {
            resolve(pad)
            resolve(root.appendingPathComponent("bench.md"))
            resolve(root.appendingPathComponent("lists.md"), lists: true)
            keep(root.appendingPathComponent("prefs.json"))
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
        let prior = seeded == merged ? nil : (try? files(root, merged)).map { Pad.snapshot($0).hashes }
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
        stamp(&snapshot, prior: prior, root: root, now: now, writing: writing, mine: mine)
        return .ready(snapshot)
    }

    static func send(
        _ request: String, then more: (kids: [String], label: String, home: String)? = nil,
        item: Snapshot.Item? = nil, task: Snapshot.Item? = nil,
        root: URL? = root(), now: Date = .now, lost: Error? = nil
    ) throws -> State {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        _ = load(writing: true, root: root, now: now)
        guard let pad = pads(root).last, let text = read(pad) else { throw CocoaError(.fileNoSuchFile) }
        let was = try files(root, text)
        if let task, try !Pad.has(was, task.label) { throw Pad.Lost(task: task.text) }
        let added = try item.map { try Pad.patch(was, $0, request) } ?? Pad.apply(request, to: was)
        if added == was, let lost { throw lost }
        var new = added
        if let more {
            guard try Pad.has(added, more.label) || Pad.has(.init(pad: added.lists), more.label) else { throw Pad.Lost(task: more.home) }
            new = Pad.apply(Request.sub(more.kids.joined(separator: "\n"), under: more.label, last: true), to: added)
        }
        try store(new, was: was, root: root, pad: pad)
        return load(writing: true, mine: true, root: root, now: now)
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

    static func refuseBenched(_ task: String, in section: String, root: URL? = root()) throws {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        lock.lock()
        defer { lock.unlock() }
        let bench = try files(root, "").bench
        if (try? Pad.addTask(bench, task, to: section))?.changed == false {
            throw Pad.Benched(task: task, section: section)
        }
    }

    static func edit(root: URL, now: Date = .now, _ change: (String) throws -> String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard case .ready = load(writing: true, root: root, now: now),
              let pad = pads(root).last, let text = read(pad) else { throw CocoaError(.fileReadUnknown) }
        let new = try change(text)
        if new != text {
            try write(new, to: pad)
            _ = load(writing: true, mine: true, root: root, now: now)
        }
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
            state = load(writing: true, mine: true, root: root, now: now)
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
        var out: [URL] = []
        for year in listing(root) where year.first.map({ ("0"..."9").contains($0) }) == true {
            let parent = root.appendingPathComponent(year)
            for folder in listing(parent) {
                let dir = parent.appendingPathComponent(folder)
                if listing(dir).contains("sprintpad.md") { out.append(dir.appendingPathComponent("sprintpad.md")) }
            }
        }
        return out
    }

    private static func listing(_ dir: URL) -> [String] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).map {
            $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0
        }
        return Set(names).sorted()
    }

    private static func copies(of pad: URL) -> [URL] {
        let dir = pad.deletingLastPathComponent()
        return listing(dir).filter { name in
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

    private static func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        var failure: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &failure) { at in
            do { try body(at) } catch { thrown = error }
        }
        if let error = thrown ?? failure { throw error }
    }

    private static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try coordinate(url, .forReplacing) { try text.write(to: $0, atomically: true, encoding: .utf8) }
    }

    private static func remove(_ url: URL) throws {
        try coordinate(url, .forDeleting) { try FileManager.default.removeItem(at: $0) }
    }

    private static func files(_ root: URL, _ pad: String) throws -> Pad.Files {
        func shelf(_ name: String, _ head: String) throws -> String {
            let url = root.appendingPathComponent(name)
            guard let text = read(url) ?? (exists(url) ? nil : "") else {
                throw CocoaError(.fileReadUnknown)
            }
            return text.hasPrefix("# ") ? text : head + text
        }
        return try Pad.Files(pad: pad, bench: Pad.boxed(shelf("bench.md", Pad.bench)), lists: Pad.boxed(shelf("lists.md", Pad.lists)))
    }

    private static func store(_ new: Pad.Files, was: Pad.Files, root: URL, pad: URL) throws {
        let main = (url: pad, new: new.pad, was: was.pad)
        let shelf = (url: root.appendingPathComponent("bench.md"), new: new.bench, was: was.bench)
        for part in new.bench.utf8.count > was.bench.utf8.count ? [shelf, main] : [main, shelf] where part.new != part.was {
            try write(part.new, to: part.url)
        }
        if new.lists != was.lists { try write(Pad.plain(new.lists), to: root.appendingPathComponent("lists.md")) }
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

    private static func stamp(_ snapshot: inout Snapshot, prior: [String: Int]?, root: URL, now: Date, writing: Bool, mine: Bool) {
        let dir = root.appendingPathComponent("edits"), file = dir.appendingPathComponent("\(device).json")
        func stamps(_ url: URL) -> [String: Stamp]? {
            read(url).map { (try? JSONDecoder().decode([String: Stamp].self, from: Data($0.utf8))) ?? [:] }
        }
        let saved = exists(file) ? stamps(file) : [:]
        let own = saved ?? [:]
        let others = listing(dir).filter { $0.hasSuffix(".json") && $0 != file.lastPathComponent }
        let all = [own] + others.compactMap { stamps(dir.appendingPathComponent($0)) }
        func best(_ name: String, _ hash: Int) -> Stamp? {
            let hits = all.compactMap { $0[name] }.filter { $0.hash == hash }
            return hits.filter(\.made).max { $0.time < $1.time } ?? hits.min { $0.time < $1.time }
        }
        let time = Int(now.timeIntervalSince1970)
        var new: [String: Stamp] = [:]
        for (name, hash) in snapshot.hashes {
            if mine, !own.isEmpty, own[name]?.hash != hash {
                new[name] = Stamp(hash: hash, time: time, made: true)
            } else {
                var hit = prior?[name].flatMap { best(name, $0) } ?? best(name, hash) ?? Stamp(hash: hash, time: time, made: false)
                hit.hash = hash
                new[name] = hit
            }
        }
        func dated(_ section: Snapshot.Section) -> Snapshot.Section {
            var out = section
            out.edited = new[section.name.lowercased()]?.time
            return out
        }
        for g in snapshot.groups.indices { snapshot.groups[g].sections = snapshot.groups[g].sections.map(dated) }
        snapshot.lists = snapshot.lists?.map(dated)
        if writing, saved != nil, new != own, let json = try? JSONEncoder().encode(new) {
            try? write(String(decoding: json, as: UTF8.self), to: file)
        }
    }
}
