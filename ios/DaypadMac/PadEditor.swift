import SwiftUI
import VimMode

@MainActor @Observable final class PadEditor {
    static let shared = PadEditor()
    static var current: PadEditor { Panes.shared.editor ?? shared }
    static var landed: (Box.State) -> Void = { _ in }
    static var submit: (String) -> Void = { _ in }

    private struct Save {
        let section: String
        let list: Bool
        let base: Pad.Page?
        let mine: Pad.Page?
    }

    private(set) var error: String? {
        didSet { if let error, error != oldValue { AccessibilityNotification.Announcement(error).post() } }
    }
    private(set) var height: CGFloat = 0
    @ObservationIgnored let text = PadText(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
    @ObservationIgnored let view = NSView()
    @ObservationIgnored let bar: VimBar
    @ObservationIgnored private let pane: Bool
    @ObservationIgnored private var above: NSLayoutConstraint!
    @ObservationIgnored private var below: NSLayoutConstraint!
    @ObservationIgnored private var section: String?
    @ObservationIgnored private var list = false
    @ObservationIgnored private var base: Pad.Page?
    @ObservationIgnored private var line = false
    @ObservationIgnored private var late: (sent: Pad.Page, page: Pad.Page)?
    @ObservationIgnored private var owed: [Save] = []
    @ObservationIgnored private var sending: Pad.Page?
    @ObservationIgnored private var busy = false { didSet { if !busy { sending = nil } } }
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var spots: [String: Int] = [:]
    @ObservationIgnored private var folds: [String: Set<String>] = [:]

    init(pane: Bool = false) {
        self.pane = pane
        bar = VimBar(for: text)
        let scroll = pane ? FlatScroll() : NSScrollView()
        scroll.hasVerticalScroller = !pane
        scroll.automaticallyAdjustsContentInsets = !pane
        scroll.documentView = text
        scroll.drawsBackground = false
        bar.insertColor = NSColor(Theme.hues[3])
        bar.drawsSeparator = false
        for part in pane ? [scroll] : [scroll, bar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        below = scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor), below,
        ])
        if pane {
            text.pane = true
            text.minSize = .zero
            text.resized = { [unowned self] in if height != $0 { height = $0 } }
        } else {
            above = scroll.bottomAnchor.constraint(equalTo: bar.topAnchor)
            bar.isHidden = true
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }
        text.start()
        text.isEditable = false
        text.changed = { [unowned self] in soon() }
        text.send = { [unowned self] in move(to: $0, $1) }
        text.onModeChange = { [unowned self] in if $0 == .normal { soon() } }
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [unowned self] _ in
            MainActor.assumeIsolated { saveFolds(); _ = Task { await flush() } }
        }
        center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [unowned self] _ in
            MainActor.assumeIsolated { finish() }
        }
    }

    func setVim(_ on: Bool) {
        text.setVim(on)
        guard !pane else { return }
        bar.isHidden = !on
        (on ? below : above)?.isActive = false
        (on ? above : below)?.isActive = true
    }

    func style(_ tint: Color, hidesBench: Bool) {
        text.tint = NSColor(tint)
        text.restyle()
        let size = Theme.size - 2
        bar.useFont(Theme.face(size), bold: Theme.face(size, bold: true))
        for row in bar.subviews.flatMap(\.subviews) {
            row.constraints.first { $0.firstItem === row && $0.firstAttribute == .height && $0.secondItem == nil }?.constant = (size * 1.4).rounded(.up)
        }
        guard text.benchHidden != hidesBench else { return }
        text.benchHidden = hidesBench
        if base != nil { Task { await sync() } }
    }

    private var page: Pad.Page { clean(Outline.page(text.lines)) }

    private func clean(_ page: Pad.Page) -> Pad.Page {
        func boxed(_ text: String) -> String {
            let new = Pad.boxed(Pad.clean(text))
            return list ? Pad.plain(new) : new
        }
        return Pad.Page(tasks: boxed(page.tasks), bench: boxed(page.bench))
    }

    private var last: Pad.Page? { late?.sent ?? base }
    private var changed: Bool { last.map { clean($0) != page } ?? false }

    private func shown(_ page: Pad.Page) -> Pad.Page {
        guard !list else { return page }
        let kept = text.lines.prefix { $0 != Outline.divider }.compactMap { Outline.item($0) }.filter { $0.indent == 0 && $0.box == "x" }
        return Pad.Page(tasks: Pad.visible(page.tasks, keep: Set(kept.map { $0.text.trimmingCharacters(in: .whitespaces) })), bench: text.benchHidden ? "" : page.bench)
    }

    func open(_ name: String, list: Bool) async {
        text.normal()
        await flush()
        guard !Task.isCancelled else { return }
        if let section, let last {
            if changed { owed.append(Save(section: section, list: self.list, base: last, mine: page)) }
            spots[section] = text.line
            folds[section] = text.closed
            saveFolds()
        }
        pause?.cancel()
        (section, self.list, base, late) = (name, list, nil, nil)
        text.boxes = !list
        text.isEditable = false
        text.open("")
        await sync()
    }

    private func soon() {
        pause?.cancel()
        pause = Task { if (try? await Task.sleep(for: .seconds(1))) != nil { await sync() } }
    }

    func flush() async {
        for _ in 0..<100 where busy { try? await Task.sleep(for: .milliseconds(20)) }
        if changed { await sync() }
    }

    static func flushAll() async {
        await shared.flush()
        await Panes.shared.flush()
    }

    func sync() async {
        land()
        guard !busy, let section, !text.hasMarkedText() else { return }
        busy = true
        let was = last, sent = changed ? page : was ?? Pad.Page(), save = Save(section: section, list: list, base: was, mine: was.map { _ in sent })
        sending = sent
        do {
            var lost: String?
            while let old = owed.first {
                do { _ = try await write(old) } catch let gone as Pad.Gone { lost = gone.localizedDescription }
                owed.removeFirst()
            }
            let new = try await write(save)
            busy = false
            guard section == self.section else { return }
            late = (sent, new.page)
            error = lost
            Self.landed(new.state)
            land()
            if changed { soon() }
        } catch {
            busy = false
            self.error = error.localizedDescription
            if pane, view.window != nil { soon() }
        }
    }

    private func write(_ save: Save) async throws -> (page: Pad.Page, state: Box.State) {
        try await Task.detached { try Box.sync(save.section, list: save.list, base: save.base, mine: save.mine) }.value
    }

    private func land() {
        guard let (sent, raw) = late, let section else { return }
        let new = shown(raw), bench = !list && !pane && !raw.bench.isEmpty
        guard base == nil || new == sent && line == bench || text.mode == .normal && text.pendingKeys.isEmpty && !text.hasMarkedText() else { return }
        late = nil
        let was = base, old = (page: sent, line: line)
        base = new
        line = bench
        guard was != nil else {
            let body = Outline.whole(new, line: bench)
            text.open(body, closed: startFolds(section, body))
            text.isEditable = true
            text.go(spots[section] ?? text.lines.firstIndex { Outline.item($0)?.box == " " } ?? 0)
            return
        }
        let next = Outline.merge(old, mine: text.lines, theirs: (page: new, line: bench))
        if next != text.string { text.apply(next) }
    }

    private func finished(_ body: String) -> Set<String> {
        let lines = body.components(separatedBy: "\n")
        return Set(Outline.folds(lines).filter { f in lines[(f.head + 1)...f.last].allSatisfy { Outline.item($0)?.box == "x" } }.map(\.key))
    }

    private func foldKey(_ name: String) -> String { "folds.\(pane ? "board" : "page").\(name)" }

    private func startFolds(_ name: String, _ body: String) -> Set<String> {
        folds[name] ?? Set(UserDefaults.standard.stringArray(forKey: foldKey(name)) ?? []).union(pane ? finished(body) : [])
    }

    private func saveFolds() {
        guard let section, base != nil else { return }
        let kept = text.closed.intersection(Outline.folds(text.lines).map(\.key))
        UserDefaults.standard.set(Array(pane ? kept.subtracting(finished(text.string)) : kept), forKey: foldKey(section))
    }

    func closed(_ name: String, in body: String) -> Set<String> {
        base == nil ? startFolds(name, body) : text.closed
    }

    private func finish() {
        saveFolds()
        for old in owed { _ = try? Box.sync(old.section, list: old.list, base: old.base, mine: old.mine) }
        guard let section, let last, changed else { return }
        if let sending { _ = try? Box.sync(section, list: list, base: last, mine: sending) }
        _ = try? Box.sync(section, list: list, base: sending ?? last, mine: page)
    }

    private func move(to name: String, _ row: Int) {
        guard let section, let label = Outline.label(text.lines, row, section) else { return Rows.beep() }
        let benched = text.lines[..<row].contains(Outline.divider)
        Self.submit(benched ? Request.unbench(label, to: name) : Request.move(label, to: name))
    }

    func act(_ command: RowCommand) -> Bool {
        guard text.isEditable else { return false }
        switch command {
        case .tick: text.tick()
        case .sub: text.add(inside: true)
        case .delete: text.remove()
        case .bench: text.bench()
        case .top: text.toTop()
        case .send(let name): text.send(name, text.line)
        case .fold: text.foldHere()
        case .foldAll: text.foldAll(true)
        case .unfoldAll: text.foldAll(false)
        case .move(.earlier): text.move(-1)
        case .move(.later): text.move(1)
        case .move(.nest): text.nest()
        case .move(.promote): text.promote()
        default: return false
        }
        return true
    }
}

private final class FlatScroll: NSScrollView {
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    override func setFrameSize(_ size: NSSize) {
        let grew = size.height != frame.height && size.width == frame.width
        super.setFrameSize(size)
        guard grew else { return }
        contentView.scroll(to: .zero)
        DispatchQueue.main.async { [weak self] in (self?.documentView as? PadText)?.follow() }
    }
}
