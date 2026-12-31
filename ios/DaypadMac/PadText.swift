import Accessibility
import AppKit
import VimMode

final class PadText: VimTextView, NSLayoutManagerDelegate {
    var changed: () -> Void = {}
    var toggleBench: () -> Void = {}
    var send: (String, Int) -> Void = { _, _ in }
    var pane = false
    var home = ""
    var leave: ((Way) -> Bool)?
    var focusedNow: () -> Void = {}
    var claims: () -> Bool = { true }
    var resized: (CGFloat) -> Void = { _ in }
    var boxes = true
    var benchHidden = false { didSet { if benchHidden != oldValue { needsDisplay = true } } }
    private(set) var closed: Set<String> = []
    private(set) var lines: [String] = [""]
    private var folds: [Fold] = []
    private var shut: [ClosedRange<Int>] = []
    private var starts: [Int] = [0]
    private var veils: [NSRange] = []
    private var stale: [NSRange] = []
    private var dirty: NSRange?
    private var quiet = false
    private var loading = false
    private var meant = false
    private var steering = false
    private var repeating = false
    private var hover: Int?
    private var keys = VimKeys()
    private var mine = -1
    private var anchor = 0
    private var spot = 0
    private var goal: Int?
    private var steady = false
    private var again: () -> Void = { Rows.beep() }
    private var later: (() -> Void)?
    private var told = -1

    private static let clip: Set<String> = ["y", "d", "c", "x", "s", "D", "C"]
    private static let words: Set<String> = ["w", "W", "b", "B", "e", "E"]

    private static var mapped = false
    func start() {
        layoutManager?.delegate = self
        textContainer?.lineFragmentPadding = 0
        onEdit = { [unowned self] range, new in edited(range, new) }
    }

    private var spoken: String { lines.map(Outline.spoken).joined(separator: "\n") }
    private func spoken(_ range: NSRange) -> String {
        let text = spoken as NSString
        return text.substring(with: NSIntersectionRange(range, NSRange(location: 0, length: text.length)))
    }

    override func accessibilityValue() -> String? { spoken }
    override func setAccessibilityValue(_ value: Any?) {}
    override func accessibilityString(for range: NSRange) -> String? { spoken(range) }
    override func accessibilitySelectedText() -> String? { spoken(selectedRange()) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        guard let text = super.accessibilityAttributedString(for: range) else { return nil }
        let words = spoken(range) as NSString
        guard words.length == text.length else { return text }
        let out = NSMutableAttributedString()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { look, part, _ in
            out.append(NSAttributedString(string: words.substring(with: part), attributes: look))
        }
        return out
    }
    override func accessibilityLabel() -> String? { home.isEmpty ? "Tasks" : "\(home) \(boxes ? "tasks" : "items")" }
    override func accessibilityPlaceholderValue() -> String? { blank ? boxes ? "Add a task" : "Add an item" : nil }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard isEditable else { return super.accessibilityCustomActions() }
        func action(_ name: String, _ run: @escaping () -> Void) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { run(); return true }
        }
        let here = line
        var out: [NSAccessibilityCustomAction] = []
        if boxes, let box = Outline.item(lines[here])?.box {
            out.append(action(box == "x" ? "Untick" : "Tick") { [unowned self] in tick() })
        }
        if folds.contains(where: { $0.head == here }) {
            out.append(action("\(folded(here) == nil ? "Hide" : "Show") \(boxes ? "Subtasks" : "Details")") { [unowned self] in foldHere() })
        }
        if !pane, lines.contains(Outline.divider) {
            out.append(action("\(benchHidden ? "Show" : "Hide") Bench Tasks") { [unowned self] in toggleBench() })
        }
        return out
    }

    private func say(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        var words = AttributedString(text)
        words.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(words).post()
    }

    private func tell() {
        let here = line
        guard !quiet, focused, here != told else { return }
        told = here
        var parts: [String] = []
        if let indent = Outline.item(lines[here])?.indent, indent > 1 { parts.append("Level \(indent / 2 + 1)") }
        if lines[..<here].contains(Outline.divider) { parts.append("On the bench") }
        if folded(here) != nil, let fold = folds.first(where: { $0.head == here }), let count = Self.count(lines, fold, boxes: boxes) {
            parts.append(boxes ? "\(count.replacing("/", with: " of ")) subtasks done, hidden" : "\(count) \(count == "1" ? "detail" : "details"), hidden")
        }
        if !parts.isEmpty { say(parts.joined(separator: ", ")) }
    }

    func setVim(_ on: Bool) {
        guard on != hasVim else { return }
        defer { needsDisplay = true }
        guard on else {
            keys = VimKeys()
            detachVim()
            return insertionPointColor = Self.accent
        }
        attachVim(tabSize: 2, indentUnit: 2)
        setSelectedRange(selectedRange())
        guard !Self.mapped else { return }
        Self.mapped = true
        ex("imap jk <Esc>")
        ex("imap JK <Esc>")
    }

    var line: Int { row(selectedRange().location) }
    private var typing: Bool { !hasVim || isInserting }
    private var length: Int { (string as NSString).length }

    private func row(_ at: Int) -> Int {
        var lo = 0, hi = starts.count
        while hi - lo > 1 { let m = (lo + hi) / 2; if starts[m] <= at { lo = m } else { hi = m } }
        return lo
    }
    private func end(_ row: Int) -> Int { row + 1 < starts.count ? starts[row + 1] - 1 : length }
    private func lead(_ line: String) -> Int {
        Outline.item(line).map { min($0.indent + ($0.box == nil ? 2 : 6), line.utf16.count) } ?? 0
    }
    private func body(_ row: Int) -> Int { starts[row] + lead(lines[row]) }
    private func isLine(_ row: Int) -> Bool { lines[row] == Outline.divider }
    private func isEmpty(_ row: Int) -> Bool { Outline.item(lines[row]).map(\.text.isEmpty) ?? false }
    private func folded(_ row: Int) -> ClosedRange<Int>? { shut.first { $0.lowerBound == row } }
    private func shown(_ row: Int) -> Int { shut.first { $0.lowerBound < row && row <= $0.upperBound }?.lowerBound ?? row }
    private func above(_ row: Int) -> Int? { row > 0 ? shown(row - 1) : nil }
    private func below(_ row: Int) -> Int? {
        let next = (folded(row)?.upperBound ?? row) + 1
        return next < lines.count ? next : nil
    }

    private func parse() {
        lines = string.components(separatedBy: "\n")
        starts = []
        var at = 0
        for l in lines { starts.append(at); at += l.utf16.count + 1 }
        folds = Outline.folds(lines)
    }

    private func veil() {
        shut = Outline.hidden(folds, closed)
        let new = shut.map { NSRange(location: end($0.lowerBound), length: end($0.upperBound) - end($0.lowerBound)) }
        let was = Set(veils), now = Set(new)
        stale += veils.filter { !now.contains($0) } + new.filter { !was.contains($0) }
        veils = new
    }

    private func edited(_ range: NSRange, _ new: String) {
        let delta = (new as NSString).length - range.length, old = folds
        veils = veils.map { v in
            if v.location >= NSMaxRange(range) { return NSRange(location: v.location + delta, length: v.length) }
            if NSMaxRange(v) <= range.location { return v }
            return NSRange(location: v.location, length: max(0, v.length + delta))
        }
        parse()
        if old.count == folds.count, zip(old, folds).allSatisfy({ $0.head == $1.head && $0.last == $1.last }) {
            closed.formUnion(zip(old, folds).filter { closed.contains($0.0.key) }.map(\.1.key))
        }
        veil()
        let here = NSRange(location: range.location, length: min((new as NSString).length, length - range.location))
        dirty = dirty.map { NSUnionRange($0, here) } ?? here
        DispatchQueue.main.async { [weak self] in self?.settle() }
        if !loading { changed() }
    }

    private func refold() { veil(); settle() }

    func settle() {
        guard let lm = layoutManager, let storage = textStorage else { return }
        if let d = dirty {
            dirty = nil
            let r = (string as NSString).lineRange(for: NSIntersectionRange(d, NSRange(location: 0, length: length)))
            storage.beginEditing()
            var from = row(r.location)
            if pane, from > 0 { from = lines[..<from].lastIndex { !$0.hasPrefix(" ") } ?? 0 }
            for i in from...row(max(r.location, NSMaxRange(r) - 1)) { style(i, storage) }
            storage.endEditing()
            needsDisplay = true
        }
        if !stale.isEmpty {
            for s in stale {
                let r = NSIntersectionRange(s, NSRange(location: 0, length: storage.length))
                guard r.length > 0 else { continue }
                lm.invalidateGlyphs(forCharacterRange: r, changeInLength: 0, actualCharacterRange: nil)
                lm.invalidateLayout(forCharacterRange: (string as NSString).lineRange(for: r), actualCharacterRange: nil)
            }
            stale = []
            needsDisplay = true
        }
        measure()
    }

    private var tall: CGFloat = 0
    private var measuring = false
    private func measure() {
        guard pane, !measuring else { return }
        measuring = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            measuring = false
            guard isEditable, let lm = layoutManager, let tc = textContainer else { return }
            lm.ensureLayout(for: tc)
            let new = (max(lm.usedRect(for: tc).height, lm.defaultLineHeight(for: big)) + 2 * textContainerInset.height).rounded(.up)
            if new != tall { tall = new; resized(new) }
        }
    }

    var column: Int { max(0, selectedRange().location - body(line)) }
    var cursor: NSRect { convert(text(selectedRange().location), to: nil) }

    func enter(_ way: Way, y: CGFloat, column: Int) {
        let rows = sequence(first: 0) { self.below($0) }, at = convert(NSPoint(x: 0, y: y), from: nil).y
        switch way {
        case .down: go(0, column: column)
        case .up: go(shown(lines.count - 1), column: column)
        case .left, .right:
            func gap(_ row: Int) -> CGFloat { max(first(row).minY - at, at - last(row).maxY, 0) }
            go(rows.min { gap($0) < gap($1) } ?? 0)
        }
    }

    func follow() {
        guard pane, window?.firstResponder === self, let scroll = enclosingScrollView else { return }
        let caret = text(head)
        scroll.scrollToVisible(convert(caret.insetBy(dx: 0, dy: -caret.height), to: scroll))
    }

    func claim() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, claims() else { return }
            if !window.inSidebar, window.firstResponder !== FinderText.shared { window.makeFirstResponder(self) }
            scrollRangeToVisible(selectedRange())
            follow()
        }
    }

    func layoutManager(_ lm: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
        let from = characterIndexes[0], to = characterIndexes[range.length - 1]
        let over = veils.filter { $0.location <= to && NSMaxRange($0) > from }
        guard !over.isEmpty else { return 0 }
        var props = Array(UnsafeBufferPointer(start: properties, count: range.length))
        for i in 0..<range.length where over.contains(where: { NSLocationInRange(characterIndexes[i], $0) }) { props[i] = .controlCharacter }
        lm.setGlyphs(glyphs, properties: props, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    func layoutManager(_ lm: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt at: Int) -> NSLayoutManager.ControlCharacterAction {
        veils.contains { NSLocationInRange(at, $0) } ? .zeroAdvancement : action
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if steering, !quiet, ranges.count == 1, let r = ranges.first?.rangeValue, r.length == 0,
           let v = veils.first(where: { $0.location < r.location && r.location <= NSMaxRange($0) }) {
            let on = selectedRange().location == v.location && NSMaxRange(v) < length
            return setSelectedRanges([NSValue(range: NSRange(location: on ? NSMaxRange(v) + 1 : v.location, length: 0))], affinity: affinity, stillSelecting: stillSelecting)
        }
        if !quiet, ranges.count == 1, let r = ranges.first?.rangeValue {
            for x in [r.location, NSMaxRange(r)] {
                while let v = veils.first(where: { $0.location < x && x <= NSMaxRange($0) }),
                      let f = folds.first(where: { $0.head == row(v.location) && closed.contains($0.key) }) {
                    closed.remove(f.key)
                    refold()
                }
            }
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true
        tell()
    }

    func foldHere() {
        guard let f = folds.first(where: { $0.head == line }) ?? folds.last(where: { $0.head <= line && line <= $0.last }) else { return Rows.beep() }
        set([f], closed: !closed.contains(f.key))
    }
    private func fold(_ close: Bool) {
        guard let f = folds.last(where: { $0.head <= line && line <= $0.last && closed.contains($0.key) != close }) else { return Rows.beep() }
        set([f], closed: close)
    }
    func foldAll(_ close: Bool) { set(folds, closed: close) }
    private func set(_ list: [Fold], closed close: Bool) {
        for f in list { if close { closed.insert(f.key) } else { closed.remove(f.key) } }
        refold()
        if shown(line) != line { go(shown(line)) }
        if !list.isEmpty { say("\(boxes ? "Subtasks" : "Details") \(close ? "hidden" : "shown")") }
    }

    func go(_ row: Int, column: Int = 0) {
        goal = nil
        let row = max(0, min(row, lines.count - 1)), most = hasVim && !isInserting && end(row) > starts[row] ? end(row) - 1 : end(row)
        setSelectedRange(NSRange(location: min(body(row) + column, most), length: 0))
        scrollRangeToVisible(selectedRange())
    }

    private func snug(from was: Int, typing before: Bool = false) {
        guard selectedRange().length == 0, !hasMarkedText(), !lines.isEmpty else { return }
        let at = selectedRange().location, here = line
        if isLine(here) {
            let next = below(here), up = above(here)
            let to = at < was ? up ?? next : next ?? up
            if let to { return go(to, column: at < was && before && typing ? .max / 2 : 0) }
            return
        }
        guard at < body(here) else { return }
        if before, typing, at == was - 1, was == body(here), let up = above(here) {
            let to = isLine(up) ? above(up) ?? here : up
            return setSelectedRange(NSRange(location: to == here ? body(here) : end(to), length: 0))
        }
        let most = hasVim && !isInserting ? max(starts[here], end(here) - 1) : end(here)
        if at != min(body(here), most) { setSelectedRange(NSRange(location: min(body(here), most), length: 0)) }
    }

    private func quietly(_ body: () -> Void) { quiet = true; body(); quiet = false }

    private func tail(_ row: Int) -> Int { folded(row)?.upperBound ?? row }
    private func step(_ row: Int, _ n: Int) -> Int {
        func next(_ row: Int) -> Int? { n > 0 ? below(row) : above(row) }
        var at = row
        for _ in 0..<abs(n) {
            guard let to = next(at), let to = isLine(to) ? next(to) : to else { break }
            at = to
        }
        return at
    }

    private var head: Int {
        let r = selectedRange()
        guard mode.isVisual, r.length > 0 else { return r.location }
        if mode == .visualLine {
            let rows = span, at = row(anchor) == rows.lowerBound ? rows.upperBound : rows.lowerBound
            return row(spot) == at ? spot : body(at)
        }
        let last = (string as NSString).rangeOfComposedCharacterSequence(at: NSMaxRange(r) - 1)
        return NSLocationInRange(anchor, last) ? r.location : last.location
    }
    private func seat(_ at: Int) {
        guard mode.isVisual else { return setSelectedRange(NSRange(location: at, length: 0)) }
        let row = row(at)
        spot = at
        send("\(row + 1)G\(at - starts[row] + 1)|")
    }
    private func place(_ row: Int, column: Int = 0) {
        guard mode.isVisual else { return go(row, column: column) }
        seat(min(body(row) + column, max(starts[row], end(row) - 1)))
        scrollRangeToVisible(NSRange(location: head, length: 0))
    }
    private func glide(_ to: Int) {
        steady = true
        let at = head, here = row(at)
        guard to != here else { return }
        let column = goal ?? max(0, at - body(here))
        place(to, column: column)
        goal = column
    }
    private func page(_ part: CGFloat) {
        guard let board = enclosingScrollView?.enclosingScrollView ?? enclosingScrollView else { return }
        let here = row(head), from = first(here).midY, far = abs(part) * board.contentView.bounds.height, by = part > 0 ? 1 : -1
        var to = step(here, by)
        while case let next = step(to, by), next != to, abs(first(next).midY - from) <= far { to = next }
        glide(to)
        if !pane, !mode.isVisual { send("zz") }
    }
    private func hop(_ k: String, _ n: Int) {
        let back = k == "b" || k == "B"
        for _ in 0..<n {
            let was = head, here = row(was)
            quietly { send(k) }
            if head != was, row(head) == here, head >= body(here) { continue }
            let next = step(here, back ? -1 : 1)
            guard next != here else { return place(here, column: back ? 0 : .max / 2) }
            if k == "w" || k == "W" {
                place(next)
                continue
            }
            quietly {
                seat(back ? min(end(next) + 1, length) : body(next) - 1)
                send(k)
            }
            if row(head) != next || head < body(next) { place(next) }
        }
    }
    private func target(_ s: VimKeys.Stroke) -> Int {
        let here = row(head)
        switch s.key {
        case "j": return step(here, s.n ?? 1)
        case "k": return step(here, -(s.n ?? 1))
        default:
            if s.key == "gg" || s.n != nil { return step(0, (s.n ?? 1) - 1) }
            let last = shown(lines.count - 1)
            return isLine(last) ? above(last) ?? last : last
        }
    }

    private func replace(_ new: [String], caret: Int, column: Int) {
        if new.first == Outline.divider { return replace([""] + new, caret: caret + 1, column: column) }
        meant = true
        var a = 0, b = 0
        while a < min(lines.count, new.count), lines[a] == new[a] { a += 1 }
        while b < min(lines.count, new.count) - a, lines[lines.count - 1 - b] == new[new.count - 1 - b] { b += 1 }
        let to = lines.count - b, text = new[a..<(new.count - b)].joined(separator: "\n")
        let range: NSRange, with: String
        if a == to, a == new.count - b {
            return go(caret, column: column)
        } else if a == to {
            range = NSRange(location: a < lines.count ? starts[a] : length, length: 0)
            with = a < lines.count ? text + "\n" : "\n" + text
        } else if a < new.count - b {
            range = NSRange(location: starts[a], length: end(to - 1) - starts[a])
            with = text
        } else if b > 0 {
            range = NSRange(location: starts[a], length: starts[to] - starts[a])
            with = ""
        } else {
            let from = a > 0 ? end(a - 1) : 0
            range = NSRange(location: from, length: length - from)
            with = ""
        }
        quietly { replaceExternally(range, with: with) }
        settle()
        steering = false
        go(caret, column: column)
    }

    private func run(_ edit: Outline.Edit?, column: Int? = nil) {
        guard let edit else { return Rows.beep() }
        let column = column ?? self.column
        if mode.isVisual { normal() }
        var new = lines
        new.replaceSubrange(edit.rows, with: edit.lines)
        replace(new.isEmpty ? [""] : new, caret: edit.caret, column: column)
    }

    private func key(_ text: String, _ code: UInt16 = 200) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window?.windowNumber ?? 0, context: nil, characters: text,
                                       charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { return }
        super.keyDown(with: e)
    }
    private func send(_ keys: String) { for k in keys { key(String(k)) } }
    func normal() {
        keys = VimKeys()
        if hasVim, mode != .normal { key("\u{1b}", 53) }
    }

    private func insert(_ edit: Outline.Edit?) {
        guard let edit, let new = edit.lines.first, edit.lines.count == 1 else { return Rows.beep() }
        meant = true
        let at = edit.rows.lowerBound
        if edit.rows.isEmpty, let f = folds.last(where: { closed.contains($0.key) && $0.head < at && at <= $0.last + 1 }),
           Outline.item(new)?.indent ?? 0 > Outline.item(lines[f.head])?.indent ?? 0 { set([f], closed: false) }
        quietly {
            if hasVim, !isInserting {
                normal()
                if at == 0, edit.rows.isEmpty { send("ggO") } else { send("\(edit.rows.isEmpty ? at : at + 1)GA") }
            }
            if !edit.rows.isEmpty {
                insertText(new, replacementRange: NSRange(location: starts[at], length: end(at) - starts[at]))
            } else if at > 0 {
                let spot = NSRange(location: end(at - 1), length: 0)
                if selectedRange() != spot { setSelectedRange(spot) }
                insertText("\n" + new, replacementRange: spot)
            } else if hasVim {
                insertText(new, replacementRange: NSRange(location: starts[0], length: end(0)))
            } else {
                insertText(new + "\n", replacementRange: NSRange(location: 0, length: 0))
                setSelectedRange(NSRange(location: new.utf16.count, length: 0))
            }
        }
        settle()
        scrollRangeToVisible(selectedRange())
    }
    private var blank: Bool { lines[0].isEmpty && (lines.count == 1 || isLine(1)) }
    private var starting: Bool { blank && line == 0 }
    private var bare: Bool { lines[line].isEmpty }
    private var fresh: String { boxes ? "- [ ] " : "- " }

    func add(inside: Bool = false, at row: Int? = nil) {
        if isInserting { normal() }
        if mode.isVisual { normal() }
        let row = row ?? line
        if starting, !inside { return insert(.init(rows: 0..<1, lines: [fresh], caret: 0)) }
        if isLine(0), !inside { return insert(.init(rows: 0..<0, lines: [fresh], caret: 0)) }
        insert(Outline.below(lines, row, inside: inside, boxes: boxes))
    }
    private func above() {
        let here = line
        if starting { return add() }
        insert(.init(rows: here..<here, lines: [String(repeating: " ", count: Outline.item(lines[here])?.indent ?? 0) + fresh], caret: here))
    }

    private var span: ClosedRange<Int> {
        let r = selectedRange(), from = row(r.location)
        return from...max(from, row(max(r.location, NSMaxRange(r) - 1)))
    }
    private func each(_ change: ([String], Int) -> (Outline.Edit?, Int)) {
        let rows = span
        var new = lines, i = rows.lowerBound, to = rows.upperBound, any = false
        while i <= to, i < new.count {
            let (edit, next) = change(new, i)
            if let edit {
                any = true
                new.replaceSubrange(edit.rows, with: edit.lines)
                to += edit.lines.count - edit.rows.count
            }
            i = next
        }
        guard any else { return Rows.beep() }
        let column = selectedRange().length == 0 ? max(0, selectedRange().location - body(line)) : 0
        if mode.isVisual { normal() }
        replace(new.isEmpty ? [""] : new, caret: rows.lowerBound, column: column)
    }
    func tick() {
        guard boxes else { return Rows.beep() }
        let was = lines
        each { lines, i in
            let open = Outline.item(lines[i])?.box == " "
            return (Outline.tick(lines, i), open ? Outline.block(lines, i).upperBound : i + 1)
        }
        if lines != was { say(Outline.spoken(lines[line]).trimmingCharacters(in: .whitespaces)) }
    }
    func remove() {
        each { lines, i in lines[i] == Outline.divider ? (nil, i + 1) : (Outline.remove(lines, i), i) }
    }
    func nest() { run(Outline.nest(lines, line)) }
    func promote() { run(Outline.promote(lines, line)) }
    func move(_ by: Int) { run(Outline.move(lines, line, by: by)) }
    func toTop() { run(Outline.top(lines, line)) }
    func bench() { boxes ? run(Outline.bench(lines, line)) : Rows.beep() }
    private func join(_ row: Int, gap: String = "") {
        guard lines.indices.contains(row) else { return Rows.beep() }
        if let f = folds.last(where: { $0.head < row && row <= $0.last && closed.contains($0.key) }) { set([f], closed: false) }
        let column = lines[row - 1].utf16.count - lead(lines[row - 1])
        guard var edit = Outline.join(lines, row) else { return Rows.beep() }
        let text = lines[row].dropFirst(lead(lines[row]))
        if !gap.isEmpty, !text.isEmpty, column > 0, let at = edit.lines.indices.first {
            var joined = edit.lines
            joined[at] = lines[row - 1] + gap + text
            edit = .init(rows: edit.rows, lines: joined, caret: edit.caret)
        }
        run(edit, column: column)
    }

    private func whole(_ r: NSRange) -> NSRange {
        let ra = row(r.location), rb = row(NSMaxRange(r))
        var a = r.location, b = NSMaxRange(r)
        if a == starts[ra], b == starts[rb], rb > ra { return r }
        if benchHidden, isLine(rb), ra < rb { b = min(b, end(rb - 1)) }
        a = isLine(ra) ? starts[ra] : max(a, body(ra))
        if row(b) < rb { return NSRange(location: a, length: max(0, b - a)) }
        if isLine(rb) { b = b == starts[rb] && rb > ra ? b - 1 : end(rb) } else { b = max(b, body(rb)) }
        return NSRange(location: a, length: max(0, b - a))
    }
    private func trim() {
        guard typing, selectedRanges.count == 1, selectedRange().length > 0 else { return }
        let r = whole(selectedRange())
        if r != selectedRange() { setSelectedRange(r) }
    }
    private var plainCaret: Bool { typing && selectedRange().length == 0 && !hasMarkedText() }

    override func insertNewline(_ sender: Any?) {
        guard typing else { return super.insertNewline(sender) }
        trim()
        let here = line, at = selectedRange()
        if starting { return insert(.init(rows: 0..<1, lines: [fresh], caret: 0)) }
        guard at.length == 0 else { return insertText("\n" + fresh, replacementRange: at) }
        guard let b = Outline.item(lines[here]) else {
            return at.location == end(here) ? insert(Outline.below(lines, here, inside: false, boxes: boxes)) : insertText("\n", replacementRange: at)
        }
        if b.text.isEmpty {
            if b.indent > 0 { return promote() }
            meant = true
            insertText("", replacementRange: NSRange(location: starts[here], length: end(here) - starts[here]))
        } else if at.location == end(here) {
            insert(Outline.below(lines, here, inside: false, boxes: boxes))
        } else {
            let gap = (string as NSString).substring(from: at.location).prefix { $0 == " " }.count
            insertText("\n" + String(repeating: " ", count: b.indent) + fresh, replacementRange: NSRange(location: at.location, length: gap))
        }
    }
    override func insertTab(_ sender: Any?) { nest() }
    override func moveDown(_ sender: Any?) {
        if edge(last(shown(lines.count - 1))), leave?(.down) == true { return }
        super.moveDown(sender)
    }
    override func moveUp(_ sender: Any?) {
        if edge(first(0)), leave?(.up) == true { return }
        super.moveUp(sender)
    }
    private func edge(_ rect: NSRect) -> Bool {
        !repeating && !hasVim && plainCaret && abs(text(selectedRange().location).midY - rect.midY) < rect.height / 2
    }
    override func insertBacktab(_ sender: Any?) { promote() }

    private func back(_ otherwise: () -> Void) {
        trim()
        let here = line
        guard plainCaret, selectedRange().location <= body(here) else { return otherwise() }
        if here == 0, Outline.item(lines[0]) != nil, isEmpty(0) {
            meant = true
            return insertText("", replacementRange: NSRange(location: 0, length: end(0)))
        }
        if here > 0, isLine(here - 1), isEmpty(here) { return run(Outline.remove(lines, here)) }
        here > 0 ? join(here) : Rows.beep()
    }
    override func deleteBackward(_ sender: Any?) { back { super.deleteBackward(sender) } }
    override func deleteWordBackward(_ sender: Any?) { back { super.deleteWordBackward(sender) } }
    override func deleteToBeginningOfLine(_ sender: Any?) {
        back {
            guard plainCaret else { return super.deleteToBeginningOfLine(sender) }
            insertText("", replacementRange: NSRange(location: body(line), length: selectedRange().location - body(line)))
        }
    }
    private func ahead(_ otherwise: () -> Void) {
        trim()
        let here = line
        guard plainCaret, selectedRange().location == end(here) else { return otherwise() }
        join(here + 1)
    }
    override func deleteForward(_ sender: Any?) { ahead { super.deleteForward(sender) } }
    override func deleteWordForward(_ sender: Any?) { ahead { super.deleteWordForward(sender) } }
    override func deleteToEndOfParagraph(_ sender: Any?) { ahead { super.deleteToEndOfParagraph(sender) } }
    override func cut(_ sender: Any?) { trim(); super.cut(sender) }
    override func delete(_ sender: Any?) { trim(); super.delete(sender) }

    override func paste(_ sender: Any?) {
        guard let text = Self.pasteboard.string(forType: .string), !text.isEmpty else { return Rows.beep() }
        trim()
        let part = text.trimmingCharacters(in: .newlines)
        if part.contains("\n") || text.hasSuffix("\n") {
            if selectedRange().length > 0 { insertText("", replacementRange: selectedRange()) }
            return put(rows: part, after: true)
        }
        let b = Outline.item(part)
        insertText((bare ? fresh : "") + (b.map { String($0.text) } ?? part), replacementRange: selectedRange())
    }
    private func put(rows text: String, after: Bool) {
        let here = line, new = Outline.pasted(text, indent: Outline.item(lines[here])?.indent ?? 0, boxes: boxes)
        guard !new.isEmpty else { return Rows.beep() }
        let empty = isEmpty(here) || lines[here].isEmpty
        let at = empty || !after ? here : Outline.block(lines, here).upperBound
        run(.init(rows: at..<(empty ? at + 1 : at), lines: new, caret: typing ? at + new.count - 1 : at), column: typing ? .max / 2 : 0)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        guard typing, replacementRange.location == NSNotFound, !hasMarkedText() else { return super.insertText(string, replacementRange: replacementRange) }
        trim()
        if selectedRange().length == 0 {
            snug(from: .max)
            let here = line
            if bare, text != "-" {
                meant = true
                return super.insertText(fresh + text, replacementRange: selectedRange())
            }
            if text == " ", boxes, lines[here] == "-", selectedRange().location == end(here) {
                return super.insertText(fresh, replacementRange: NSRange(location: starts[here], length: 1))
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }
    override func setMarkedText(_ string: Any, selectedRange range: NSRange, replacementRange: NSRange) {
        if typing, !hasMarkedText(), bare, replacementRange.location == NSNotFound {
            meant = true
            super.insertText(fresh, replacementRange: selectedRange())
        }
        super.setMarkedText(string, selectedRange: range, replacementRange: replacementRange)
    }

    private static let names: [UInt16: String] = [
        53: "esc", 125: "down", 126: "up", 123: "left", 124: "right", 115: "home", 119: "end", 116: "pageup", 121: "pagedown",
        36: "return", 76: "return", 48: "tab", 51: "delete", 117: "forward",
    ]
    private func name(_ e: NSEvent) -> String {
        if e.keyCode == 48, e.modifierFlags.contains(.shift) { return "backtab" }
        if let name = Self.names[e.keyCode] { return name }
        guard !(114...126).contains(e.keyCode) else { return "" }
        return (e.modifierFlags.contains(.control) ? "^" : "") + (e.charactersIgnoringModifiers ?? "")
    }

    override func keyDown(with e: NSEvent) {
        repeating = e.isARepeat
        let clip = Self.pasteboard.changeCount, at = selectedRange().location, here = line, was = lines, before = typing, selecting = mode.isVisual
        if selecting { spot = head }
        meant = false
        steady = false
        later = nil
        steering = before
        press(e)
        steering = false
        if mode.isVisual, !selecting { (anchor, spot) = (at, at) }
        if !steady { goal = nil }
        if let later, isInserting || lines != was { again = later }
        if Self.pasteboard.changeCount != clip { mine = Self.pasteboard.changeCount }
        let undoing = ["u", "^r"].contains(name(e)) && !typing
        if !meant {
            if !undoing { mend(here, was, across: selecting) } else if was.count == lines.count, broken(line, was) { super.keyDown(with: e) }
        }
        if isLine(0), !undoing { quietly { replaceExternally(NSRange(location: 0, length: 0), with: "\n") } }
        settle()
        snug(from: at, typing: before)
        follow()
    }

    private func broken(_ row: Int, _ was: [String]) -> Bool {
        guard was[row] != lines[row], let old = Outline.item(was[row]) else { return false }
        let now = Outline.item(lines[row])
        return now == nil || old.box != nil && now?.box == nil || lines[row].utf16.count < lead(was[row]) && now?.indent == old.indent
    }

    private func mend(_ row: Int, _ was: [String], across: Bool) {
        guard was.count == lines.count || across && row < lines.count, broken(row, was) else { return }
        let caret = selectedRange().location
        guard (starts[row]...end(row)).contains(caret) else { return }
        let head = String(was[row].prefix(lead(was[row]))), from = max(caret, starts[row] + head.commonPrefix(with: lines[row], options: .literal).utf16.count)
        quietly { replaceExternally(NSRange(location: starts[row], length: from - starts[row]), with: head) }
        go(row)
    }

    private func press(_ e: NSEvent) {
        let k = name(e), ours = hasVim && !hasMarkedText() && !e.modifierFlags.contains(.command)
        if ours, isInserting {
            switch k {
            case "^t": return nest()
            case "^d": return promote()
            case "^o", "^r": return Rows.beep()
            default: break
            }
        }
        guard ours, !isInserting else { return super.keyDown(with: e) }
        switch keys.press(k, mode == .visualLine ? .lines : mode.isVisual ? .visual : .normal) {
        case .wait: steady = true
        case .beep: Rows.beep()
        case .run(let stroke): perform(stroke, e)
        }
    }

    private func perform(_ s: VimKeys.Stroke, _ e: NSEvent? = nil) {
        guard s.op.isEmpty else { return operate(s) }
        let n = s.n ?? 1, here = row(head), visual = mode.isVisual
        switch s.key {
        case "j", "k": glide(target(s))
        case "gg", "G": place(target(s))
        case "return":
            let to = step(here, n)
            if to != here { place(to) }
        case "^d": page(0.5)
        case "^u": page(-0.5)
        case "pagedown": page(1)
        case "pageup": page(-1)
        case "w", "W", "b", "B", "e", "E": hop(s.key, n)
        case "0", "^": place(here)
        case "$":
            place(here, column: .max / 2)
            (goal, steady) = (.max / 2, true)
        case "space": tick()
        case "tab": nest()
        case "backtab": promote()
        case "zo": fold(false)
        case "zc": fold(true)
        case "zR": foldAll(false)
        case "^n", "gt": Rows.shared.send(.next)
        case "^b", "gT": Rows.shared.send(.previous)
        case "^p": Rows.shared.send(.find)
        case "?": Rows.shared.send(.keys)
        case "^h": if leave?(.left) != true { Rows.shared.send(.enterSidebar) }
        case "^l": if leave?(.right) != true { Rows.beep() }
        case "^j": if leave?(.down) != true { Rows.beep() }
        case "^k": if leave?(.up) != true { Rows.beep() }
        case "o", "O":
            s.key == "o" ? add() : above()
            later = { Rows.beep() }
        case "J":
            join(here + 1, gap: " ")
            later = { [unowned self] in perform(s) }
        case "I":
            go(here)
            pass(.init(key: "i", n: s.n))
            later = { [unowned self] in go(line); send(".") }
        case "S": operate(.init(op: "c", key: "line"))
        case "Y": operate(.init(op: "y", key: "line", n: s.n))
        case "p", "P": mode == .visualLine ? swap() : put(s.key, n, visual)
        case ".":
            for _ in 0..<n {
                let was = lines, row = line
                again()
                if lines == was { break }
                if !meant, !isInserting { mend(row, was, across: false) }
            }
            later = nil
        case "d", "c", "y", "x", "s":
            if mode == .visualLine {
                sweep(s.key == "x" ? "d" : s.key == "s" ? "c" : s.key)
            } else if visual, s.key != "y", span.contains(where: isLine) {
                Rows.beep()
            } else {
                pass(s, e)
            }
        case ">", "<": sweep(s.key)
        case "~" where visual, "u" where visual, "U", "gu", "gU":
            let o = s.key == "u" ? "gu" : s.key == "U" ? "gU" : s.key
            if mode == .visualLine { return sweep(o) }
            recase(selectedRange(), o)
            later = { Rows.beep() }
        default:
            guard visual, "ia".contains(s.key.prefix(1)) else { return pass(s, e) }
            guard fits(s) else { return Rows.beep() }
            let ahead = head >= anchor
            pass(s, e)
            if ahead { anchor = selectedRange().location }
        }
    }

    private func pass(_ s: VimKeys.Stroke, _ e: NSEvent? = nil) {
        let o = s.op.isEmpty ? s.key : s.op, n = ["$", "D", "C"].contains(s.key) ? nil : s.n
        if mode.isVisual {
            later = span.count > 1 ? { Rows.beep() } : { [unowned self] in send(".") }
        } else if ["i", "a", "A", "s", "C", "c"].contains(o) {
            later = { [unowned self] in s.op.isEmpty || fits(s) ? send(".") : Rows.beep() }
        } else if !["u", "^r"].contains(o) {
            later = { [unowned self] in perform(s) }
        }
        send((Self.clip.contains(o) ? "\"+" : "") + s.op + (n.map(String.init) ?? ""))
        if s.key == "esc" {
            key("\u{1b}", 53)
        } else if let e, s.key == "^r" || s.op.isEmpty && s.key.count == 1 && e.characters == s.key {
            super.keyDown(with: e)
        } else {
            send(s.key)
        }
    }

    private func fits(_ s: VimKeys.Stroke) -> Bool {
        var at = head
        let here = row(at), n = s.n ?? 1
        if Self.words.contains(s.key) {
            var ok = true
            quietly {
                for _ in 0..<n where ok {
                    let was = head
                    send(s.key)
                    ok = head != was && row(head) == here && head >= body(here)
                }
                setSelectedRange(NSRange(location: at, length: 0))
            }
            return ok
        }
        guard s.key.count == 2, "ia".contains(s.key.prefix(1)), let kind = s.key.last else { return true }
        if kind == "w" || kind == "W", mode.isVisual, at > selectedRange().location { at += 1 }
        guard at >= body(here), at < end(here) else { return false }
        let text = (string as NSString).substring(with: NSRange(location: body(here), length: end(here) - body(here))), i = at - body(here)
        if kind == "w" || kind == "W" {
            var runs: [(kind: Int, word: Bool)] = []
            for c in (text as NSString).substring(from: i) {
                let word = c.isLetter || c.isNumber || c == "_", kind = c.isWhitespace ? 0 : word || kind == "W" ? 1 : 2
                if runs.last?.kind == kind { runs[runs.count - 1].word = runs[runs.count - 1].word || word } else { runs.append((kind, word)) }
            }
            return n <= runs.filter { $0.kind == 0 ? s.key.hasPrefix("i") : kind == "w" || $0.word }.count
        }
        guard let pair = ["()b", "{}B", "[]", "<>"].first(where: { $0.contains(kind) }).map({ Array($0.utf16) }) else {
            return text.filter { $0 == kind }.count > 1
        }
        let units = Array(text.utf16)
        func finds(_ want: UInt16, _ other: UInt16, _ path: some Sequence<Int>) -> Bool {
            var depth = 0
            for j in path {
                if units[j] == want {
                    if depth == 0 { return true }
                    depth -= 1
                } else if units[j] == other, j != i {
                    depth += 1
                }
            }
            return false
        }
        return finds(pair[0], pair[1], (0...i).reversed()) && finds(pair[1], pair[0], i..<units.count)
    }

    private func clear() {
        let here = line
        guard Outline.item(lines[here]) != nil else { return send("\"+cc") }
        if isEmpty(here) { return send("A") }
        go(here)
        send("\"+C")
    }

    private func operate(_ s: VimKeys.Stroke) {
        let o = s.op, here = line, copy = Self.clip.contains(o) ? "\"+" : "", across = ["j", "k", "G", "gg"].contains(s.key)
        later = { [unowned self] in perform(s) }
        if o == ">" || o == "<", !across { return o == ">" ? nest() : promote() }
        if s.key == "line" {
            guard o == "c" else { return act(o, here...tail(step(here, (s.n ?? 1) - 1))) }
            later = { [unowned self] in go(line); send(".") }
            return clear()
        }
        if across {
            let to = target(s)
            guard to != here || s.key == "G" || s.key == "gg" else { return Rows.beep() }
            if o == "c" { later = { Rows.beep() } }
            return act(o, min(here, to)...tail(max(here, to)))
        }
        if o == "c" { later = { [unowned self] in send(".") } }
        if isEmpty(here) { return o == "c" ? send("A") : Rows.beep() }
        let back = selectedRange().location - body(here), fit = fits(s)
        if ["0", "^", "h"].contains(s.key) || ["b", "B"].contains(s.key) && !fit {
            guard back > 0 else { return Rows.beep() }
            return send(copy + o + "\(s.key == "h" ? min(s.n ?? 1, back) : back)h")
        }
        if fit { pass(s) } else if Self.words.contains(s.key) { send(copy + o + "$") } else { Rows.beep() }
    }

    private func act(_ o: String, _ rows: ClosedRange<Int>) {
        var rows = rows
        if let cut = lines.firstIndex(of: Outline.divider), rows.contains(cut) {
            guard line != cut else { return Rows.beep() }
            rows = line < cut ? rows.lowerBound...(cut - 1) : (cut + 1)...rows.upperBound
        }
        if ["gu", "gU", "~"].contains(o) {
            return recase(NSRange(location: starts[rows.lowerBound], length: end(rows.upperBound) - starts[rows.lowerBound]), o)
        }
        guard o != "d" || !chop(rows) else { return }
        meant = true
        let fresh = String(repeating: " ", count: Outline.item(lines[rows.lowerBound])?.indent ?? 0) + fresh
        quietly {
            let far = mode.isVisual || line != rows.lowerBound
            if mode.isVisual { normal() }
            send((far ? "\(rows.lowerBound + 1)G" : "") + (Self.clip.contains(o) ? "\"+" : "") + (rows.count > 1 ? "\(rows.count)" : "") + o + o)
            if o == "c" { super.insertText(fresh, replacementRange: NSRange(location: starts[line], length: end(line) - starts[line])) }
        }
    }
    private func sweep(_ o: String) {
        let rows = span
        guard o == "y" || !rows.contains(where: isLine) else { return Rows.beep() }
        let count = sequence(first: rows.lowerBound) { self.below($0) }.prefix { $0 <= rows.upperBound }.count
        act(o, rows.lowerBound...tail(rows.upperBound))
        later = o == "c" ? { Rows.beep() } : { [unowned self] in act(o, line...tail(step(line, count - 1))) }
    }
    private func recase(_ range: NSRange, _ o: String) {
        let from = row(range.location), to = row(max(range.location, NSMaxRange(range) - 1)), column = max(0, range.location - body(from))
        var new = lines
        for i in from...to where !isLine(i) {
            let a = max(range.location, body(i)), b = min(NSMaxRange(range), end(i))
            guard a < b else { continue }
            let part = NSRange(location: a - starts[i], length: b - a), text = new[i] as NSString, old = text.substring(with: part)
            let swapped = o == "gu" ? old.lowercased() : o == "gU" ? old.uppercased() : old.map { $0.isUppercase ? $0.lowercased() : $0.uppercased() }.joined()
            new[i] = text.replacingCharacters(in: part, with: swapped)
        }
        if mode.isVisual { normal() }
        replace(new, caret: from, column: column)
    }
    private func chop(_ rows: ClosedRange<Int>) -> Bool {
        let next = rows.upperBound + 1, last = next == lines.count
        guard last || rows.lowerBound == 0 && isLine(next) else { return false }
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(lines[rows].joined(separator: "\n") + "\n", forType: .string)
        run(.init(rows: rows.lowerBound..<next, lines: [], caret: last ? above(rows.lowerBound) ?? 0 : rows.lowerBound))
        return true
    }
    private func swap() {
        let rows = span, text = Self.pasteboard.string(forType: .string) ?? ""
        let new = Outline.pasted(text, indent: Outline.item(lines[rows.lowerBound])?.indent ?? 0, boxes: boxes)
        guard !new.isEmpty, !rows.contains(where: isLine) else { return Rows.beep() }
        run(.init(rows: rows.lowerBound..<(tail(rows.upperBound) + 1), lines: new, caret: rows.lowerBound), column: 0)
        later = { Rows.beep() }
    }
    private func put(_ k: String, _ n: Int, _ visual: Bool) {
        let text = Self.pasteboard.string(forType: .string) ?? "", here = line
        guard !text.isEmpty, !visual || !span.contains(where: isLine) else { return Rows.beep() }
        later = visual ? { Rows.beep() } : { [unowned self] in put(k, n, false) }
        let whole = text.hasSuffix("\n") || text.contains("\n") && Self.pasteboard.changeCount != mine
        if !visual, whole { return put(rows: text.trimmingCharacters(in: .newlines), after: k == "p") }
        if !visual, bare || isEmpty(here) {
            meant = true
            return insertText((bare ? fresh : "") + text, replacementRange: NSRange(location: end(here), length: 0))
        }
        send("\"+\(n)\(k)")
    }

    private var big = Theme.native(.body), small = Theme.native(.subheadline), tiny = Theme.native(.footnote)
    private static let hair = NSFont.systemFont(ofSize: 0.1)
    private static let fg = NSColor(Theme.fg), muted = NSColor(Theme.muted)
    private static let accent = NSColor(Theme.accent)
    var tint = NSColor(Theme.accent)
    private var pad: CGFloat { 3 * Theme.scale }

    func restyle() {
        (big, small, tiny) = (Theme.native(.body), Theme.native(.subheadline), Theme.native(.footnote))
        blockCursorColor = NSColor(pane ? Theme.surface : Theme.bg)
        backgroundColor = pane ? .clear : blockCursorColor
        insertionPointColor = hasVim && !isInserting ? .clear : Self.accent
        typingAttributes = [.font: big, .foregroundColor: Self.fg, .paragraphStyle: paragraph((boxes ? 28 : 16) * Theme.scale, before: 0)]
        dirty = NSRange(location: 0, length: length)
        fit()
        settle()
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        fit()
    }
    private func fit() {
        let inset = pane ? NSSize(width: 2 * Theme.scale, height: 2 * Theme.scale)
            : NSSize(width: max(0, (frame.width - 680 * Theme.scale) / 2) + 16, height: Theme.titleGap + pad)
        if textContainerInset != inset { textContainerInset = inset }
        measure()
    }

    private func width(_ font: NSFont) -> CGFloat { (" " as NSString).size(withAttributes: [.font: font]).width }
    private func paragraph(_ x: CGFloat, before: CGFloat, first: CGFloat? = nil, tail: CGFloat = 0) -> NSParagraphStyle {
        let para = NSMutableParagraphStyle()
        (para.headIndent, para.firstLineHeadIndent, para.tailIndent) = (x, first ?? x, -tail)
        para.paragraphSpacingBefore = before
        return para
    }

    private func style(_ row: Int, _ storage: NSTextStorage) {
        let text = lines[row], range = NSRange(location: starts[row], length: min(text.utf16.count + 1, storage.length - starts[row]))
        guard range.length > 0 else { return }
        let b = Outline.item(text), indent = b?.indent ?? 0, scale = Theme.scale
        let font = b != nil && indent == 0 ? big : small, lead = lead(text)
        let before = (indent > 0 ? 3 : 6) * scale, x = CGFloat(indent / 2) * 24 * scale + (boxes ? 28 : 16) * scale
        storage.setAttributes([.font: font, .foregroundColor: b == nil ? Self.muted : Self.fg], range: range)
        if text == Outline.divider {
            storage.addAttributes([.foregroundColor: NSColor.clear, .font: tiny, .paragraphStyle: paragraph(0, before: before)], range: range)
        } else if b == nil {
            storage.addAttribute(.paragraphStyle, value: paragraph(x, before: before, tail: 36 * scale), range: range)
        } else {
            storage.addAttributes([.foregroundColor: NSColor.clear, .font: Self.hair], range: NSRange(location: range.location, length: max(0, lead - 1)))
            if b?.box == "x", text.utf16.count > lead {
                storage.addAttributes([.foregroundColor: Self.muted, .strikethroughStyle: 1, .strikethroughColor: Self.muted],
                                      range: NSRange(location: range.location + lead, length: text.utf16.count - lead))
            }
            let tail = pane ? Self.tail(folds.first { $0.head == row }.flatMap { Self.count(lines, $0) }) : 90 * scale
            storage.addAttribute(.paragraphStyle, value: paragraph(x, before: before, first: x - width(font), tail: tail), range: range)
        }
    }

    private func text(_ at: Int) -> NSRect {
        guard let lm = layoutManager, let tc = textContainer else { return .zero }
        let o = textContainerOrigin
        guard length > 0, at < length || lm.extraLineFragmentTextContainer == nil else {
            let font = length == 0 ? big : small
            let r = lm.extraLineFragmentRect, h = lm.defaultLineHeight(for: font)
            let top = length == 0 ? 0 : max(0, r.height - h)
            return NSRect(x: o.x + (boxes ? 28 : 16) * Theme.scale, y: o.y + r.minY + top, width: width(font), height: h)
        }
        let c = min(at, length - 1), glyph = lm.glyphIndexForCharacter(at: c)
        let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), spot = lm.location(forGlyphAt: glyph)
        let box = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc)
        var font = textStorage?.attribute(.font, at: c, effectiveRange: nil) as? NSFont ?? big
        if font.pointSize < 1 { font = big }
        let bare = at >= length || (string as NSString).character(at: c) == 10 || box.width < 1
        return NSRect(x: o.x + (at >= length ? box.maxX : box.minX), y: o.y + line.minY + spot.y - font.ascender,
                      width: bare ? width(font) : box.width, height: font.ascender - font.descender)
    }
    private func first(_ row: Int) -> NSRect { text(min(max(starts[row], body(row) - 1), max(0, length))) }
    private func last(_ row: Int) -> NSRect { end(row) > starts[row] ? text(end(row) - 1) : text(starts[row]) }

    private var strip: NSRect {
        bounds.insetBy(dx: textContainerInset.width, dy: 0)
    }
    private func dot(_ row: Int) -> NSRect {
        let r = first(row), s = 22 * Theme.scale, x = textContainerOrigin.x + CGFloat((Outline.item(lines[row])?.indent ?? 0) / 2) * 24 * Theme.scale
        return NSRect(x: x - 2 * Theme.scale, y: r.midY - s / 2, width: s, height: s)
    }
    private func plus(_ row: Int) -> NSRect {
        let r = first(row), s = 22 * Theme.scale
        return NSRect(x: strip.maxX - s, y: r.midY - s / 2, width: s, height: s)
    }
    private func offers(_ row: Int) -> Bool { tally(row).map { !$0.rect.intersects(plus(row)) } ?? true }
    static func count(_ lines: [String], _ fold: Fold, boxes: Bool = true) -> String? {
        let kids = lines[(fold.head + 1)...fold.last].compactMap { Outline.item($0) }
        guard !kids.isEmpty else { return nil }
        return boxes ? "\(kids.filter { $0.box == "x" }.count)/\(kids.count)" : "\(kids.count)"
    }
    static func tail(_ count: String?) -> CGFloat {
        let room = count.map { ($0 as NSString).size(withAttributes: [.font: Theme.native(.footnote)]).width + 12 + 18 * Theme.scale } ?? 0
        return max(28 * Theme.scale, room.rounded(.up))
    }
    private func tally(_ row: Int) -> (text: NSAttributedString, rect: NSRect)? {
        guard let f = folds.first(where: { $0.head == row }), let words = Self.count(lines, f, boxes: boxes) else { return nil }
        let text = NSAttributedString(string: words, attributes: [.font: tiny, .foregroundColor: Self.muted]), s = text.size(), r = last(row)
        return (text, NSRect(x: r.maxX + 12, y: r.midY - s.height / 2, width: s.width + 18 * Theme.scale, height: s.height))
    }

    private func symbol(_ name: String, _ points: CGFloat, _ colors: [NSColor], in rect: NSRect) {
        let look = NSImage.SymbolConfiguration(pointSize: points, weight: .regular).applying(.init(paletteColors: colors))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
        let s = image.size
        image.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private var focused: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    private func rows(in rect: NSRect) -> ClosedRange<Int> {
        guard length > 0, let lm = layoutManager, let tc = textContainer else { return 0...0 }
        lm.ensureLayout(for: tc)
        let area = rect.insetBy(dx: 0, dy: -32 * Theme.scale).offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let seen = lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRect: area, in: tc), actualGlyphRange: nil)
        let last = row(NSMaxRange(seen)), start = row(seen.location)
        let from = lines[...start].lastIndex { !$0.hasPrefix(" ") } ?? 0
        return from...max(from, last)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        let scale = Theme.scale, seen = rows(in: rect)
        if hasVim, !isInserting, selectedRange().length == 0, focused {
            Self.accent.withAlphaComponent(0.5).setFill()
            text(selectedRange().location).fill(using: .sourceOver)
        }
        var next: Int? = seen.lowerBound
        while let i = next, i <= seen.upperBound {
            next = below(i)
            draw(i, first(i))
        }
        guard isEditable else { return }
        let here = line
        if blank {
            if pane, boxes { symbol("circle.dashed", 16 * scale, [Self.muted.withAlphaComponent(0.6)], in: dot(0)) }
            let hint = pane || !typing ? (boxes ? "Add a task" : "Add an item")
                : boxes ? "Type a task and press Return for the next one." : "Type an item and press Return for the next one."
            let spot = NSPoint(x: textContainerOrigin.x + (boxes ? 28 : 16) * scale, y: first(0).minY)
            (hint as NSString).draw(at: spot, withAttributes: [.font: length == 0 ? big : small, .foregroundColor: Self.muted])
            return
        }
        guard focused || lines.count == 1, isEmpty(here) else { return }
        let nests = Outline.nest(lines, here) != nil
        let hint = boxes ? nests ? "New task. Tab makes it a subtask" : "New task" : nests ? "New item. Tab makes it a detail" : "New item"
        let r = first(here)
        (hint as NSString).draw(at: NSPoint(x: r.maxX + 2, y: r.minY), withAttributes: [.font: small, .foregroundColor: Self.muted])
    }

    private func draw(_ i: Int, _ r: NSRect) {
        let scale = Theme.scale
        if isLine(i) {
            let box = NSRect(x: strip.minX, y: r.midY - 8 * scale, width: strip.width, height: 16 * scale), s = 16 * scale
            symbol("chair.lounge", tiny.pointSize, [Self.muted], in: NSRect(x: box.minX, y: box.minY, width: s, height: s))
            symbol(benchHidden ? "chevron.right" : "chevron.down", tiny.pointSize, [Self.muted], in: NSRect(x: box.maxX - s, y: box.minY, width: s, height: s))
            Self.muted.setFill()
            NSRect(x: box.minX + s + 8, y: box.midY, width: box.width - 2 * s - 16, height: 1).fill()
            return
        }
        guard let b = Outline.item(lines[i]) else { return }
        let points = (b.indent > 0 ? 14 : 16) * scale
        if let box = b.box {
            symbol(box == "x" ? "checkmark.circle.fill" : "circle", points, box == "x" ? [NSColor(Theme.bg), tint] : [tint], in: dot(i))
        } else {
            symbol("circle.fill", 5 * scale, [Self.muted], in: dot(i))
        }
        if let tally = tally(i) {
            tally.text.draw(at: tally.rect.origin)
            let s = tally.rect.height
            symbol(folded(i) == nil ? "chevron.down" : "chevron.right", 11 * scale, [Self.muted],
                   in: NSRect(x: tally.rect.maxX - 14 * scale, y: tally.rect.minY, width: 14 * scale, height: s))
        }
        if hover == i, offers(i) { symbol("plus", 14 * scale, [Self.muted], in: plus(i)) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["rows"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: ["rows": true]))
    }
    private func row(under point: NSPoint) -> Int? {
        var next: Int? = 0
        while let i = next {
            next = below(i)
            if first(i).minY - pad <= point.y, point.y < last(i).maxY + pad { return i }
        }
        return nil
    }
    private func hover(_ row: Int?) {
        let row = row.flatMap { Outline.item(lines[$0]) == nil ? nil : $0 }
        if row != hover { hover = row; needsDisplay = true }
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        hover(row(under: convert(event.locationInWindow, from: nil)))
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hover(nil)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), was = selectedRange().location
        if event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.shift, .command, .option]), let i = row(under: point) {
            if isLine(i) { return toggleBench() }
            if Outline.item(lines[i])?.box != nil, dot(i).contains(point) { return flip(i) }
            if tally(i)?.rect.insetBy(dx: -4, dy: -4).contains(point) == true {
                return set(folds.filter { $0.head == i }, closed: folded(i) == nil)
            }
            if Outline.item(lines[i]) != nil, plus(i).contains(point), offers(i) {
                window?.makeFirstResponder(self)
                return add(inside: true, at: i)
            }
        }
        goal = nil
        steering = true
        super.mouseDown(with: event)
        steering = false
        if mode.isVisual { anchor = selectedRange().location }
        snug(from: was)
    }
    private func flip(_ row: Int) {
        guard let edit = Outline.tick(lines, row) else { return Rows.beep() }
        var new = lines
        new.replaceSubrange(edit.rows, with: edit.lines)
        replace(new, caret: line, column: max(0, selectedRange().location - body(line)))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let i = row(under: convert(event.locationInWindow, from: nil)), !isLine(i) else { return nil }
        if selectedRange().length == 0 || !span.contains(i) { go(i) }
        let menu = NSMenu()
        func item(_ title: String, _ menu: NSMenu, _ run: @escaping () -> Void) {
            menu.addItem(MenuItem(title, run))
        }
        let bench = lines[...i].contains(Outline.divider), box = Outline.item(lines[i])?.box
        item(boxes ? "New Subtask" : "New Detail", menu) { [unowned self] in add(inside: true) }
        if boxes { item(box == "x" ? "Untick" : box == nil ? "Make a Task" : "Tick", menu) { [unowned self] in tick() } }
        menu.addItem(.separator())
        item("Move Up", menu) { [unowned self] in move(-1) }
        item("Move Down", menu) { [unowned self] in move(1) }
        item("Move to Top", menu) { [unowned self] in toTop() }
        item("Indent", menu) { [unowned self] in nest() }
        item("Outdent", menu) { [unowned self] in promote() }
        if boxes {
            menu.addItem(.separator())
            let names = Rows.shared.sections.filter { $0 != home }
            if box != nil, !names.isEmpty {
                let sub = NSMenu()
                for name in names { item(name, sub) { [unowned self] in send(name, line) } }
                let head = NSMenuItem(title: "Move to Section", action: nil, keyEquivalent: "")
                head.submenu = sub
                menu.addItem(head)
            }
            item(bench ? "Bring Back from Bench" : "Send to Bench", menu) { [unowned self] in self.bench() }
        }
        menu.addItem(.separator())
        for (title, action) in [("Cut", #selector(cut(_:))), ("Copy", #selector(copy(_:))), ("Paste", #selector(paste(_:)))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        item("Delete", menu) { [unowned self] in remove() }
        return menu
    }

    private final class MenuItem: NSMenuItem {
        private let run: () -> Void
        init(_ title: String, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(fire), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("made in code") }
        @objc private func fire() { run() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        claim()
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { focusedNow() }
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return super.resignFirstResponder()
    }

    func apply(_ new: String) {
        let old = Array(string.utf16), next = Array(new.utf16), here = line, column = max(0, selectedRange().location - body(here)), text = lines[here]
        var a = 0, b = 0
        while a < min(old.count, next.count), old[a] == next[a] { a += 1 }
        while a > 0, UTF16.isLeadSurrogate(old[a - 1]) { a -= 1 }
        while b < min(old.count, next.count) - a, old[old.count - 1 - b] == next[next.count - 1 - b] { b += 1 }
        while b > 0, UTF16.isTrailSurrogate(old[old.count - b]) { b -= 1 }
        guard a + b < max(old.count, next.count) else { return }
        loading = true
        quietly { replaceExternally(NSRange(location: a, length: old.count - a - b), with: String(decoding: next[a..<(next.count - b)], as: UTF16.self)) }
        loading = false
        undoManager?.removeAllActions()
        settle()
        let row = lines.indices.filter { lines[$0] == text }.min { abs($0 - here) < abs($1 - here) } ?? min(here, lines.count - 1)
        quietly { setSelectedRange(NSRange(location: min(body(row) + column, end(row)), length: 0)) }
        snug(from: .max)
    }

    func open(_ text: String, closed: Set<String> = []) {
        normal()
        loading = true
        quietly { load(text) }
        loading = false
        self.closed = closed
        told = -1
        refold()
        restyle()
    }
}
