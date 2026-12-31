import Testing
@testable import Daypad

struct OutlineTests {
    let bar = Outline.divider

    private func run(_ lines: [String], _ edit: Outline.Edit?) -> [String]? {
        edit.map { edit in
            var out = lines
            out.replaceSubrange(edit.rows, with: edit.lines)
            return out
        }
    }

    @Test func blocksAndFolds() {
        let lines = ["- [ ] a", "  - [ ] b", "    - [ ] c", bar, "- [ ] d"]
        #expect(Outline.block(lines, 0) == 0..<3)
        let folds = Outline.folds(lines)
        #expect(folds.map(\.head) == [0, 1])
        #expect(folds.map(\.last) == [2, 2])
        #expect(Outline.hidden(folds, []) == [])
        #expect(Outline.hidden(folds, [folds[0].key]) == [0...2])
    }

    @Test func below() {
        let lines = ["- [ ] a", "  - [ ] b", "note", "", bar, "- [ ] z"]
        func added(_ at: Int, _ line: String) -> [String] {
            var out = lines
            out.insert(line, at: at)
            return out
        }
        #expect(run(lines, Outline.below(lines, 0)) == added(2, "- [ ] "))
        #expect(run(lines, Outline.below(lines, 0, inside: true)) == added(2, "  - [ ] "))
        #expect(run(lines, Outline.below(lines, 2)) == added(3, "- [ ] "))
        #expect(run(lines, Outline.below(lines, 3, inside: true)) == added(4, "- [ ] "))
        #expect(run(lines, Outline.below(lines, 4)) == added(5, "- [ ] "))
        #expect(Outline.below(lines, 0)?.caret == 2)
        #expect(run(["- a"], Outline.below(["- a"], 0, boxes: false)) == ["- a", "- "])
    }

    @Test func nestAndPromote() {
        let flat = ["- [ ] a", "- [ ] b", "  - [ ] c"]
        #expect(run(flat, Outline.nest(flat, 1)) == ["- [ ] a", "  - [ ] b", "    - [ ] c"])
        let tree = ["- [ ] a", "  - [ ] b", "  - [ ] c"]
        #expect(Outline.nest(tree, 0) == nil)
        #expect(Outline.nest(tree, 1) == nil)
        #expect(Outline.nest(["- [ ] a", bar, "- [ ] b"], 2) == nil)
        #expect(Outline.nest(["- [ ] a", "note"], 1) == nil)
        #expect(run(tree, Outline.promote(tree, 1)) == ["- [ ] a", "  - [ ] c", "- [ ] b"])
        #expect(Outline.promote(tree, 1)?.caret == 2)
        #expect(Outline.promote(tree, 0) == nil)
    }

    @Test func move() {
        let lines = ["- [ ] a", "  - [ ] b", "  - [ ] c", "- [ ] d"]
        #expect(run(lines, Outline.move(lines, 0, by: 1)) == ["- [ ] d", "- [ ] a", "  - [ ] b", "  - [ ] c"])
        #expect(run(lines, Outline.move(lines, 2, by: -1)) == ["- [ ] a", "  - [ ] c", "  - [ ] b", "- [ ] d"])
        #expect(Outline.move(lines, 0, by: -1) == nil)
        #expect(Outline.move(lines, 3, by: 1) == nil)
        #expect(Outline.move(lines, 1, by: -1) == nil)
        #expect(Outline.move(lines, 2, by: 1) == nil)
        let split = ["- [ ] a", bar, "- [ ] b"]
        #expect(run(split, Outline.move(split, 0, by: 1)) == [bar, "- [ ] a", "- [ ] b"])
        #expect(run(split, Outline.move(split, 2, by: -1)) == ["- [ ] a", "- [ ] b", bar])
        #expect(Outline.move(split, 1, by: 1) == nil)
    }

    @Test func top() {
        let lines = ["- [ ] a", "- [ ] b", "  - [ ] c"]
        #expect(run(lines, Outline.top(lines, 1)) == ["- [ ] b", "  - [ ] c", "- [ ] a"])
        #expect(Outline.top(lines, 0) == nil)
        #expect(Outline.top(lines, 2) == nil)
        let split = ["- [ ] a", bar, "- [ ] b", "- [ ] c"]
        #expect(run(split, Outline.top(split, 3)) == ["- [ ] a", bar, "- [ ] c", "- [ ] b"])
        #expect(Outline.top(split, 2) == nil)
    }

    @Test func bench() {
        let plain = ["- [ ] a", "  - [ ] b", "- [ ] c"]
        #expect(run(plain, Outline.bench(plain, 0)) == ["- [ ] c", bar, "- [ ] a", "  - [ ] b"])
        #expect(Outline.bench(plain, 0)?.caret == 2)
        #expect(Outline.bench(plain, 1) == nil)
        let down = ["- [ ] a", "- [ ] c", bar, "- [ ] z"]
        #expect(run(down, Outline.bench(down, 0)) == ["- [ ] c", bar, "- [ ] a", "- [ ] z"])
        #expect(Outline.bench(down, 0)?.caret == 2)
        let up = ["- [ ] a", bar, "- [ ] y", "- [ ] z"]
        #expect(run(up, Outline.bench(up, 3)) == ["- [ ] a", "- [ ] z", bar, "- [ ] y"])
        #expect(Outline.bench(up, 3)?.caret == 1)
    }

    @Test func removeTickAndJoin() {
        let lines = ["- [ ] a", "  - [x] b", "  - [ ] c", "- [ ] d"]
        #expect(run(lines, Outline.remove(lines, 0)) == ["- [ ] d"])
        #expect(Outline.remove(lines, 3)?.caret == 2)
        #expect(Outline.remove([bar], 0) == nil)
        #expect(run(lines, Outline.tick(lines, 0)) == ["- [x] a", "  - [x] b", "  - [x] c", "- [ ] d"])
        let done = ["- [x] a", "  - [x] b"]
        #expect(run(done, Outline.tick(done, 0)) == ["- [ ] a", "  - [x] b"])
        #expect(run(["  note"], Outline.tick(["  note"], 0)) == ["  - [ ] note"])
        #expect(Outline.tick([bar], 0) == nil)
        let pair = ["- [ ] A", "  - [ ] B"]
        #expect(run(pair, Outline.join(pair, 1)) == ["- [ ] AB"])
        let split = ["- [ ] a", bar, "- [ ] b"]
        #expect(Outline.join(split, 0) == nil)
        #expect(Outline.join(split, 1) == nil)
        #expect(Outline.join(split, 2) == nil)
    }

    @Test func pasted() {
        let text = "  - [x] one\n    - two\n\n  three"
        #expect(Outline.pasted(text, indent: 2, boxes: true) == ["  - [x] one", "    - [ ] two", "  - [ ] three"])
        #expect(Outline.pasted(text, indent: 0, boxes: false) == ["- one", "  - two", "- three"])
    }

    @Test func mergeKeepsOneDivider() {
        let a = "- [ ] A", x = "- [ ] X", y = "- [ ] Y"
        let all = Pad.Page(tasks: [a, x, y].joined(separator: "\n")), one = Pad.Page(tasks: a), benched = Pad.Page(tasks: a, bench: x)
        #expect(Outline.merge((all, false), mine: [a, y, bar, x], theirs: (Pad.Page(tasks: a + "\n" + x, bench: y), true)) == [a, bar, x, y].joined(separator: "\n"))
        #expect(Outline.merge((one, false), mine: [a], theirs: (one, true)) == a + "\n" + bar)
        #expect(Outline.merge((benched, true), mine: [a, bar, x], theirs: (one, false)) == a)
        #expect(Outline.merge((one, true), mine: [a], theirs: (one, true)) == a + "\n" + bar)
        #expect(Outline.merge((one, true), mine: [a, "- [ ] ", bar, ""], theirs: (one, true)) == [a, "- [ ] ", bar, ""].joined(separator: "\n"))
    }

    @Test func spokenKeepsTheLength() {
        let pairs = [
            ("- [ ] Buy milk", "Open, Buy milk"), ("- [x] Buy milk", "Done, Buy milk"), ("  - [ ] Book hotel", "  Open, Book hotel"),
            ("- Eggs", "  Eggs"), (bar, "    Bench    "), ("a note", "a note"), ("- [ ]", "Open,"), ("- [x] Cake 👩‍👧 é", "Done, Cake 👩‍👧 é"),
        ]
        for (line, words) in pairs {
            #expect(Outline.spoken(line) == words)
            #expect(Outline.spoken(line).utf16.count == line.utf16.count)
        }
    }

    @Test func labelsMatchTheSnapshot() {
        let lines = ["- [ ] a", "  - [ ] same", "- [ ] same", "note", "  - [x] c", "    - [ ] e", bar, "  - [ ] d"]
        let snapshot = Pad.snapshot(Pad.Files(pad: "# Dec 1\n## S\n" + lines[..<6].joined(separator: "\n")))
        let expected = snapshot.groups.flatMap(\.sections).first { $0.name == "S" }?.tasks.map(\.label)
        #expect([0, 1, 2, 4, 5].compactMap { Outline.label(lines, $0, "S") } == expected)
        #expect(Outline.label(lines, 1, "S") == "same (S › a)")
        #expect(Outline.label(lines, 7, "S") == "d (S)")
        #expect(Outline.label(lines, 3, "S") == nil)
        #expect(Outline.label(lines, 6, "S") == nil)
    }
}
