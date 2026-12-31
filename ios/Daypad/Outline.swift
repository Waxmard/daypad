import Foundation

struct Fold: Equatable {
    let key: String
    let head: Int
    let last: Int
}

enum Outline {
    struct Edit: Equatable {
        let rows: Range<Int>
        let lines: [String]
        let caret: Int
    }

    static let divider = "--- Bench ---"

    static func page(_ lines: [String]) -> Pad.Page {
        let at = lines.firstIndex(of: divider) ?? lines.count
        return Pad.Page(tasks: lines[..<at].joined(separator: "\n"), bench: lines[min(at + 1, lines.count)...].joined(separator: "\n"))
    }

    static func whole(_ page: Pad.Page, line: Bool) -> String {
        guard line || !page.bench.isEmpty else { return page.tasks }
        return page.tasks + "\n" + divider + (page.bench.isEmpty ? "" : "\n" + page.bench)
    }

    static func merge(_ base: (page: Pad.Page, line: Bool), mine: [String], theirs: (page: Pad.Page, line: Bool)) -> String {
        if whole(base.page, line: base.line) == whole(theirs.page, line: theirs.line) {
            let lost = theirs.line && theirs.page.bench.isEmpty && !mine.contains(divider)
            return (lost ? mine + [divider] : mine).joined(separator: "\n")
        }
        let ours = page(mine)
        return whole(Pad.Page(
            tasks: Pad.rebase(base.page.tasks, mine: ours.tasks, theirs: theirs.page.tasks),
            bench: Pad.rebase(base.page.bench, mine: ours.bench, theirs: theirs.page.bench)
        ), line: theirs.line)
    }

    static func item(_ line: String) -> (indent: Int, box: Character?, text: Substring)? {
        let indent = line.prefix { $0 == " " }.count
        let rest = line.dropFirst(indent)
        guard rest.hasPrefix("- ") else { return nil }
        let body = rest.dropFirst(2)
        if body.count >= 3, body.first == "[", body.dropFirst(2).first == "]", body.count == 3 || body.dropFirst(3).first == " " {
            return (indent, body.dropFirst().first, body.dropFirst(4))
        }
        return (indent, nil, body)
    }

    static func spoken(_ line: String) -> String {
        if line == divider { return "    Bench    " }
        guard let task = item(line) else { return line }
        let lead = String(repeating: " ", count: task.indent)
        guard let box = task.box else { return lead + "  " + task.text }
        guard box == " " || box == "x" else { return line }
        return String((lead + (box == " " ? "Open, " : "Done, ") + task.text).prefix(line.count))
    }

    static func folds(_ lines: [String]) -> [Fold] {
        var path: [(indent: Int, key: String)] = [], seen: [String: Int] = [:]
        return lines.indices.compactMap { row -> Fold? in
            guard let task = item(lines[row]) else { return nil }
            path.removeAll { $0.indent >= task.indent }
            var key = "\(path.last?.key ?? "")\n\(task.text)"
            seen[key, default: 0] += 1
            if seen[key]! > 1 { key += "\n\(seen[key]!)" }
            path.append((task.indent, key))
            let end = block(lines, row).upperBound
            return end > row + 1 ? Fold(key: key, head: row, last: end - 1) : nil
        }
    }

    static func hidden(_ folds: [Fold], _ closed: Set<String>) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for f in folds where closed.contains(f.key) && f.head > (out.last?.upperBound ?? -1) {
            out.append(f.head...f.last)
        }
        return out
    }

    static func toggled(_ line: String) -> String? {
        guard let b = item(line) else { return nil }
        let lead = String(repeating: " ", count: b.indent) + "- "
        guard let box = b.box else { return lead + "[ ] " + b.text }
        return lead + (box == " " ? "[x]" : "[ ]") + line.dropFirst(b.indent + 5)
    }

    static func block(_ lines: [String], _ row: Int) -> Range<Int> {
        let depth = indent(lines[row])
        return row..<(lines[(row + 1)...].firstIndex { indent($0) <= depth } ?? lines.count)
    }

    static func below(_ lines: [String], _ row: Int, inside: Bool = false, boxes: Bool = true) -> Edit? {
        let task = item(lines[row])
        let at = task == nil ? row + 1 : block(lines, row).upperBound
        let lead = String(repeating: " ", count: task.map { $0.indent + (inside ? 2 : 0) } ?? 0)
        return Edit(rows: at..<at, lines: [lead + (boxes ? "- [ ] " : "- ")], caret: at)
    }

    static func nest(_ lines: [String], _ row: Int) -> Edit? {
        let depth = indent(lines[row])
        guard item(lines[row]) != nil, let prev = lines[..<row].lastIndex(where: { indent($0) <= depth }),
              indent(lines[prev]) == depth, item(lines[prev]) != nil else { return nil }
        let own = block(lines, row)
        return Edit(rows: own, lines: lines[own].map { "  " + $0 }, caret: row)
    }

    static func promote(_ lines: [String], _ row: Int) -> Edit? {
        let depth = indent(lines[row])
        guard item(lines[row]) != nil, depth >= 2 else { return nil }
        let own = block(lines, row)
        let end = lines[..<row].lastIndex { indent($0) < depth }.map { block(lines, $0).upperBound } ?? own.upperBound
        let rest = Array(lines[own.upperBound..<end])
        return Edit(rows: row..<end, lines: rest + lines[own].map { String($0.dropFirst(2)) }, caret: row + rest.count)
    }

    static func move(_ lines: [String], _ row: Int, by: Int) -> Edit? {
        guard lines[row] != divider else { return nil }
        let depth = indent(lines[row]), own = block(lines, row)
        if by < 0 {
            guard let prev = lines[..<row].lastIndex(where: { indent($0) <= depth }), indent(lines[prev]) == depth else { return nil }
            return Edit(rows: prev..<own.upperBound, lines: Array(lines[own]) + lines[prev..<row], caret: prev)
        }
        let next = own.upperBound
        guard next < lines.count, indent(lines[next]) == depth else { return nil }
        let other = block(lines, next)
        return Edit(rows: row..<other.upperBound, lines: Array(lines[other]) + lines[own], caret: row + other.count)
    }

    static func top(_ lines: [String], _ row: Int) -> Edit? {
        let start = lines[..<row].lastIndex(of: divider).map { $0 + 1 } ?? 0
        guard item(lines[row])?.indent == 0, row > start else { return nil }
        let own = block(lines, row)
        return Edit(rows: start..<own.upperBound, lines: Array(lines[own]) + lines[start..<row], caret: start)
    }

    static func bench(_ lines: [String], _ row: Int) -> Edit? {
        guard item(lines[row])?.indent == 0 else { return nil }
        let own = block(lines, row), part = Array(lines[own])
        guard let cut = lines.firstIndex(of: divider) else {
            let rest = Array(lines[own.upperBound...])
            return Edit(rows: row..<lines.count, lines: rest + [divider] + part, caret: row + rest.count + 1)
        }
        if row < cut {
            return Edit(rows: row..<(cut + 1), lines: Array(lines[own.upperBound...cut]) + part, caret: cut + 1 - part.count)
        }
        return Edit(rows: cut..<own.upperBound, lines: part + lines[cut..<row], caret: cut)
    }

    static func remove(_ lines: [String], _ row: Int) -> Edit? {
        guard lines[row] != divider else { return nil }
        let own = block(lines, row)
        return Edit(rows: own, lines: [], caret: max(0, min(row, lines.count - own.count - 1)))
    }

    static func tick(_ lines: [String], _ row: Int) -> Edit? {
        let line = lines[row]
        guard line != divider else { return nil }
        if item(line)?.box == " " {
            let own = block(lines, row)
            return Edit(rows: own, lines: lines[own].map { item($0)?.box == " " ? toggled($0)! : $0 }, caret: row)
        }
        let depth = indent(line)
        return Edit(rows: row..<(row + 1), lines: [toggled(line) ?? "\(line.prefix(depth))- [ ] \(line.dropFirst(depth))"], caret: row)
    }

    static func join(_ lines: [String], _ row: Int) -> Edit? {
        guard row > 0, lines[row] != divider, lines[row - 1] != divider else { return nil }
        let text = item(lines[row])?.text ?? lines[row].drop { $0 == " " }
        return Edit(rows: (row - 1)..<(row + 1), lines: [lines[row - 1] + text], caret: row - 1)
    }

    static func pasted(_ text: String, indent: Int, boxes: Bool) -> [String] {
        let rows = text.split(whereSeparator: \.isNewline).compactMap { line -> (indent: Int, body: Substring)? in
            let lead = line.prefix { $0 == " " || $0 == "\t" }, body = line.dropFirst(lead.count)
            return body.allSatisfy(\.isWhitespace) ? nil : (lead.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }, body)
        }
        let base = rows.map(\.indent).min() ?? 0
        return rows.map { row in
            let old = item(String(row.body))
            let mark = boxes ? "- [\(old?.box?.lowercased() == "x" ? "x" : " ")] " : "- "
            return "\(String(repeating: " ", count: indent + row.indent - base))\(mark)\(old?.text ?? row.body)"
        }
    }

    static func label(_ lines: [String], _ row: Int, _ section: String) -> String? {
        guard let own = task(lines[row]) else { return nil }
        let start = lines[..<row].lastIndex(of: divider) ?? 0
        var depth = own.depth, path: [String] = []
        for up in lines[start..<row].reversed().lazy.compactMap(task) where up.depth < depth {
            path.append(up.text)
            depth = up.depth
        }
        return Request.label(own.text, in: section, under: path.reversed().joined(separator: Request.arrow))
    }

    private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    private static func task(_ line: String) -> (depth: Int, text: String)? {
        guard let hit = item(line), hit.box == " " || hit.box == "x", line.dropFirst(hit.indent + 5).first == " " else { return nil }
        return (hit.indent / 2, hit.text.trimmingCharacters(in: .whitespaces))
    }
}
