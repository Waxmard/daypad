import CoreGraphics
import Foundation

struct Snapshot: Equatable, Sendable {
    struct Group: Equatable, Identifiable, Sendable {
        var name: String
        var sections: [Section]
        var id: String { name }
    }
    struct Section: Equatable, Identifiable, Sendable {
        var name: String
        var tasks: [Item]
        var edited: Int?
        var list: Bool?
        var id: String { name }
    }
    struct Item: Equatable, Sendable {
        var text: String
        var done: Bool
        var depth: Int
        var label: String
    }
    var day: String
    var groups: [Group]
    var bench: [Section]?
    var lists: [Section]?
}

struct Day: Equatable, Identifiable, Sendable {
    struct Spot: Equatable, Sendable {
        let file: String
        let back: Int
        let day: String
    }

    var day: String
    var sections: [Snapshot.Section]
    var spot: Spot?
    var id: String { spot.map { "\($0.file)/\($0.back)" } ?? day }

    func kids(_ label: String) -> [Snapshot.Item] {
        for s in sections { if let range = s.block(label) { return Array(s.tasks[range].dropFirst()) } }
        return []
    }
}

extension [Day] {
    func lastDone(_ section: String) -> (day: String, items: [Snapshot.Item])? {
        let name = section.lowercased()
        for d in self {
            if let items = d.sections.first(where: { $0.name.lowercased() == name })?.tree(done: true), !items.isEmpty {
                return (d.day, items)
            }
        }
        return nil
    }
}

struct Prefs: Codable, Equatable, Sendable {
    static let hues = 7
    static let limits = [1, 2, 3, 5, Int.max]
    var colors: [String: Int] = [:]
    var sectionsFilter: [String]?
    var sectionOrder: [String]?
    var benchHidden: [String]?
    var board: [String: String]?
    var shown: [String: Int]?
    var sortsByEdited: Bool?

    enum Place: String, CaseIterable { case left, main, hidden }

    func place(_ section: String) -> Place {
        board?[section].flatMap(Place.init) ?? (["Errands", "Other"].contains(section) ? .left : .main)
    }

    func showsBench(_ section: String) -> Bool { !(benchHidden ?? []).contains(section) }

    func togglingBench(_ section: String) -> Prefs {
        var out = self
        out.benchHidden = (benchHidden ?? []).filter { $0 != section } + (showsBench(section) ? [section] : [])
        return out
    }

    func limit(_ section: String) -> Int { shown?[section] ?? 1 }

    func showing(_ n: Int, in section: String) -> Prefs {
        var out = self
        out.shown = (shown ?? [:]).merging([section: n]) { $1 }
        return out
    }

    func hue(_ section: String) -> Int {
        colors[section] ?? Int(djb2(section.lowercased()) % UInt(Prefs.hues))
    }

    func renamed(_ old: String, to new: String) -> Prefs {
        var out = self
        out.colors[old] = nil
        out.colors[new] = hue(old)
        if let place = board?[old] {
            out.board?[old] = nil
            out.board?[new] = place
        }
        if let n = shown?[old] {
            out.shown?[old] = nil
            out.shown?[new] = n
        }
        let swap = { (names: [String]?) in names?.map { $0 == old ? new : $0 } }
        out.sectionOrder = swap(sectionOrder)
        out.benchHidden = swap(benchHidden)
        return out
    }
}

enum Request {
    static func tick(_ label: String) -> String { "tick\n\(label)\n" }
    static func untick(_ label: String) -> String { "untick\n\(label)\n" }
    static func add(_ text: String, to section: String, last: Bool = false) -> String { "add\(last ? " last" : "")\n\(section)\n\(text)\n" }
    static func section(_ name: String, kind: String) -> String { "section\n\(name)\n\(kind)\n" }
    static func retitle(_ name: String, to new: String) -> String { "retitle\n\(name)\n\(new)\n" }
    static func regroup(_ name: String, to group: String) -> String { "regroup\n\(name)\n\(group)\n" }
    static func sub(_ text: String, under label: String, last: Bool = false) -> String { "sub\(last ? " last" : "")\n\(label)\n\(text)\n" }
    static func rename(_ label: String, to text: String) -> String { "rename\n\(label)\n\(text)\n" }
    static func rm(_ labels: [String]) -> String { "rm\n\(labels.joined(separator: "\n"))\n" }
    static func order(_ labels: [String]) -> String { "order\n\(labels.joined(separator: "\n"))\n" }
    static func move(_ label: String, to section: String) -> String { "move\n\(label)\n\(section)\n" }
    static func promote(_ labels: [String]) -> String { "promote\n\(labels.joined(separator: "\n"))\n" }
    static func nest(_ labels: [String], under parent: String) -> String { "nest\n\(parent)\n\(labels.joined(separator: "\n"))\n" }
    static func bench(_ labels: [String]) -> String { "bench\n\(labels.joined(separator: "\n"))\n" }
    static func unbench(_ label: String, to section: String) -> String { "unbench\n\(label)\n\(section)\n" }
    static let divider = "\u{1E}"
    static func batch(_ parts: [String]) -> String { parts.joined(separator: divider + "\n") }
    static let arrow = " › "
    static func label(_ text: String, in section: String, under path: String = "") -> String {
        "\(text) (\(section)\(path.isEmpty ? "" : arrow + path))"
    }
}

extension Snapshot.Item {
    var trail: String { label.dropFirst(text.count).dropLast() + Request.arrow + text }

    func child(_ name: String) -> String { "\(name)\(trail))" }
}

func squeeze(_ s: String) -> String {
    s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

func djb2(_ s: String) -> UInt { s.utf8.reduce(UInt(5381)) { $0 &* 33 &+ UInt($1) } }

extension Snapshot.Section {
    var lines: String { tasks.map { "\($0.depth)|\($0.done)|\($0.text)" }.joined(separator: "\n") }
}

extension Snapshot {
    var hashes: [String: Int] {
        let all = groups.flatMap(\.sections) + (bench ?? []) + (lists ?? [])
        return Dictionary(all.map { ($0.name.lowercased(), [$0.lines]) }, uniquingKeysWith: +)
            .mapValues { Int(truncatingIfNeeded: djb2($0.joined(separator: "\n\n"))) }
    }

    func order(_ prefs: Prefs) -> [String] {
        let mine = ranked(tiles(in: []), prefs.sectionOrder ?? [], by: \.name)
        return (prefs.sortsByEdited == true ? byEdit(mine) : mine).map(\.name)
    }
}

func linked(_ url: URL) -> String? {
    let name = url.path(percentEncoded: false)
    switch url.host() {
    case "tasks", "next": return "next"
    case "done": return "done"
    case "section" where name.count > 1: return name
    default: return nil
    }
}

func ranked<T>(_ items: [T], _ order: [String], by key: (T) -> String) -> [T] {
    let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    return items.enumerated()
        .sorted { (rank[key($0.element)] ?? .max, $0.offset) < (rank[key($1.element)] ?? .max, $1.offset) }
        .map(\.element)
}

func byEdit(_ sections: [Snapshot.Section]) -> [Snapshot.Section] {
    sections.enumerated()
        .sorted { (-($0.element.edited ?? 0), $0.offset) < (-($1.element.edited ?? 0), $1.offset) }
        .map(\.element)
}

extension Array<Snapshot.Item> {
    func end(of at: Int) -> Int { self[(at + 1)...].firstIndex { $0.depth <= self[at].depth } ?? count }
}

struct Card: Equatable, Identifiable {
    var section: String
    var top: Snapshot.Item
    var subs: [Snapshot.Item] = []
    var benched = false
    var children: Int { subs.count }
    var childrenDone: Int { subs.filter(\.done).count }
    var left: Int { ([top] + subs).filter { !$0.done }.count }
    var id: String { top.label }

    func tree(_ label: String) -> [Snapshot.Item] {
        let all = [top] + subs
        guard let at = all.firstIndex(where: { $0.label == label }) else { return [] }
        return Array(all[at..<all.end(of: at)])
    }

    func kids(_ label: String) -> [Snapshot.Item] {
        let block = tree(label)
        return block.filter { $0.depth == block[0].depth + 1 }
    }

    func parent(_ label: String) -> Snapshot.Item? {
        let all = [top] + subs
        guard let at = all.firstIndex(where: { $0.label == label }) else { return nil }
        return all[..<at].last { $0.depth < all[at].depth }
    }
}

struct Board: Equatable {
    struct Group: Equatable, Identifiable {
        var name: String
        var columns: [[String]]
        var id: String { name }
    }
    var side: [String]
    var lanes: [[Group]]
    var stacked: Bool

    var groups: [Group] { lanes.flatMap { $0 } }
    var titled: Bool { (side.isEmpty ? 0 : 1) + groups.count > 1 }
    var count: Int { stacked ? 1 : max(1, (side.isEmpty ? 0 : 1) + lanes.reduce(0) { $0 + $1[0].columns.count }) }
    var columns: [[String]] {
        let main = lanes.flatMap { lane in lane[0].columns.indices.map { k in lane.flatMap { $0.columns[k] } } }
        let all = [side] + main
        return (stacked ? [all.flatMap { $0 }] : all).filter { !$0.isEmpty }
    }
}

private func splits(_ m: Int, _ caps: [Int]) -> [[Int]] {
    guard let cap = caps.first else { return m == 0 ? [[]] : [] }
    return m < 1 ? [] : (1...min(cap, m)).flatMap { k in splits(m - k, Array(caps.dropFirst())).map { [k] + $0 } }
}

struct Edit: Equatable, Identifiable {
    struct Sub: Equatable, Identifiable {
        let id = UUID()
        var item: Snapshot.Item
        var text: String
        var new = false
    }

    let top: Snapshot.Item
    let from: String
    let benched: Bool
    let list: Bool
    private(set) var was: [Snapshot.Item]
    private var first: [String] = []
    var title: String
    var section: String
    var subs: [Sub]
    var id: String { top.label }

    init?(_ label: String, in snapshot: Snapshot) {
        let pad = snapshot.sections(in: []), shelf = snapshot.bench ?? [], all = pad + shelf + (snapshot.lists ?? [])
        guard let at = all.firstIndex(where: { $0.block(label) != nil }), let range = all[at].block(label) else { return nil }
        let home = all[at]
        benched = (pad.count..<(pad.count + shelf.count)).contains(at)
        list = home.list == true
        top = home.tasks[range.lowerBound]
        from = home.name
        was = Array(home.tasks[range].dropFirst())
        title = top.text
        section = from
        subs = was.map { Sub(item: $0, text: $0.text) }
    }

    private var name: String { title == top.text || squeeze(title).isEmpty ? top.text : squeeze(title) }
    var label: String { Request.label(name, in: section) }

    private func span(_ i: Int) -> Range<Int> {
        i..<(subs[(i + 1)...].firstIndex { $0.item.depth <= subs[i].item.depth } ?? subs.count)
    }

    private func up(_ i: Int) -> Int? {
        subs[..<i].lastIndex { $0.item.depth < subs[i].item.depth }
    }

    private static func relabel(_ block: inout [Sub], under home: Snapshot.Item) {
        var path = [home]
        for j in block.indices where !block[j].item.label.isEmpty {
            while path.count > 1, path[path.count - 1].depth >= block[j].item.depth { path.removeLast() }
            block[j].item.label = path[path.count - 1].child(block[j].item.text)
            path.append(block[j].item)
        }
    }

    private mutating func shift(_ i: Int, to at: Int, depth: Int) {
        let range = span(i), old = subs[i].item.label, before = up(i).map { subs[$0].id }
        var rest = subs
        rest.removeSubrange(range)
        let parent = rest[..<at].last { $0.item.depth < depth }
        let hop = parent?.id != before
        guard !hop || old.isEmpty || parent?.item.label.isEmpty != true else { return }
        var block = Array(subs[range])
        for j in block.indices { block[j].item.depth += depth - subs[i].item.depth }
        if hop, !old.isEmpty {
            let home = parent?.item ?? top
            first.append(Request.nest([old], under: home.label))
            Self.relabel(&block, under: home)
            var base = Snapshot.Section(name: from, tasks: [top] + was)
            base.nest(old, under: home.label)
            was = Array(base.tasks.dropFirst())
        }
        rest.insert(contentsOf: block, at: at)
        subs = rest
    }

    func host(_ id: UUID) -> Sub? {
        guard let i = subs.firstIndex(where: { $0.id == id }) else { return nil }
        let prev = subs[(up(i).map { $0 + 1 } ?? 0)..<i].last { $0.item.depth == subs[i].item.depth }
        guard let prev, subs[i].item.label.isEmpty || !prev.item.label.isEmpty else { return nil }
        return prev
    }

    mutating func nest(_ id: UUID) {
        guard let host = host(id), let i = subs.firstIndex(where: { $0.id == id }) else { return }
        shift(i, to: i, depth: host.item.depth + 1)
    }

    mutating func add(_ text: String, under id: UUID? = nil) {
        let text = squeeze(text)
        let at = subs.firstIndex { $0.id == id }
        let depth = (at.map { subs[$0].item.depth } ?? top.depth) + 1
        let kids = at.map { subs[span($0)] } ?? subs[...]
        guard !text.isEmpty,
              !kids.contains(where: { $0.item.depth == depth && $0.text.lowercased() == text.lowercased() }) else { return }
        subs.insert(Sub(item: .init(text: text, done: false, depth: depth, label: ""), text: text, new: true), at: at.map { $0 + 1 } ?? 0)
    }

    mutating func remove(_ id: UUID) {
        guard let i = subs.firstIndex(where: { $0.id == id }) else { return }
        subs.removeSubrange(span(i))
    }

    func open(under id: UUID) -> [Sub] {
        guard let i = subs.firstIndex(where: { $0.id == id }) else { return [] }
        return subs[span(i)].dropFirst().filter { !$0.item.done }
    }

    mutating func tick(_ id: UUID, all: Bool) {
        guard let i = subs.firstIndex(where: { $0.id == id }) else { return }
        for j in all ? span(i) : i..<(i + 1) { subs[j].item.done = true }
        guard !all else { return }
        let kids = subs[span(i)].filter { $0.item.depth == subs[i].item.depth + 1 && !$0.item.done }.map(\.id)
        for kid in kids.reversed() { promote(kid) }
    }

    mutating func promote(_ id: UUID) {
        guard let i = subs.firstIndex(where: { $0.id == id }), !subs[i].item.label.isEmpty else { return }
        let old = subs[i].item.label, range = span(i)
        var base = Snapshot.Section(name: from, tasks: [top] + was)
        var block = Array(subs[range])
        subs.removeSubrange(range)
        if let up = subs[..<i].lastIndex(where: { $0.item.depth < block[0].item.depth }) {
            let lift = block[0].item.depth - subs[up].item.depth
            let over = subs[..<up].last { $0.item.depth < subs[up].item.depth }
            for j in block.indices { block[j].item.depth -= lift }
            Self.relabel(&block, under: over?.item ?? top)
            subs.insert(contentsOf: block, at: span(up).upperBound)
            first.append(Request.promote([old]))
        } else {
            let text = squeeze(block[0].text)
            first += Self.diff(base.block(old).map { Array(base.tasks[$0]) } ?? [], block)
            first += fresh(block)
            first.append(Request.promote([top.child(text.isEmpty ? block[0].item.text : text)]))
        }
        base.promote(old)
        was = Array(base.tasks.dropFirst().prefix { $0.depth > top.depth })
    }

    mutating func move(_ from: IndexSet, to: Int) {
        guard let i = from.first else { return }
        let range = span(i)
        guard !(range.lowerBound...range.upperBound).contains(to) else { return }
        let at = to > i ? to - range.count : to
        var rest = subs
        rest.removeSubrange(range)
        let low = at < rest.count ? rest[at].item.depth : top.depth + 1
        let high = max(at > 0 ? rest[at - 1].item.depth : low, low)
        shift(i, to: at, depth: min(max(subs[i].item.depth, low), high))
    }

    private func fresh(_ rows: [Sub]) -> [String] {
        var path = [top]
        var hosts: [String] = [], kids: [String: [String]] = [:], ticks: [String] = []
        var all: [String: [String]] = [:], made: [String: [String]] = [:]
        var skip: Int?
        for row in rows {
            if let s = skip, row.item.depth > s { continue }
            skip = nil
            path.removeAll { $0.depth >= row.item.depth }
            let up = path[path.count - 1]
            let typed = squeeze(row.text)
            let text = typed.isEmpty && !row.new ? row.item.text : typed
            let label = up.child(text)
            if row.new {
                guard !text.isEmpty else { skip = row.item.depth; continue }
                if kids[up.label] == nil { hosts.append(up.label) }
                kids[up.label, default: []].append(text)
                made[up.label, default: []].append(label)
                if row.item.done { ticks.append(label) }
            }
            all[up.label, default: []].append(label)
            path.append(Snapshot.Item(text: text, done: row.item.done, depth: row.item.depth, label: label))
        }
        return hosts.flatMap { host in
            let now = all[host, default: []]
            let sub = Request.sub(kids[host, default: []].reversed().joined(separator: "\n"), under: host)
            return now.starts(with: made[host, default: []]) ? [sub] : [sub, Request.order(now)]
        } + ticks.map(Request.tick)
    }

    private static func diff(_ was: [Snapshot.Item], _ subs: [Sub]) -> [String] {
        let kept = Set(subs.map(\.item.label))
        let kids = { (items: [Snapshot.Item]) -> [String: [String]] in
            var out: [String: [String]] = [:]
            var path: [Snapshot.Item] = []
            for item in items where !item.label.isEmpty && kept.contains(item.label) {
                path.removeAll { $0.depth >= item.depth }
                out[path.last?.label ?? "", default: []].append(item.label)
                path.append(item)
            }
            return out
        }
        let done = Dictionary(was.map { ($0.label, $0.done) }, uniquingKeysWith: { a, _ in a })
        var out = subs.filter { done[$0.item.label] == !$0.item.done }
            .map { $0.item.done ? Request.tick($0.item.label) : Request.untick($0.item.label) }
        let gone = was.map(\.label).filter { !kept.contains($0) }
        if !gone.isEmpty { out.append(Request.rm(gone)) }
        let before = kids(was), after = kids(subs.map(\.item))
        var seen = Set<String>()
        for parent in [""] + was.map(\.label) where seen.insert(parent).inserted {
            if let now = after[parent], now != before[parent] { out.append(Request.order(now)) }
        }
        for sub in subs.reversed() where !sub.item.label.isEmpty && sub.text != sub.item.text {
            let text = squeeze(sub.text)
            if !text.isEmpty && text != sub.item.text { out.append(Request.rename(sub.item.label, to: text)) }
        }
        return out
    }

    func requests() -> [String] {
        var out = first + Self.diff(was, subs) + fresh(subs)
        if name != top.text { out.append(Request.rename(top.label, to: name)) }
        if section != from { out.append(Request.move(Request.label(name, in: from), to: section)) }
        return out
    }
}

struct Typed: Equatable, Sendable {
    var old: Snapshot.Item
    var spot: Day.Spot?
    var text = ""

    var item: Snapshot.Item {
        Snapshot.Item(text: text, done: old.done, depth: old.depth, label: text + old.label.dropFirst(old.text.count))
    }

    func moved(_ label: String) -> String {
        if label == old.label { return item.label }
        for end in [")", Request.arrow] {
            if let hit = label.range(of: old.trail + end, options: .backwards) {
                return label.replacingCharacters(in: hit, with: item.trail + end)
            }
        }
        return label
    }
}

struct SectionCount: Equatable, Identifiable {
    let name: String
    let open: Int
    var id: String { name }
}

func openCounts(_ sections: [String], edited: [String: Int]) -> [SectionCount] {
    var open: [String: Int] = [:]
    var first: [String] = []
    for name in sections {
        if open[name] == nil { first.append(name) }
        open[name, default: 0] += 1
    }
    func key(_ name: String, _ offset: Int) -> (Int, Int, Int) { (-(edited[name] ?? 0), -open[name]!, offset) }
    return first.enumerated()
        .sorted { key($0.element, $0.offset) < key($1.element, $1.offset) }
        .map { SectionCount(name: $0.element, open: open[$0.element]!) }
}

func moved(_ ids: [String], _ sources: [String], before: String?) -> [String] {
    let picked = sources.filter(ids.contains)
    guard !picked.isEmpty, before.map({ !picked.contains($0) }) ?? true else { return ids }
    var out = ids.filter { !picked.contains($0) }
    out.insert(contentsOf: picked, at: before.flatMap(out.firstIndex(of:)) ?? out.endIndex)
    return out
}

func dragged(_ rows: [Card?], _ i: Int, to: Int, in section: String) -> String? {
    guard let card = rows[i] else { return nil }
    let ids = rows.map { $0?.id ?? "" }
    let new = moved(ids, [card.id], before: to < ids.count ? ids[to] : nil)
    guard new != ids else { return nil }
    let line = new.firstIndex(of: "") ?? new.count
    let up = Array(new[..<line]), down = Array(new[line...].dropFirst())
    if up.contains(card.id) {
        return card.benched ? Request.batch([Request.unbench(card.id, to: section), Request.order(up)]) : Request.order(up)
    }
    return card.benched ? Request.order(down) : Request.batch([Request.bench([card.id]), Request.order(down)])
}

enum Drop: Equatable { case slot(Int), under(String, Int) }

func placed(_ item: Snapshot.Item, _ drop: Drop, _ rows: [Card?], in section: Snapshot.Section) -> String? {
    switch drop {
    case .slot(let to):
        if let i = rows.firstIndex(where: { $0?.id == item.label }) { return dragged(rows, i, to: to, in: section.name) }
        guard let home = rows.firstIndex(where: { row in
            row?.benched == false && row?.subs.contains(where: { $0.label == item.label }) == true
        }), let out = section.surface(item.label) else { return nil }
        var top = item
        top.depth = 0
        top.label = Request.label(item.text, in: section.name)
        var next = rows
        next.insert(Card(section: section.name, top: top), at: home + 1)
        return Request.batch([out] + [dragged(next, home + 1, to: to > home ? to + 1 : to, in: section.name)].compactMap { $0 })
    case .under(let parent, let at):
        guard let card = rows.compactMap({ $0 }).first(where: { !$0.tree(parent).isEmpty }) else { return nil }
        let was = card.kids(parent).map(\.label)
        var now = was.filter { $0 != item.label }
        guard (0...now.count).contains(at) else { return nil }
        if now.count != was.count {
            now.insert(item.label, at: at)
            return now == was ? nil : Request.order(now)
        }
        guard !card.benched, section.nests(item.label, under: parent), let host = card.tree(parent).first else { return nil }
        let nest = Request.nest([item.label], under: parent)
        guard at < now.count else { return nest }
        now.insert(host.child(item.text), at: at)
        return Request.batch([nest, Request.order(now)])
    }
}

func drops(_ item: Snapshot.Item, between prev: String?, _ next: String?, _ rows: [Card?], in section: Snapshot.Section, folded: Set<String> = []) -> [Int: Drop] {
    let cards = rows.compactMap { $0 }
    func find(_ label: String?) -> (card: Card, item: Snapshot.Item)? {
        guard let label, !label.isEmpty else { return nil }
        for card in cards {
            if let hit = ([card.top] + card.subs).first(where: { $0.label == label }) { return (card, hit) }
        }
        return nil
    }
    let above = find(prev), own = home(of: item, in: rows)
    let lo = find(next)?.item.depth ?? 0
    var out: [Int: Drop] = [:]
    if lo == 0, own?.benched != true {
        out[0] = .slot(next.flatMap { id in rows.firstIndex { ($0?.id ?? "") == id } } ?? rows.count)
    }
    guard let above else { return out }
    let hi = above.item.depth + (folded.contains(above.card.id) && !above.card.subs.isEmpty ? 0 : 1)
    guard hi >= max(lo, 1) else { return out }
    let all = [above.card.top] + above.card.subs
    let at = all.firstIndex { $0.label == above.item.label } ?? 0
    for depth in max(lo, 1)...hi {
        guard let parent = all[...at].last(where: { $0.depth == depth - 1 }) else { continue }
        let same = own?.parent(item.label)?.label == parent.label
        guard same || (!above.card.benched && section.nests(item.label, under: parent.label)) else { continue }
        let kids = above.card.kids(parent.label).filter { $0.label != item.label }
        out[depth] = .under(parent.label, kids.firstIndex { $0.label == next } ?? kids.count)
    }
    return out
}

func tileIndex(_ name: String, at spot: CGPoint, _ frames: [String: CGRect], _ order: [String], stacked: Bool) -> Int? {
    guard stacked else { return order.firstIndex { $0 != name && frames[$0]?.contains(spot) == true } }
    return order.filter { $0 != name && (frames[$0]?.midY ?? .infinity) < spot.y }.count
}

func landing(_ item: Snapshot.Item, at y: CGFloat, _ frames: [String: CGRect], shown: [String], inset: CGFloat, _ rows: [Card?], in section: Snapshot.Section, into: Set<String>, folded: Set<String> = []) -> Drop? {
    let source = rows.compactMap { $0 }.first { !$0.tree(item.label).isEmpty }
    let block = Set((source?.tree(item.label) ?? [item]).map(\.label))
    let seen = shown.filter { !block.contains($0) && frames[$0] != nil }
    let n = seen.filter { frames[$0]!.midY < y }.count
    let prev = n > 0 ? seen[n - 1] : nil
    let all = drops(item, between: prev, n < seen.count ? seen[n] : nil, rows, in: section, folded: folded)
    let mine = home(of: item, in: rows)
    if let prev, let i = rows.firstIndex(where: { $0?.tree(prev).isEmpty == false }), let host = rows[i], host.id != mine?.id, !into.contains(host.id) {
        guard all[0] == nil, mine?.benched != true else { return all[0] }
        let span = seen.filter { !host.tree($0).isEmpty }.compactMap { frames[$0] }
        guard let top = span.first?.minY, let bottom = span.last?.maxY else { return nil }
        return .slot(y < (top + bottom) / 2 ? i : i + 1)
    }
    let out = all[0] != nil && prev.flatMap { frames[$0] }.map { y > $0.maxY + 22 + inset } == true
    let want = out ? 0 : max(item.depth, 1)
    return all.min { (abs($0.key - want), $0.key) < (abs($1.key - want), $1.key) }?.value
}

func previewed(_ rows: [Card?], _ item: Snapshot.Item, _ drop: Drop) -> [Card?] {
    guard let from = rows.firstIndex(where: { $0?.tree(item.label).isEmpty == false }), let source = rows[from] else { return rows }
    let top = source.id == item.label
    var out = rows
    if top {
        out.remove(at: from)
    } else {
        let gone = Set(source.tree(item.label).map(\.label))
        out[from]?.subs.removeAll { gone.contains($0.label) }
    }
    var head = item
    switch drop {
    case .slot(let to):
        let k = min(max(to - (top && from < to ? 1 : 0), 0), out.count)
        head.depth = 0
        out.insert(Card(section: source.section, top: head, benched: out[..<k].contains(nil)), at: k)
    case .under(let parent, let at):
        guard let c = out.firstIndex(where: { $0?.tree(parent).isEmpty == false }), var card = out[c] else { return rows }
        var all = [card.top] + card.subs
        guard let p = all.firstIndex(where: { $0.label == parent }) else { return rows }
        let end = all.end(of: p)
        let kids = ((p + 1)..<end).filter { all[$0].depth == all[p].depth + 1 }
        head.depth = all[p].depth + 1
        all.insert(head, at: at < kids.count ? kids[at] : end)
        card.subs = Array(all.dropFirst())
        out[c] = card
    }
    return out
}

func home(of item: Snapshot.Item, in rows: [Card?]) -> Card? {
    rows.compactMap { $0 }.first { $0.subs.contains { $0.label == item.label } }
}

func reordered(_ full: [String], visible: [String]) -> [String] {
    let shown = Set(visible)
    var next = visible.makeIterator()
    return full.map { shown.contains($0) ? next.next() ?? $0 : $0 }
}

extension Day {
    func sorted(by order: [String]) -> Day { Day(day: day, sections: ranked(sections, order, by: \.name), spot: spot) }
}

extension Snapshot {
    var today: Day { Day(day: day, sections: sections(in: [])) }

    func scope(_ filter: [String]?) -> Set<String> {
        Set(filter ?? []).intersection(groups.map(\.name))
    }

    func sections(in filters: Set<String>) -> [Section] {
        var seen = Set<String>()
        let picked = groups.filter { filters.contains($0.name) }.flatMap(\.sections)
        return (picked.isEmpty ? groups.flatMap(\.sections) : picked).filter { seen.insert($0.name).inserted }
    }

    func tiles(in filters: Set<String>) -> [Section] {
        var seen = Set(groups.flatMap(\.sections).map { $0.name.lowercased() })
        return sections(in: filters) + (lists ?? []).filter { seen.insert($0.name.lowercased()).inserted }
    }

    func list(_ name: String) -> Section? { tiles(in: []).first { $0.name == name && $0.list == true } }

    func shelf(_ name: String) -> [Card] {
        guard let s = bench?.first(where: { $0.name.lowercased() == name.lowercased() }) else { return [] }
        return s.cards(keep: Set(s.tasks.map(\.label))).map { var c = $0; c.section = name; c.benched = true; return c }
    }

    func cycled(_ scope: Set<String>) -> [String]? {
        let steps: [Set<String>] = [[]] + ["Work", "Personal"].filter(groups.map(\.name).contains).map { [$0] }
        guard let at = steps.firstIndex(of: scope) else { return nil }
        let next = steps[(at + 1) % steps.count]
        return next.isEmpty ? nil : next.sorted()
    }

    func group(_ section: String) -> String {
        let homes = groups.filter { $0.sections.contains { $0.name == section } }
        return homes.count == 1 ? homes[0].name : "Both"
    }

    func board(_ n: Int, in filters: Set<String>, prefs: Prefs,
               size: (Section, Int) -> CGFloat = { section, _ in CGFloat(section.tasks.count) }) -> Board {
        var side: [String] = []
        var main: [String: [Section]] = [:]
        for section in ranked(sections(in: filters), prefs.sectionOrder ?? [], by: \.name) {
            let place = prefs.place(section.name)
            guard place != .hidden else { continue }
            if place == .left {
                side.append(section.name)
            } else {
                main[group(section.name), default: []].append(section)
            }
        }
        let names = ranked(main.keys.sorted(), ["Work", "Personal", "Both"]) { $0 }
        let edge = side.isEmpty ? 0 : 1
        let m = max(1, min(n - edge, main.values.reduce(0) { $0 + $1.count }))
        let count = n <= 1 ? 1 : edge + m
        let sizes = main.mapValues { $0.map { size($0, count) } }
        func pack(_ name: String, _ width: Int) -> (columns: [[String]], height: CGFloat) {
            var columns = Array(repeating: [String](), count: width)
            var heights = Array(repeating: CGFloat(0), count: width)
            for (section, height) in zip(main[name] ?? [], sizes[name] ?? []) {
                let k = heights.firstIndex(of: heights.min() ?? 0) ?? 0
                columns[k].append(section.name)
                heights[k] += height
            }
            return (columns, heights.max() ?? 0)
        }
        let solo = names.filter { $0 != "Both" }.map { [$0] }
        var plans = [solo]
        if names.isEmpty {
            plans = []
        } else if m == 1 || names.count == 1 {
            plans = [[names]]
        } else if names.contains("Both") {
            plans = solo.indices.map { at in solo.indices.map { $0 == at ? solo[$0] + ["Both"] : solo[$0] } }
            if m > solo.count { plans.append(solo + [["Both"]]) }
        }
        let options = plans.flatMap { plan in
            splits(m, plan.map { $0.map { main[$0]?.count ?? 0 }.max() ?? 0 }).map { widths in
                let heights = zip(plan, widths).map { lane, width in lane.reduce(0) { $0 + pack($1, width).height } }
                return (plan: plan, widths: widths, tallest: heights.max() ?? 0, total: heights.reduce(0, +))
            }
        }
        let best = options.min { ($0.tallest, $0.total) < ($1.tallest, $1.total) }
        let lanes = best.map { best in
            zip(best.plan, best.widths).map { lane, width in lane.map { Board.Group(name: $0, columns: pack($0, width).columns) } }
        }
        return Board(side: side, lanes: lanes ?? [], stacked: n <= 1)
    }
}

extension Snapshot.Section {
    func order(_ label: String) -> String {
        Request.order([label] + tasks.filter { $0.depth == 0 && $0.label != label }.map(\.label))
    }

    var openCount: Int { tasks.filter { !$0.done }.count }

    func upcoming(_ n: Int, kept: String? = nil) -> [Card] {
        var out: [Card] = [], seen = Set<String>(), open = 0, at = 0
        while at < tasks.count {
            let item = tasks[at]
            if item.done {
                if item.label == kept, seen.insert(item.label).inserted { out.append(Card(section: name, top: item)) }
                at += 1
                continue
            }
            let end = tasks.end(of: at)
            if open < n, seen.insert(item.label).inserted {
                out.append(Card(section: name, top: item, subs: Array(tasks[(at + 1)..<end])))
                open += 1
            }
            at = end
        }
        return out
    }

    var parents: [Snapshot.Item] {
        var seen = Set<String>()
        return tasks.filter { seen.insert($0.label).inserted && !$0.done }
    }

    func block(_ label: String) -> Range<Int>? {
        guard let at = tasks.firstIndex(where: { $0.label == label }) else { return nil }
        return at..<tasks.end(of: at)
    }

    mutating func promote(_ label: String) {
        guard let range = block(label),
              let up = tasks[..<range.lowerBound].lastIndex(where: { $0.depth < tasks[range.lowerBound].depth }) else { return }
        let end = tasks.end(of: up)
        let lift = tasks[range.lowerBound].depth - tasks[up].depth
        let cut = tasks[range].map { var item = $0; item.depth -= lift; return item }
        tasks.removeSubrange(range)
        tasks.insert(contentsOf: cut, at: end - cut.count)
        relabel()
    }

    mutating func nest(_ label: String, under parent: String) {
        guard nests(label, under: parent), let range = block(label), let home = block(parent) else { return }
        let shift = tasks[home.lowerBound].depth + 1 - tasks[range.lowerBound].depth
        let cut = tasks[range].map { var item = $0; item.depth += shift; return item }
        tasks.removeSubrange(range)
        tasks.insert(contentsOf: cut, at: home.upperBound - (range.lowerBound < home.upperBound ? cut.count : 0))
        relabel()
    }

    func nests(_ label: String, under parent: String) -> Bool {
        guard let range = block(label), let home = block(parent), !range.contains(home.lowerBound) else { return false }
        return tasks[..<range.lowerBound].lastIndex(where: { $0.depth < tasks[range.lowerBound].depth }) != home.lowerBound
    }

    func surface(_ label: String) -> String? {
        guard let at = tasks.firstIndex(where: { $0.label == label }) else { return nil }
        var depth = tasks[at].depth
        var labels: [String] = []
        for item in tasks[..<at].reversed() where item.depth < depth {
            labels.append(item.child(tasks[at].text))
            depth = item.depth
        }
        return labels.isEmpty ? nil : Request.promote(labels)
    }

    mutating func relabel() {
        var path: [Snapshot.Item] = []
        for i in tasks.indices {
            path.removeAll { $0.depth >= tasks[i].depth }
            if let up = path.last { tasks[i].label = up.child(tasks[i].text) }
            path.append(tasks[i])
        }
    }

    func tree(done: Bool) -> [Snapshot.Item] {
        tasks.indices.filter { i in
            tasks[i..<tasks.end(of: i)].contains { $0.done == done }
        }.map { tasks[$0] }
    }

    func cards(keep: Set<String> = []) -> [Card] {
        let starts = tasks.indices.filter { $0 == 0 || tasks[$0].depth == 0 }
        return zip(starts, starts.dropFirst() + [tasks.count]).compactMap { a, b in
            let card = Card(section: name, top: tasks[a], subs: Array(tasks[(a + 1)..<b]))
            guard card.left > 0 || keep.contains(card.top.label) else { return nil }
            return card
        }
    }
}
