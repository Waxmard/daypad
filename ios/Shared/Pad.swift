import Foundation

enum Pad {
    struct Files: Equatable, Sendable {
        var pad: String
        var bench = Pad.bench
        var lists = Pad.lists
    }

    struct Task: Equatable, Encodable {
        var text: String
        var done: Bool
        var depth: Int
        var parent: String
    }

    struct Section: Equatable, Encodable {
        var name: String
        var tag: String
        var tasks: [Task]
    }

    struct Page: Equatable, Sendable {
        var tasks = ""
        var bench = ""
    }

    static let bench = "# Bench\n"
    static let lists = "# Lists\n"

    private struct Failure: Error {}

    private struct Chunk {
        var key: String
        var start: Int
        var end: Int
    }

    private typealias Row = (line: Int, task: Task)
    private typealias Span = (start: Int, end: Int, name: String)

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let monthFolders = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]
    private static let taskLine = try! Regex(#"^(\s*)- \[( |x)\] (.*)$"#, as: (Substring, Substring, Substring, Substring).self).dotMatchesNewlines()
    private static let tagTail = try! Regex(#"\s+#(work|personal|both)\s*$"#, as: (Substring, Substring).self)
    private static let hashtag = try! Regex(#"(.*\S)\s+#(\S+)$"#, as: (Substring, Substring, Substring).self)
    private static let boxedLine = try! Regex(#"^([ \t]*)- \[[ x]\] "#, as: (Substring, Substring).self).anchorsMatchLineEndings()
    private static let hollow = try! Regex(#"\s*-\s+(\[[ x]\]\s*)?"#)

    static func day(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return "\(months[c.month! - 1]) \(c.day!)"
    }

    static func folder(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date), m = c.month!
        return "\(c.year!)/\(m < 10 ? "0" : "")\(m)-\(monthFolders[m - 1])"
    }

    private static func split(_ text: String) -> [String] { text.components(separatedBy: "\n") }

    private static func strip(_ s: some StringProtocol) -> String {
        guard let first = s.firstIndex(where: { !$0.isWhitespace }), let last = s.lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return String(s[first...last])
    }

    private static func blank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    private static func indent(_ line: String) -> String { String(line.prefix(while: \.isWhitespace)) }

    private static func block(_ lines: [String]) throws -> (Int, Int) {
        var days = lines.indices.lazy.filter { lines[$0].hasPrefix("# ") }.makeIterator()
        guard let first = days.next() else { throw Failure() }
        return (first, days.next() ?? lines.count)
    }

    private static func nameTag(_ line: String) -> (name: String, tag: String) {
        let head = line.dropFirst(3)
        guard let m = head.firstMatch(of: tagTail) else { return (strip(head), "") }
        return (strip(head[..<m.range.lowerBound]), String(m.1))
    }

    private static func sections(_ lines: [String], _ span: (Int, Int)) -> [(Int, Int)] {
        let heads = stride(from: span.0 + 1, to: span.1, by: 1).filter { lines[$0].hasPrefix("## ") }
        return Array(zip(heads, heads.dropFirst() + [span.1]))
    }

    private static func find(_ lines: [String], _ section: String) throws -> (Int, Int)? {
        let key = section.lowercased()
        return try sections(lines, block(lines)).first { nameTag(lines[$0.0]).name.lowercased() == key }
    }

    private static func tasks(_ lines: [String], _ head: Int, _ stop: Int) -> [Row] {
        var out: [Row] = []
        var stack: [(depth: Int, text: String)] = []
        for i in stride(from: head + 1, to: stop, by: 1) {
            guard let m = lines[i].wholeMatch(of: taskLine) else { continue }
            let depth = m.1.unicodeScalars.count / 2, text = strip(m.3)
            while let last = stack.last, last.depth >= depth { stack.removeLast() }
            out.append((i, Task(text: text, done: m.2 == "x", depth: depth, parent: stack.last?.text ?? "")))
            stack.append((depth, text))
        }
        return out
    }

    private static func under(_ rows: [Row], _ n: Int) -> ArraySlice<Row> {
        rows[(n + 1)...].prefix { $0.task.depth > rows[n].task.depth }
    }

    private static func labelOf(_ section: String, _ t: Task) -> String {
        Request.label(t.text, in: section, under: t.parent)
    }

    private static func parse(_ lines: [String], _ start: Int, _ end: Int) -> (day: String, sections: [Section]) {
        let parts = sections(lines, (start, end)).map { head, stop -> Section in
            let (name, tag) = nameTag(lines[head])
            return Section(name: name, tag: tag, tasks: tasks(lines, head, stop).map { $0.task })
        }
        return (strip(lines[start].dropFirst(2)), parts)
    }

    static func readDay(_ text: String) throws -> (day: String, sections: [Section]) {
        let lines = split(text)
        let (start, end) = try block(lines)
        return parse(lines, start, end)
    }

    private static func tail(_ lines: [String], _ span: (Int, Int)) -> Int {
        var at = span.1
        while at > span.0 + 1 && blank(lines[at - 1]) { at -= 1 }
        return at
    }

    private static func slot(_ lines: inout [String], _ section: String, top: Bool = false) throws -> Int {
        if let hit = try find(lines, section) {
            let rows = tasks(lines, hit.0, hit.1)
            if top { return rows.first { $0.task.depth == 0 }?.line ?? hit.0 + 1 }
            for n in rows.indices {
                let kids = under(rows, n)
                if rows[n].task.depth == 0 && !(rows[n].task.done && kids.allSatisfy { $0.task.done }) {
                    return rows[n + kids.count].line + 1
                }
            }
            return hit.0 + 1
        }
        guard section.lowercased() == "errands" else { throw Failure() }
        let at = try tail(lines, block(lines))
        lines.insert("## Errands #personal", at: at)
        return at + 1
    }

    struct Gone: LocalizedError {
        let section: String
        var errorDescription: String? { "\"\(section)\" is no longer in today's tasks. Your last edit was not saved." }
    }

    struct Twin: LocalizedError {
        let task: String
        let home: String
        var errorDescription: String? { "\"\(task)\" is already in \(home)." }
    }

    struct Benched: LocalizedError {
        let task: String
        let section: String
        var errorDescription: String? { "\"\(task)\" is already on the bench in \(section)." }
    }

    struct Lost: LocalizedError {
        let task: String
        var errorDescription: String? { "\"\(task)\" was changed or deleted elsewhere." }
    }

    static func heading(_ text: String, _ section: String) -> String? {
        let lines = split(text)
        return (try? find(lines, section)).map { lines[$0.0] }
    }

    static func body(_ text: String, _ section: String) -> String? {
        let lines = split(text)
        return (try? find(lines, section)).map { lines[($0.0 + 1)..<tail(lines, $0)].joined(separator: "\n") }
    }

    static func fill(_ text: String, _ section: String, _ body: String, like head: String? = nil) throws -> String {
        var lines = split(text), new = split(body)
        while let last = new.last, blank(last) { new.removeLast() }
        if let hit = try find(lines, section) {
            lines.replaceSubrange((hit.0 + 1)..<tail(lines, hit), with: new)
        } else if let head {
            while let last = lines.last, blank(last) { lines.removeLast() }
            lines += ["", head] + new + [""]
        } else if section.lowercased() == "errands" {
            let at = try tail(lines, block(lines))
            lines.insert(contentsOf: ["## Errands #personal"] + new, at: at)
        } else {
            throw Gone(section: section)
        }
        return lines.joined(separator: "\n")
    }

    static func visible(_ body: String, keep: Set<String>) -> String {
        let lines = split(body)
        let rows = tasks(lines, -1, lines.count)
        var drop = Set<Int>()
        for n in rows.indices where rows[n].task.depth == 0 && rows[n].task.done && !keep.contains(rows[n].task.text) {
            let kids = under(rows, n)
            guard kids.allSatisfy({ $0.task.done }) else { continue }
            drop.insert(rows[n].line)
            drop.formUnion(kids.map { $0.line })
        }
        return lines.indices.filter { !drop.contains($0) }.map { lines[$0] }.joined(separator: "\n")
    }

    static func clean(_ body: String) -> String {
        var lines = split(body)
        for i in lines.indices.reversed() {
            let last = i == lines.count - 1
            if blank(lines[i]) ? last : lines[i].wholeMatch(of: hollow) != nil && (last || indent(lines[i + 1]).count <= indent(lines[i]).count) {
                lines.remove(at: i)
            }
        }
        return lines.map { $0.hasPrefix("# ") || $0.hasPrefix("## ") ? " " + $0 : $0 }.joined(separator: "\n")
    }

    static func addTask(_ text: String, _ task: String, to section: String = "Errands", last: Bool = false) throws -> (text: String, changed: Bool) {
        let item = squeeze(task)
        guard !item.isEmpty else { throw Failure() }
        var lines = split(text)
        if let hit = try find(lines, section),
           tasks(lines, hit.0, hit.1).contains(where: { $0.task.depth == 0 && $0.task.text.lowercased() == item.lowercased() }) {
            return (text, false)
        }
        var at = try slot(&lines, section, top: true)
        if last, let hit = try find(lines, section), let end = tasks(lines, hit.0, hit.1).last { at = end.line + 1 }
        lines.insert("- [ ] " + item, at: at)
        return (lines.joined(separator: "\n"), true)
    }

    private static func addSubtask(_ text: String, _ parent: String, _ task: String, _ last: Bool) throws -> String {
        let item = squeeze(task)
        var lines = split(text)
        for (head, stop) in try sections(lines, block(lines)) {
            let name = nameTag(lines[head]).name
            let rows = tasks(lines, head, stop)
            guard let n = rows.firstIndex(where: { labelOf(name, $0.task) == parent }) else { continue }
            let top = rows[n]
            if !under(rows, n).contains(where: { $0.task.depth == top.task.depth + 1 && $0.task.text.lowercased() == item.lowercased() }) {
                let at = last ? rows[n + under(rows, n).count].line + 1 : top.line + 1
                lines.insert("\(indent(lines[top.line]))  - [ ] \(item)", at: at)
            }
            return lines.joined(separator: "\n")
        }
        throw Failure()
    }

    private static func flip(_ lines: inout [String], _ i: Int, _ done: Bool) {
        let line = lines[i]
        let k = line.index(line.startIndex, offsetBy: indent(line).count + 3)
        lines[i].replaceSubrange(k...k, with: done ? "x" : " ")
    }

    private static func span(_ lines: [String], _ label: String) throws -> Span? {
        for (head, stop) in try sections(lines, block(lines)) {
            let name = nameTag(lines[head]).name
            let rows = tasks(lines, head, stop)
            if let n = rows.firstIndex(where: { labelOf(name, $0.task) == label }) {
                return (rows[n].line, rows[n + under(rows, n).count].line + 1, name)
            }
        }
        return nil
    }

    private static func renameTask(_ text: String, _ args: [String]) throws -> String {
        var lines = split(text)
        if args.count > 1, let s = try span(lines, args[0]) {
            lines[s.start] = String(lines[s.start].prefix(indent(lines[s.start]).count + 6)) + squeeze(args[1])
        }
        return lines.joined(separator: "\n")
    }

    private static func removeLabels(_ text: String, _ args: [String]) throws -> String {
        var lines = split(text)
        for label in args {
            if let s = try span(lines, label) { lines.removeSubrange(s.start..<s.end) }
        }
        return lines.joined(separator: "\n")
    }

    private static func orderTasks(_ text: String, _ args: [String]) throws -> String {
        let lines = split(text)
        var spans: [Span] = []
        for label in args {
            if let s = try span(lines, label), !spans.contains(where: { $0.start == s.start }) { spans.append(s) }
        }
        let slots = spans.sorted { $0.start < $1.start }
        guard zip(slots, slots.dropFirst()).allSatisfy({ $0.end <= $1.start }) else { return text }
        var out: [String] = []
        var at = 0
        for (slot, span) in zip(slots, spans) {
            out += lines[at..<slot.start] + lines[span.start..<span.end]
            at = slot.end
        }
        return (out + lines[at...]).joined(separator: "\n")
    }

    private static func cut(_ lines: inout [String], _ start: Int, _ end: Int) -> [String] {
        let k = indent(lines[start]).count
        let part = lines[start..<end].map { String($0.dropFirst(k)) }
        lines.removeSubrange(start..<end)
        return part
    }

    private static func moveTask(_ text: String, _ args: [String]) throws -> String {
        var lines = split(text)
        guard args.count > 1, let s = try span(lines, args[0]), s.name.lowercased() != args[1].lowercased() else { return text }
        let part = cut(&lines, s.start, s.end)
        let at = try slot(&lines, args[1])
        lines.insert(contentsOf: part, at: at)
        return lines.joined(separator: "\n")
    }

    private static func promoteTasks(_ text: String, _ args: [String]) throws -> String {
        var lines = split(text)
        for label in args {
            for (head, stop) in try sections(lines, block(lines)) {
                let name = nameTag(lines[head]).name
                let rows = tasks(lines, head, stop)
                guard let n = rows.firstIndex(where: { labelOf(name, $0.task) == label }) else { continue }
                if let up = rows[..<n].lastIndex(where: { $0.task.depth < rows[n].task.depth }) {
                    let last = rows[up + under(rows, up).count].line + 1
                    let lead = indent(lines[rows[up].line])
                    let part = cut(&lines, rows[n].line, rows[n + under(rows, n).count].line + 1).map { lead + $0 }
                    lines.insert(contentsOf: part, at: last - part.count)
                }
                break
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func nestTasks(_ text: String, _ args: [String]) throws -> String {
        var lines = split(text)
        for label in args.dropFirst() {
            guard let home = try span(lines, args[0]), let s = try span(lines, label),
                  !(s.start <= home.start && home.start < s.end) else { continue }
            let lead = indent(lines[home.start]) + "  "
            let part = cut(&lines, s.start, s.end).map { lead + $0 }
            lines.insert(contentsOf: part, at: home.end - (s.start < home.end ? part.count : 0))
        }
        return lines.joined(separator: "\n")
    }

    private static func benchTasks(_ text: String, _ bench: String, _ args: [String]) throws -> (String, String) {
        var lines = split(text), shelf = split(bench)
        for label in args {
            guard let s = try span(lines, label) else { continue }
            let head = lines[..<s.start].last { $0.hasPrefix("## ") }!
            let part = cut(&lines, s.start, s.end)
            let at: Int
            if let hit = try find(shelf, s.name) {
                at = hit.0 + 1
            } else {
                while let last = shelf.last, blank(last) { shelf.removeLast() }
                shelf += ["", head, ""]
                at = shelf.count - 1
            }
            shelf.insert(contentsOf: part, at: at)
        }
        return (lines.joined(separator: "\n"), shelf.joined(separator: "\n"))
    }

    private static func unbenchTask(_ text: String, _ bench: String, _ args: [String]) throws -> (String, String) {
        var lines = split(text), shelf = split(bench)
        guard args.count > 1, let s = try span(shelf, args[0]) else { return (text, bench) }
        let at = try slot(&lines, args[1])
        lines.insert(contentsOf: cut(&shelf, s.start, s.end), at: at)
        return (lines.joined(separator: "\n"), shelf.joined(separator: "\n"))
    }

    private static func benched(_ bench: String) throws -> [Snapshot.Section] {
        try readDay(bench).sections.filter { !$0.tasks.isEmpty }.map { Snapshot.Section(name: $0.name, tasks: items($0.name, $0.tasks)) }
    }

    private static func box(_ line: String) -> String {
        if blank(line) || line.hasPrefix("# ") || line.hasPrefix("## ") || line.wholeMatch(of: taskLine) != nil { return line }
        let lead = indent(line), rest = line.dropFirst(lead.count)
        if rest == "- [ ]" || rest == "- [x]" { return line }
        return lead + "- [ ] " + (rest.hasPrefix("- ") ? rest.dropFirst(2) : rest)
    }

    static func boxed(_ text: String) -> String { split(text).map(box).joined(separator: "\n") }

    static func plain(_ text: String) -> String { text.replacing(boxedLine) { "\($0.1)- " } }

    private static func listed(_ lists: String) throws -> [Snapshot.Section] {
        try readDay(lists).sections.map { Snapshot.Section(name: $0.name, tasks: items($0.name, $0.tasks), list: true) }
    }

    private static func newSection(_ text: String, _ lists: String, _ args: [String]) throws -> (String, String) {
        guard args.count > 1 else { return (text, lists) }
        let name = squeeze(args[0]), kind = args[1].lowercased()
        var pad = split(text), shelf = split(lists)
        guard ["list", "personal", "work", "both"].contains(kind), try find(pad, name) == nil, try find(shelf, name) == nil else {
            return (text, lists)
        }
        if kind == "list" {
            guard name.lowercased() != "errands" else { return (text, lists) }
            shelf.insert("## \(name)", at: try tail(shelf, block(shelf)))
            return (text, shelf.joined(separator: "\n"))
        }
        pad.insert("## \(name) #\(kind)", at: try tail(pad, block(pad)))
        return (pad.joined(separator: "\n"), lists)
    }

    private static func retitle(_ text: String, from old: String, to new: String) throws -> String {
        var lines = split(text)
        for (head, _) in try sections(lines, block(lines)) {
            let (name, tag) = nameTag(lines[head])
            if name.lowercased() == old { lines[head] = tag.isEmpty ? "## \(new)" : "## \(new) #\(tag)" }
        }
        return lines.joined(separator: "\n")
    }

    private static func retitle(_ text: String, _ bench: String, _ lists: String, _ args: [String]) throws -> (String, String, String) {
        guard args.count > 1 else { return (text, bench, lists) }
        let old = args[0].lowercased(), new = squeeze(args[1])
        if old == "errands" || new.lowercased() == "errands" { return (text, bench, lists) }
        if new.lowercased() != old, try [text, bench, lists].contains(where: { try find(split($0), new) != nil }) {
            return (text, bench, lists)
        }
        return (try retitle(text, from: old, to: new), try retitle(bench, from: old, to: new), try retitle(lists, from: old, to: new))
    }

    private static func regroup(_ text: String, _ args: [String]) throws -> String {
        guard args.count > 1 else { return text }
        let key = args[0].lowercased(), tag = args[1].lowercased()
        guard key != "errands", ["personal", "work", "both"].contains(tag) else { return text }
        var lines = split(text)
        for (head, _) in try sections(lines, block(lines)) {
            let name = nameTag(lines[head]).name
            if name.lowercased() == key { lines[head] = "## \(name) #\(tag)" }
        }
        return lines.joined(separator: "\n")
    }

    static func seed(_ text: String, on date: Date) -> String {
        let head = day(date)
        let lines = split(text)
        guard let (start, end) = try? block(lines) else { return "# \(head)\n" + text }
        let first = lines[start..<end].firstIndex { $0.hasPrefix("## ") } ?? end
        var part = Array(lines[start..<first]) + lines[first..<end].map(box)
        if strip(lines[start].dropFirst(2)) == head { return (lines[..<start] + part + lines[end...]).joined(separator: "\n") }
        let rows = tasks(part, 0, part.count)
        var drop = Set<Int>()
        for n in rows.indices where rows[n].task.done {
            if under(rows, n).allSatisfy({ $0.task.done }) { drop.insert(rows[n].line) } else { flip(&part, rows[n].line, false) }
        }
        var new = ["# " + head] + part.indices.dropFirst().filter { !drop.contains($0) }.map { part[$0] }
        while let last = new.last, blank(last) { new.removeLast() }
        return (lines[..<start] + new + [""] + lines[start...]).joined(separator: "\n")
    }

    static func cutDay(_ text: String) -> (block: String, rest: String) {
        let lines = split(text)
        guard let (start, end) = try? block(lines) else { return ("", text) }
        return (lines[start..<end].joined(separator: "\n"), (lines[..<start] + lines[end...]).joined(separator: "\n"))
    }

    private static func tagged(_ tag: String, _ name: String) -> Bool {
        let t = tag.lowercased(), n = name.lowercased()
        return t == n || n.split(whereSeparator: \.isWhitespace).contains { $0 == t }
    }

    private static func digits(_ s: Substring) -> Bool {
        s.unicodeScalars.allSatisfy { $0.properties.numericType == .decimal || $0.properties.numericType == .digit }
    }

    static func route(_ text: String, _ raw: String) throws -> (section: String, task: String) {
        let item = squeeze(raw)
        if let m = item.wholeMatch(of: hashtag), !digits(m.2) {
            let names = try readDay(text).sections.map(\.name)
            if let hit = (names + ["Errands"]).first(where: { tagged(String(m.2), $0) }) { return (hit, String(m.1)) }
        }
        return ("Errands", item)
    }

    private static func items(_ section: String, _ list: [Task]) -> [Snapshot.Item] {
        list.map { Snapshot.Item(text: $0.text, done: $0.done, depth: $0.depth, label: labelOf(section, $0)) }
    }

    static func labels(_ text: String, done: Bool = false) throws -> [String: Int] {
        let lines = split(text)
        var out: [String: Int] = [:]
        for (head, stop) in try sections(lines, block(lines)) {
            let name = nameTag(lines[head]).name
            for (i, t) in tasks(lines, head, stop) where t.done == done {
                let label = labelOf(name, t)
                if out[label] == nil { out[label] = i }
            }
        }
        return out
    }

    static func groups(_ parts: [Section]) -> [(group: String, names: [String])] {
        var out: [(group: String, names: [String])] = [("Personal", ["Errands"]), ("Work", [])]
        for s in parts {
            for g in out.indices where [out[g].group.lowercased(), "both", ""].contains(s.tag)
                && !out[g].names.contains(where: { $0.lowercased() == s.name.lowercased() }) {
                out[g].names.append(s.name)
            }
        }
        return out.filter { !$0.names.isEmpty }
    }

    static func snapshot(_ files: Files) -> Snapshot {
        guard let (title, parts) = try? readDay(files.pad) else { return Snapshot(day: "", groups: []) }
        var first: [String: Section] = [:]
        for s in parts where first[s.name.lowercased()] == nil { first[s.name.lowercased()] = s }
        return Snapshot(
            day: title,
            groups: groups(parts).map { group, names in
                Snapshot.Group(name: group, sections: names.map { Snapshot.Section(name: $0, tasks: items($0, first[$0.lowercased()]?.tasks ?? [])) })
            },
            bench: (try? benched(files.bench)) ?? [],
            lists: (try? listed(files.lists)) ?? []
        )
    }

    private static func finished(_ list: [Task]) -> [Task] {
        let rows = list.enumerated().map { (line: $0, task: $1) }
        return rows.indices.filter { rows[$0].task.done || under(rows, $0).contains { $0.task.done } }.map { rows[$0].task }
    }

    static func history(_ files: [(file: String, text: String)], days: Int, open: Bool = false) -> [Day] {
        var out: [Day] = []
        for (file, text) in files {
            let lines = split(text)
            let starts = lines.indices.filter { lines[$0].hasPrefix("# ") }
            for (n, (a, b)) in zip(starts, starts.dropFirst() + [lines.count]).enumerated() {
                let (title, parts) = parse(lines, a, b)
                var seen = Set<String>()
                let kept = parts.filter { seen.insert($0.name.lowercased()).inserted }.compactMap { s -> Snapshot.Section? in
                    let shown = open ? s.tasks : finished(s.tasks)
                    return shown.isEmpty ? nil : Snapshot.Section(name: s.name, tasks: items(s.name, shown))
                }
                out.append(Day(day: title, sections: kept, spot: .init(file: file, back: starts.count - 1 - n, day: title)))
            }
        }
        var left = days
        return Array(out.dropFirst().filter { !$0.sections.isEmpty }.prefix { day in
            defer { if day.sections.contains(where: { $0.tasks.contains(where: \.done) }) { left -= 1 } }
            return left > 0
        })
    }

    struct Changed: LocalizedError {
        let day: String
        var errorDescription: String? { "The file for \(day) changed. Nothing was saved. Try again." }
    }

    static func patch(_ text: String, _ spot: Day.Spot, _ request: String) throws -> String {
        let lines = split(text)
        let starts = lines.indices.filter { lines[$0].hasPrefix("# ") }
        let n = starts.count - 1 - spot.back
        guard starts.indices.contains(n), strip(lines[starts[n]].dropFirst(2)) == spot.day else { throw Changed(day: spot.day) }
        let end = n + 1 < starts.count ? starts[n + 1] : lines.count
        let block = apply(request, to: Files(pad: lines[starts[n]..<end].joined(separator: "\n"))).pad
        return (lines[..<starts[n]] + [block] + lines[end...]).joined(separator: "\n")
    }

    static func has(_ files: Files, _ label: String) throws -> Bool {
        try [files.pad, files.bench].contains { try span(split($0), label) != nil }
    }

    static func patch(_ files: Files, _ item: Snapshot.Item, _ request: String) throws -> Files {
        let lines = split(files.lists)
        guard let s = try span(lines, item.label) else { throw Lost(task: item.text) }
        let part = Files(pad: "", lists: (["# Lists", "## " + s.name] + lines[s.start..<s.end]).joined(separator: "\n"))
        var out = files
        out.lists = (lines[..<s.start] + split(apply(request, to: part).lists).dropFirst(2) + lines[s.end...]).joined(separator: "\n")
        return out
    }

    private static func tick(_ text: String, _ args: [String], _ done: Bool) throws -> String {
        var lines = split(text)
        let found = try labels(text, done: !done)
        for label in args {
            if let i = found[label] { flip(&lines, i, done) }
        }
        return lines.joined(separator: "\n")
    }

    private static func add(_ text: String, _ lists: String, _ args: [String], _ last: Bool) throws -> (String, String) {
        var text = text, lists = lists
        if let name = args.first, try find(split(text), name) == nil, try find(split(lists), name) != nil {
            for raw in args.dropFirst() { lists = try addTask(lists, raw, to: name, last: last).text }
            return (text, lists)
        }
        for raw in args.dropFirst() {
            if let r = try? addTask(text, raw, to: args[0], last: last) { text = r.text } else { text = try addTask(text, raw).text }
        }
        return (text, lists)
    }

    private static func edit(_ head: String) -> ((String, [String]) throws -> String)? {
        switch head {
        case "rename": renameTask
        case "rm": removeLabels
        case "order": orderTasks
        case "move": moveTask
        case "promote": promoteTasks
        case "nest": nestTasks
        default: nil
        }
    }

    private static func step(_ files: Files, _ lines: [String]) throws -> Files {
        var f = files
        let head = lines[0].lowercased(), args = Array(lines.dropFirst())
        let last = head.hasSuffix(" last")
        switch head {
        case "bench":
            if let r = try? benchTasks(f.pad, f.bench, args) { (f.pad, f.bench) = r }
        case "unbench":
            if let r = try? unbenchTask(f.pad, f.bench, args) { (f.pad, f.bench) = r }
        case "section":
            (f.pad, f.lists) = try newSection(f.pad, f.lists, args)
        case "retitle":
            (f.pad, f.bench, f.lists) = try retitle(f.pad, f.bench, f.lists, args)
        case "regroup":
            f.pad = try regroup(f.pad, args)
            f.bench = try regroup(f.bench, args)
        case "tick", "untick":
            f.pad = try tick(f.pad, args, head == "tick")
            f.bench = try tick(f.bench, args, head == "tick")
        case "add", "add last":
            (f.pad, f.lists) = try add(f.pad, f.lists, args, last)
        case "sub", "sub last":
            for raw in lines.dropFirst(2) {
                if let t = try? addSubtask(f.pad, lines[1], raw, last) {
                    f.pad = t
                } else if let b = try? addSubtask(f.bench, lines[1], raw, last) {
                    f.bench = b
                } else if let l = try? addSubtask(f.lists, lines[1], raw, last) {
                    f.lists = l
                } else {
                    f.pad = try addTask(f.pad, raw).text
                }
            }
        default:
            if let run = edit(head) {
                f.pad = (try? run(f.pad, args)) ?? f.pad
                if head != "move" {
                    f.bench = try run(f.bench, args)
                    f.lists = try run(f.lists, args)
                }
            } else {
                for raw in lines {
                    let (section, task) = try route(f.pad, raw)
                    f.pad = try addTask(f.pad, task, to: section).text
                }
            }
        }
        return f
    }

    static func apply(_ request: String, to files: Files) -> Files {
        var out = files
        let lines = request.split(whereSeparator: \.isNewline).map { strip($0) }.filter { !$0.isEmpty }
        for part in lines.split(separator: Request.divider) {
            out = (try? step(out, Array(part))) ?? out
        }
        return out
    }

    private static func chunks(_ lines: [String]) -> [Chunk] {
        let starts = lines.indices.filter { lines[$0].hasPrefix("# ") }
        return zip(starts, starts.dropFirst() + [lines.count]).map {
            Chunk(key: strip(lines[$0].dropFirst(2)).lowercased(), start: $0, end: $1)
        }
    }

    private static func siblings(_ rows: [Row], of parent: Int?) -> [Row] {
        var stack: [Row] = []
        var out: [Row] = []
        for r in rows {
            while let last = stack.last, last.task.depth >= r.task.depth { stack.removeLast() }
            if stack.last?.line == parent { out.append(r) }
            stack.append(r)
        }
        return out
    }

    private static func mergeSection(_ o: inout [String], _ head: Int, _ stop: Int, _ t: [String], _ theirs: [Row]) {
        var stop = stop
        var rows = tasks(o, head, stop)
        var path: [(depth: Int, line: Int)] = []
        var skip: Int?
        for (n, entry) in theirs.enumerated() {
            let (i, task) = entry
            if let s = skip, task.depth > s { continue }
            skip = nil
            path.removeAll { $0.depth >= task.depth }
            let parent = path.last?.line
            if let m = siblings(rows, of: parent).first(where: { $0.task.text.lowercased() == task.text.lowercased() }) {
                if task.done && !m.task.done {
                    flip(&o, m.line, true)
                    rows = tasks(o, head, stop)
                }
                path.append((task.depth, m.line))
                continue
            }
            let k = indent(t[i]).count
            let lead = parent.map { indent(o[$0]) + "  " } ?? ""
            let part = t[i..<theirs[n + under(theirs, n).count].line + 1].map { lead + $0.dropFirst(k) }
            let at: Int
            if let p = parent, let pn = rows.firstIndex(where: { $0.line == p }) {
                at = rows[pn + under(rows, pn).count].line + 1
            } else {
                at = (rows.last?.line ?? head) + 1
            }
            o.insert(contentsOf: part, at: at)
            stop += part.count
            rows = tasks(o, head, stop)
            skip = task.depth
        }
    }

    private static func mergeDay(_ o: inout [String], _ start: Int, _ t: [String], _ theirs: Chunk) {
        for st in sections(t, (theirs.start, theirs.end)) {
            let key = nameTag(t[st.0]).name.lowercased()
            let end = ((start + 1)..<o.count).first { o[$0].hasPrefix("# ") } ?? o.count
            if let so = sections(o, (start, end)).first(where: { nameTag(o[$0.0]).name.lowercased() == key }) {
                mergeSection(&o, so.0, so.1, t, tasks(t, st.0, st.1))
            } else {
                var part = Array(t[st.0..<st.1])
                while let last = part.last, blank(last) { part.removeLast() }
                o.insert(contentsOf: part, at: tail(o, (start, end)))
            }
        }
    }

    static func merge(_ ours: String, _ theirs: String) -> String {
        if ours == theirs { return ours }
        var o = ours.isEmpty ? [] : split(ours)
        let t = split(theirs)
        let days = chunks(t)
        for (n, bt) in days.enumerated() {
            let mine = chunks(o)
            if let bo = mine.first(where: { $0.key == bt.key }) {
                mergeDay(&o, bo.start, t, bt)
            } else {
                let next = days[(n + 1)...].lazy.compactMap { later in mine.first { $0.key == later.key } }.first
                o.insert(contentsOf: t[bt.start..<bt.end], at: next?.start ?? o.count)
            }
        }
        return o.joined(separator: "\n")
    }

    private struct Node: Equatable {
        var line: String
        var kids: [Node]
        var name: String { strip(plain(line)) }
        var lines: [String] { [line] + kids.flatMap(\.lines) }
    }

    private static func nodes(_ lines: ArraySlice<String>) -> [Node] {
        var out: [Node] = [], at = lines.startIndex
        while at < lines.endIndex {
            let depth = indent(lines[at]).count
            let run: ArraySlice<String> = blank(lines[at]) ? [] : lines[(at + 1)...].prefix { blank($0) || indent($0).count > depth }
            let end = (run.lastIndex { !blank($0) } ?? at) + 1
            out.append(Node(line: lines[at], kids: nodes(lines[(at + 1)..<end])))
            at = end
        }
        return out
    }

    private static func pairs(_ old: [Node], _ new: [Node]) -> [Int: Int] {
        let a = old.map(\.name), b = new.map(\.name), w = new.count + 1
        func score(_ i: Int, _ j: Int) -> Int {
            a[i] != b[j] ? 0 : 2 + (old[i].line == new[j].line ? 1 : 0) + (old[i].kids == new[j].kids ? 1 : 0)
        }
        var best = [Int](repeating: 0, count: (old.count + 1) * w)
        for i in old.indices.reversed() {
            for j in new.indices.reversed() {
                let s = score(i, j)
                best[i * w + j] = max(best[(i + 1) * w + j], best[i * w + j + 1], s > 0 ? s + best[(i + 1) * w + j + 1] : 0)
            }
        }
        var out: [Int: Int] = [:], i = 0, j = 0
        while i < old.count, j < new.count {
            if best[i * w + j] == best[(i + 1) * w + j] {
                i += 1
            } else if best[i * w + j] == best[i * w + j + 1] {
                j += 1
            } else {
                out[i] = j
                i += 1
                j += 1
            }
        }
        return out
    }

    private static func rebase(_ base: [Node], _ mine: [Node], _ theirs: [Node]) -> [Node] {
        if mine == base || mine == theirs { return theirs }
        if theirs == base { return mine }
        let inMine = pairs(base, mine), inTheirs = pairs(base, theirs)
        var out: [Node] = [], ours: [Node] = [], other: [Node] = [], at = (m: 0, t: 0)
        func flush() {
            for node in ours {
                let twin = other.firstIndex { $0.line == node.line }.map { other.remove(at: $0) }
                out.append(Node(line: node.line, kids: rebase([], node.kids, twin?.kids ?? [])))
            }
            out += other
            (ours, other) = ([], [])
        }
        for (i, was) in base.enumerated() {
            let j = inMine[i], k = inTheirs[i]
            if let j {
                ours += mine[at.m..<j]
                at.m = j + 1
            }
            if let k {
                other += theirs[at.t..<k]
                at.t = k + 1
            }
            if let j, let k {
                flush()
                let a = mine[j], b = theirs[k]
                out.append(Node(line: a.line == was.line ? b.line : a.line, kids: rebase(was.kids, a.kids, b.kids)))
            } else if let j, mine[j] != was {
                ours.append(mine[j])
            } else if let k, theirs[k] != was {
                other.append(theirs[k])
            }
        }
        ours += mine[at.m...]
        other += theirs[at.t...]
        flush()
        return out
    }

    static func rebase(_ base: String, mine: String, theirs: String) -> String {
        if mine == base || mine == theirs { return theirs }
        if theirs == base { return mine }
        func tree(_ text: String) -> [Node] { text.isEmpty ? [] : nodes(split(text)[...]) }
        return rebase(tree(base), tree(mine), tree(theirs)).flatMap(\.lines).joined(separator: "\n")
    }

    struct Missing: LocalizedError {
        let section: String
        let task: String
        var errorDescription: String? { "no task \"\(task)\" in \"## \(section)\"" }
    }

    static func pick(_ verb: String, _ pairs: [(section: String, task: String)], in text: String) throws -> (text: String, count: Int) {
        func hits(_ text: String, _ pair: (section: String, task: String)) throws -> [(done: Bool, label: String)] {
            let home = try readDay(text).sections.first { $0.name.lowercased() == pair.section.lowercased() }
            return home.map { s in s.tasks.filter { $0.text == pair.task }.map { ($0.done, labelOf(s.name, $0)) } } ?? []
        }
        func size(_ text: String) throws -> Int { try readDay(text).sections.reduce(0) { $0 + $1.tasks.count } }
        for pair in pairs where try hits(text, pair).isEmpty { throw Missing(section: pair.section, task: pair.task) }
        var out = text, count = 0
        for pair in pairs {
            let found = try hits(out, pair)
            if verb == "rm" {
                guard let hit = found.first else { continue }
                let next = try removeLabels(out, [hit.label])
                count += try size(out) - size(next)
                out = next
            } else if let hit = found.first(where: { $0.done != (verb == "tick") }) {
                out = try tick(out, [hit.label], verb == "tick")
                count += 1
            }
        }
        return (out, count)
    }
}
