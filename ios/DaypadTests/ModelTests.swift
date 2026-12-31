import CoreGraphics
import Foundation
import Testing
@testable import Daypad

private extension Snapshot {
    func sent(_ requests: [String]) -> Snapshot {
        func tag(_ name: String) -> String {
            let inGroup = { (group: String) in groups.first { $0.name == group }?.sections.contains { $0.name == name } == true }
            return inGroup("Personal") && inGroup("Work") ? "both" : inGroup("Work") ? "work" : "personal"
        }
        func render(_ section: Section, tagged: Bool) -> String {
            let rows = section.tasks.map { String(repeating: "  ", count: $0.depth) + "- [\($0.done ? "x" : " ")] \($0.text)\n" }
            return "## \(section.name)\(tagged ? " #\(tag(section.name))" : "")\n" + rows.joined()
        }
        var seen = Set<String>()
        let pad = groups.flatMap(\.sections).filter { seen.insert($0.name).inserted }
        var files = Pad.Files(
            pad: "# \(day)\n" + pad.map { render($0, tagged: true) }.joined(),
            bench: Pad.bench + (bench ?? []).map { render($0, tagged: true) }.joined(),
            lists: Pad.lists + (lists ?? []).map { render($0, tagged: false) }.joined()
        )
        for request in requests { files = Pad.apply(request, to: files) }
        return Pad.snapshot(files)
    }

    func section(_ name: String) -> Section? {
        (groups.flatMap(\.sections) + (bench ?? []) + (lists ?? [])).first { $0.name == name }
    }
}

struct ModelTests {
    let snap = Snapshot(day: "Dec 3", groups: [
        .init(name: "Personal", sections: [
            .init(name: "Errands", tasks: []),
            .init(name: "Daypad", tasks: [.init(text: "old", done: true, depth: 0, label: "old (Daypad)")]),
        ]),
        .init(name: "Work", sections: [
            .init(name: "proj", tasks: [
                .init(text: "w", done: false, depth: 0, label: "w (proj)"),
                .init(text: "sub", done: false, depth: 1, label: "sub (proj › w)"),
            ]),
        ]),
    ])

    @Test func rankedSectionsComeFirst() {
        #expect(ranked(["A", "B", "C"], ["C", "B", "A", "C"], by: { $0 }) == ["C", "B", "A"])
        let s = ["x", "y", "z"].map { Snapshot.Section(name: $0, tasks: []) }
        #expect(ranked(s, ["z", "gone", "x"], by: \.name).map(\.name) == ["z", "x", "y"])
        #expect(ranked(s, [], by: \.name).map(\.name) == ["x", "y", "z"])
        #expect(ranked(ranked(s, ["z"], by: \.name), ["y"], by: \.name).map(\.name) == ["y", "z", "x"])
        #expect(Day(day: "x", sections: s).sorted(by: ["z"]).sections.map(\.name) == ["z", "x", "y"])
        #expect(Prefs(colors: ["Errands": 2]).hue("Errands") == 2)
        #expect((0..<Prefs.hues).contains(Prefs().hue("Errands")) && Prefs().hue("Errands") == Prefs().hue("errands"))
    }

    @Test func onlyChangedSectionsCountAsEdited() {
        let old = Pad.Files(pad: "# D\n## A #work\n- [ ] a\n## B #work\n- [ ] b\n", bench: "# Bench\n\n## b #work\n- [ ] p\n", lists: "# Lists\n## L\n- [ ] one\n")
        func names(_ change: (inout Pad.Files) -> Void) -> [String] {
            var new = old
            change(&new)
            let now = Pad.snapshot(new), was = Pad.snapshot(old).hashes
            return now.tiles(in: []).map(\.name).filter { was[$0.lowercased()] != now.hashes[$0.lowercased()] }
        }
        #expect(names { _ in } == [])
        #expect(names { $0.pad = $0.pad.replacingOccurrences(of: "[ ] a", with: "[x] a") } == ["A"])
        #expect(names { $0.bench = $0.bench.replacingOccurrences(of: "p\n", with: "q\n") } == ["B"])
        #expect(names { $0.lists += "- [ ] two\n" } == ["L"])
        #expect(names { $0.pad += "## C #work\n" } == ["C"])
        #expect(names { $0.pad = "# D\n## A #work\n## B #work\n- [ ] b\n- [ ] a\n" } == ["A", "B"])
    }

    @Test func lastEditedFallsBackToMyOrder() {
        func section(_ name: String, _ edited: Int) -> Snapshot.Section { .init(name: name, tasks: [], edited: edited) }
        var list = section("L", 7)
        list.list = true
        let snap = Snapshot(day: "D", groups: [.init(name: "Work", sections: [section("A", 5), section("B", 9), section("C", 5)])], lists: [list])
        var prefs = Prefs(sectionOrder: ["C", "A", "B", "L"])
        #expect(snap.order(prefs) == ["C", "A", "B", "L"])
        prefs.sortsByEdited = true
        #expect(snap.order(prefs) == ["B", "L", "C", "A"])
    }

    @Test func linksNameAPage() {
        func tag(_ link: String) -> String? { URL(string: link).flatMap(linked) }
        #expect(tag("daypad://tasks") == "next")
        #expect(tag("daypad://next") == "next")
        #expect(tag("daypad://done") == "done")
        #expect(tag("daypad://section/home%20projects") == "/home projects")
        #expect(tag("daypad://section/a%2Fb%26c%20%231") == "/a/b&c #1")
        #expect(tag("daypad://section/") == nil)
        #expect(tag("daypad://add") == nil)
    }

    @Test func rowKeysFinishOrDropSequences() {
        var keys = RowKeys()
        func press(_ key: String, vim: Bool = true) -> (command: RowCommand?, used: Bool) { keys.press(key, vim: vim) }
        #expect(press("d") == (nil, true))
        #expect(press("d") == (.delete, true))
        #expect(press("d") == (nil, true))
        #expect(press("j") == (nil, true))
        #expect(press("j") == (.down, true))
        #expect(press("g") == (nil, true))
        #expect(press("t") == (.next, true))
        #expect(press("g") == (nil, true))
        #expect(press("T") == (.previous, true))
        #expect(press("g") == (nil, true))
        #expect(press("g") == (.first, true))
        #expect(press("g") == (nil, true))
        #expect(press("space") == (nil, true))
        #expect(press("^") == (nil, false))
        #expect(press("j", vim: false) == (nil, false))
        #expect(press("down", vim: false) == (.down, true))
        #expect(press("return", vim: false) == (.type, true))
        #expect(press("i") == (.type, true))
        #expect(press("^h") == (.enterSidebar, true))
    }

    @Test func vimKeysDecodeOnlyTheList() {
        func last(_ keys: String, _ mode: VimKeys.Mode = .normal) -> VimKeys.Result? {
            var decoder = VimKeys()
            return keys.split(separator: " ").map { decoder.press(String($0), mode) }.last
        }
        #expect(last("3 j") == .run(.init(key: "j", n: 3)))
        #expect(last("2 d 3 w") == .run(.init(op: "d", key: "w", n: 6)))
        #expect(last("d d") == .run(.init(op: "d", key: "line")))
        #expect(last("g u u") == .run(.init(op: "gu", key: "line")))
        #expect(last("g u g u") == .run(.init(op: "gu", key: "line")))
        #expect(last("d g g") == .run(.init(op: "d", key: "gg")))
        #expect(last("c i w") == .run(.init(op: "c", key: "iw")))
        #expect(last("f down") == .beep)
        #expect(last("f j") == .run(.init(key: "fj")))
        #expect(last("d esc") == .wait)
        #expect(last("d esc j") == .run(.init(key: "j")))
        #expect(last("esc") == .run(.init(key: "esc")))
        for keys in ["g q", "q", ":", "\"", "m", "*", "^v", "^f", "R", "X", "d n", "d g t"] { #expect(last(keys) == .beep, "\(keys)") }
        #expect(last("w", .lines) == .beep)
        #expect(last("^c", .visual) == .run(.init(key: "y")))
        #expect(last("g u", .visual) == .run(.init(key: "gu")))
        #expect(last("1 0 G") == .run(.init(key: "G", n: 10)))
    }

    @Test func renamingMovesTheLabelsOfTheTaskAndItsSubtasks() {
        let typed = Typed(old: .init(text: "a", done: false, depth: 0, label: "a (S)"), text: "b")
        #expect(["a (S)", "x (S › a)", "y (S › a › x)", "y (S › c › a)", "a (T)"].map(typed.moved) == ["b (S)", "x (S › b)", "y (S › b › x)", "y (S › c › a)", "a (T)"])
    }

    @Test func landedFollowsTheTaskOrItsPlace() {
        func rows(_ tasks: (String, String)...) -> [TaskRow] {
            tasks.map { TaskRow(id: $0.0, item: .init(text: $0.1, done: false, depth: 0, label: $0.0), card: $0.0) }
        }
        let old = rows(("a (S)", "a"), ("b (S)", "b"), ("c (S)", "c"))
        #expect(landed("b (S)", old, rows(("a (S)", "a"), ("b (S › a)", "b"), ("c (S)", "c"))) == "b (S › a)")
        #expect(landed("b (S)", old, rows(("a (S)", "a"), ("c (S)", "c"))) == "c (S)")
        #expect(landed("c (S)", old, rows(("a (S)", "a"), ("b (S)", "b"))) == "b (S)")
        #expect(landed("a (S)", old, []) == nil)
        #expect(landed(nil, old, old) == nil)
    }

    @Test func cardsAreOpenTopLevelTasks() {
        #expect(snap.sections(in: []).flatMap { $0.cards() }.map(\.top.text) == ["w"])
        #expect(snap.sections(in: []).flatMap { $0.cards() }.first.map { [$0.children, $0.childrenDone, $0.left] } == [1, 0, 2])
        #expect(snap.sections(in: []).flatMap { $0.cards(keep: ["old (Daypad)"]) }.map(\.section) == ["Daypad", "proj"])
        #expect(snap.sent([Request.tick("sub (proj › w)")]).sections(in: []).flatMap { $0.cards() }.map(\.top.text) == ["w"])
        #expect(snap.sent([Request.tick("w (proj)"), Request.tick("sub (proj › w)")]).sections(in: []).flatMap { $0.cards() }.isEmpty)
        #expect(reordered(["a", "b", "c", "d"], visible: ["c", "a"]) == ["c", "b", "a", "d"])
    }

    @Test func filtersPickGroups() {
        #expect(snap.sections(in: ["Work"]).map(\.name) == ["proj"])
        #expect(snap.sections(in: ["Personal", "Work"]).count == 3)
        #expect(snap.sections(in: ["proj"]).count == 3)
        #expect(snap.sections(in: ["Personal"]).flatMap { $0.cards() }.isEmpty)
        #expect(snap.sections(in: ["Work"]).flatMap { $0.cards(keep: ["old (Daypad)"]) }.map(\.section) == ["proj"])
    }

    @Test func oldPrefsDecodeAndStaleNamesDrop() throws {
        let old = try JSONDecoder().decode(Prefs.self, from: Data(#"{"theme":"kanagawa","colors":{"a":1},"order":[],"filter":["Work"],"perSection":2,"nextOrder":["a"],"show":{"a":0}}"#.utf8))
        #expect(old.colors == ["a": 1] && old.sectionsFilter == nil && old.sectionOrder == nil)
        #expect(old.shown == nil && old.limit("a") == 1)
        let all = Prefs(shown: ["a": .max])
        #expect(try JSONDecoder().decode(Prefs.self, from: JSONEncoder().encode(all)) == all)
        #expect(snap.scope(["Gone", "proj", "Work"]) == ["Work"])
        #expect(snap.scope(nil).isEmpty)
    }

    @Test func movedPutsSourcesBeforeTheTarget() {
        #expect(moved(["a", "b", "c"], ["c"], before: "a") == ["c", "a", "b"])
        #expect(moved(["a", "b", "c"], ["a"], before: nil) == ["b", "c", "a"])
        #expect(moved(["a", "b", "c"], ["b"], before: "gone") == ["a", "c", "b"])
        #expect(moved(["a", "b", "c"], ["a"], before: "a") == ["a", "b", "c"])
        #expect(moved(["a", "b", "c"], ["x"], before: "a") == ["a", "b", "c"])
    }

    @Test func wrappedStartsANewLineWhenTheRowIsFull() {
        let size = CGSize(width: 40, height: 20)
        let frames = wrapped([size, size, size, CGSize(width: 200, height: 20)], width: 88, spacing: 8)
        #expect(frames.map(\.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 48, y: 0), CGPoint(x: 0, y: 28), CGPoint(x: 0, y: 56)])
        #expect(frames[3].width == 88)
    }

    @Test func orderPutsATaskFirst() {
        func item(_ t: String, done: Bool = false) -> Snapshot.Item { .init(text: t, done: done, depth: 0, label: "\(t) (S)") }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [.init(name: "S", tasks: [item("a"), item("z", done: true), item("b"), item("c")])])])
        let moved = s.sent([s.section("S")!.order("c (S)")])
        #expect(moved.section("S")?.tasks.map(\.text) == ["c", "a", "z", "b"])
    }

    @Test func cardsCountSubtasks() {
        func item(_ t: String, _ depth: Int, done: Bool = false) -> Snapshot.Item {
            .init(text: t, done: done, depth: depth, label: t)
        }
        let s = Snapshot.Section(name: "s", tasks: [
            item("a", 0), item("a1", 1, done: true), item("a2", 1), item("a2x", 2), item("b", 0, done: true), item("b1", 1),
            item("c", 0, done: true), item("c1", 1, done: true), item("p", 0), item("p1", 1, done: true),
        ])
        let open = s.cards()
        #expect(open.map(\.top.text) == ["a", "b", "p"])
        #expect(open.map(\.children) == [3, 1, 1] && open.map(\.childrenDone) == [1, 0, 1])
        #expect(open.map(\.left) == [3, 1, 1])
        #expect(s.cards(keep: ["c"]).map(\.top.text) == ["a", "b", "c", "p"])
        #expect(s.openCount == 5)
        #expect(Snapshot.Section(name: "e", tasks: []).cards().isEmpty)
        #expect(s.tree(done: true).map(\.text) == ["a", "a1", "b", "c", "c1", "p", "p1"])
        #expect(s.tree(done: false).map(\.text) == ["a", "a2", "a2x", "b", "b1", "p"])
    }

    @Test func standupUsesTheLastDayTheSectionFinishedSomething() throws {
        let days = [
            Day(day: "Dec 7", sections: [.init(name: "Other", tasks: [.init(text: "x", done: true, depth: 0, label: "x (Other)")])]),
            Day(day: "Dec 4", sections: [.init(name: "proj", tasks: [
                .init(text: "a", done: false, depth: 0, label: "a (proj)"),
                .init(text: "b", done: true, depth: 1, label: "b (proj › a)"),
            ])]),
        ]
        let last = try #require(days.lastDone("Proj"))
        #expect(last.day == "Dec 4")
        #expect(last.items.map(\.text) == ["a", "b"])
        #expect(days.lastDone("missing") == nil)
    }

    @Test func parentsAreTheOpenTasks() {
        #expect(snap.groups[1].sections[0].parents.map(\.label) == ["w (proj)", "sub (proj › w)"])
        #expect(snap.groups[0].sections[1].parents.isEmpty)
    }

    @Test func openCountsRankRecentThenBusiestThenFirstSeen() {
        func section(_ name: String, _ tasks: Int) -> Snapshot.Section {
            .init(name: name, tasks: (0..<tasks).map { .init(text: "t\($0)", done: false, depth: 0, label: "\($0) (\(name))") })
        }
        let snap = Snapshot(day: "Dec 4", groups: [.init(name: "Personal", sections: [section("A", 1), section("B", 2), section("C", 2), section("D", 0)])])
        let open = snap.sections(in: []).flatMap { $0.cards() }.map(\.section)
        #expect(openCounts(open, edited: [:]).map { "\($0.name) \($0.open)" } == ["B 2", "C 2", "A 1"])
        #expect(openCounts(open, edited: ["A": 9, "C": 3]).map { "\($0.name) \($0.open)" } == ["A 1", "C 2", "B 2"])
    }

    @Test func upcomingShowsTheFirstOpenTasks() {
        func section(_ tasks: [(String, Bool, Int)]) -> Snapshot.Section {
            .init(name: "S", tasks: tasks.map { .init(text: $0.0, done: $0.1, depth: $0.2, label: "\($0.0) (S)") })
        }
        func next(_ tasks: (String, Bool, Int)...) -> Card? { section(tasks).upcoming(1).first }
        #expect(next(("a", true, 0), ("b", false, 0), ("c", false, 0))?.top.text == "b")
        #expect(next(("a", true, 0), ("sub", false, 1), ("b", false, 0))?.top.text == "sub")
        #expect(next(("a", true, 0), ("b", false, 0), ("b1", true, 1), ("b2", false, 2), ("c", false, 0))?.subs.map(\.text) == ["b1", "b2"])
        #expect(next(("a", true, 0), ("sub", true, 1)) == nil)
        #expect(next() == nil)
        let open = section([("a", false, 0), ("a1", false, 1), ("b", false, 0), ("c", false, 0)])
        #expect(open.upcoming(2).map(\.top.text) == ["a", "b"])
        #expect(open.upcoming(2).first?.subs.map(\.text) == ["a1"])
        #expect(open.upcoming(.max).map(\.top.text) == ["a", "b", "c"])
        let ticked = section([("a", false, 0), ("a1", false, 1), ("b", true, 0), ("c", false, 0)])
        #expect(ticked.upcoming(2, kept: "b (S)").map(\.top.text) == ["a", "b", "c"])
        #expect(ticked.upcoming(2).map(\.top.text) == ["a", "c"])
    }

    @Test func editsReachBenchedTasks() {
        let benched = snap.sent([Request.bench(["w (proj)"])])
        #expect(Edit("w (proj)", in: benched)?.benched == true)
        #expect(Edit("w (proj)", in: snap)?.benched == false)
        var out = Edit("w (proj)", in: snap)!
        out.title = "v"
        out.subs[0].item.done = true
        let away = snap.sent([Request.batch(out.requests() + [Request.bench([out.label])])])
        #expect(away.section("proj")?.tasks.isEmpty == true)
        #expect(away.bench?[0].tasks.map(\.label) == ["v (proj)", "sub (proj › v)"])
        #expect(away.bench?[0].tasks.map(\.done) == [false, true])
        var home = Edit("w (proj)", in: benched)!
        home.title = "v"
        let kept = benched.sent([Request.batch(home.requests() + [Request.unbench(home.label, to: home.from)])])
        #expect(kept.section("proj")?.tasks.map(\.text) == ["v", "sub"])
        #expect(kept.bench?.isEmpty == true)
    }

    @Test func listsAreTilesBesideTheSections() {
        var made = snap
        made.lists = [.init(name: "Ideas", tasks: [], list: true)]
        #expect(made.tiles(in: []).map(\.name) == ["Errands", "Daypad", "proj", "Ideas"])
        #expect(made.tiles(in: ["Work"]).map(\.name) == ["proj", "Ideas"])
    }

    @Test func renamingASectionCarriesItsPrefs() {
        let prefs = Prefs(colors: ["x": 2], sectionOrder: ["proj", "Daypad"], benchHidden: ["proj"], board: ["proj": "left"], shown: ["proj": 3])
            .renamed("proj", to: "Big")
        #expect(prefs.colors == ["x": 2, "Big": Prefs().hue("proj")])
        #expect(prefs.sectionOrder == ["Big", "Daypad"] && prefs.benchHidden == ["Big"])
        #expect(prefs.board == ["Big": "left"])
        #expect(prefs.shown == ["Big": 3])
        #expect(Prefs().showsBench("A"))
        #expect(!Prefs(benchHidden: ["A"]).showsBench("A"))
    }

    @Test func boardGroupsSectionsIntoColumns() {
        let snap = Pad.snapshot(Pad.Files(pad: """
        # Dec 3
        ## Errands #personal
        - [ ] e1
        ## Other #both
        - [ ] o1
        ## big #work
        - [ ] b1
        - [ ] b2
        ## small #work
        - [ ] s1
        ## Daypad #personal
        - [ ] d1
        ## empty #work
        - [x] gone

        """))
        func columns(_ n: Int, in scope: Set<String> = [], board: [String: String]? = nil) -> [[String]] {
            snap.board(n, in: scope, prefs: Prefs(sectionOrder: ["Errands", "Other", "small"], board: board)).columns
        }
        let wide = snap.board(3, in: [], prefs: Prefs())
        #expect(wide.side == ["Errands", "Other"])
        #expect(wide.groups.map(\.name) == ["Work", "Personal"] && wide.lanes.count == 2 && wide.count == 3)
        #expect(wide.groups[0].columns == [["big", "small", "empty"]])
        let four = snap.board(4, in: [], prefs: Prefs())
        #expect(four.groups[0].columns == [["big"], ["small", "empty"]] && four.count == 4)
        #expect(snap.board(9, in: [], prefs: Prefs()) == snap.board(5, in: [], prefs: Prefs()))
        #expect(columns(3) == [["Errands", "Other"], ["small", "big", "empty"], ["Daypad"]])
        #expect(columns(2) == [["Errands", "Other"], ["small", "big", "empty", "Daypad"]])
        #expect(columns(1) == [["Errands", "Other", "small", "big", "empty", "Daypad"]])
        #expect(columns(3, board: ["small": "hidden", "Errands": "main", "Other": "nonsense"]) == [["Other"], ["big", "empty"], ["Errands", "Daypad"]])
        #expect(columns(3, in: ["Work"]) == [["Other"], ["small", "empty"], ["big"]])
        for n in 3...4 {
            let both = snap.board(n, in: [], prefs: Prefs(board: ["Other": "main"]))
            #expect(both.lanes.map { $0.map(\.name) } == [["Work"], ["Personal", "Both"]])
            #expect(both.groups[0].columns.count == n - 2)
        }
        for (work, personal, widths) in [(1, 10, [1, 2]), (10, 1, [2, 1])] {
            let tall = snap.board(4, in: [], prefs: Prefs(board: ["Errands": "main"])) { section, _ in
                ["Errands", "Daypad"].contains(section.name) ? CGFloat(personal) : CGFloat(work)
            }
            #expect(tall.lanes.map { $0[0].columns.count } == widths)
        }
        #expect(columns(1, board: ["empty": "hidden"]) == [["Errands", "Other", "small", "big", "Daypad"]])
    }

    @Test func filterStepsThroughTheGroupsThePadHas() {
        #expect(snap.cycled([]) == ["Work"] && snap.cycled(["Work"]) == ["Personal"] && snap.cycled(["Personal"]) == nil)
        #expect(snap.cycled(["Work", "Personal"]) == nil)
        let home = Snapshot(day: "d", groups: [snap.groups[0]])
        #expect(home.cycled([]) == ["Personal"] && home.cycled(["Personal"]) == nil)
    }

    @Test func draggingAcrossTheLineChangesBenchStatus() {
        func card(_ id: String, _ benched: Bool) -> Card {
            Card(section: "S", top: .init(text: id, done: false, depth: 0, label: id), benched: benched)
        }
        let rows: [Card?] = [card("a", false), card("b", false), nil, card("x", true), card("y", true)]
        #expect(dragged(rows, 3, to: 1, in: "S") == Request.batch([Request.unbench("x", to: "S"), Request.order(["a", "x", "b"])]))
        #expect(dragged(rows, 0, to: 5, in: "S") == Request.batch([Request.bench(["a"]), Request.order(["x", "y", "a"])]))
        #expect(dragged(rows, 3, to: 2, in: "S") == Request.batch([Request.unbench("x", to: "S"), Request.order(["a", "b", "x"])]))
        #expect(dragged(rows, 1, to: 3, in: "S") == Request.batch([Request.bench(["b"]), Request.order(["b", "x", "y"])]))
        #expect(dragged(rows, 4, to: 3, in: "S") == Request.order(["y", "x"]))
        #expect(dragged(rows, 1, to: 0, in: "S") == Request.order(["b", "a"]))
        #expect(dragged(rows, 2, to: 0, in: "S") == nil)
        #expect(dragged(rows, 0, to: 1, in: "S") == nil)
    }

    @Test func nestAndDropBuildRequests() {
        func item(_ t: String, _ depth: Int, _ under: String = "") -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: Request.label(t, in: "S", under: under))
        }
        let sec = Snapshot.Section(name: "S", tasks: [
            item("t", 0), item("a", 1, "t"), item("a1", 2, "t › a"), item("b", 1, "t"),
            item("u", 0), item("u1", 1, "u"), item("v", 0),
        ])
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [sec])])
        let labels = { (request: String) in s.sent([request]).section("S")?.tasks.map(\.label) ?? [] }
        let rows: [Card?] = sec.cards()
        let a1 = sec.tasks[2], v = sec.tasks[6]
        #expect(labels(Request.nest(["v (S)"], under: "t (S)")) == ["t (S)", "a (S › t)", "a1 (S › t › a)", "b (S › t)", "v (S › t)", "u (S)", "u1 (S › u)"])
        #expect(labels(Request.nest(["u (S)"], under: "a (S › t)")) == ["t (S)", "a (S › t)", "a1 (S › t › a)", "u (S › t › a)", "u1 (S › t › a › u)", "b (S › t)", "v (S)"])
        #expect(labels(Request.nest(["a1 (S › t › a)"], under: "t (S)")) == ["t (S)", "a (S › t)", "b (S › t)", "a1 (S › t)", "u (S)", "u1 (S › u)", "v (S)"])
        for (label, parent) in [("t (S)", "a1 (S › t › a)"), ("a (S › t)", "t (S)"), ("v (S)", "v (S)"), ("gone (S)", "t (S)")] {
            #expect(!sec.nests(label, under: parent))
        }
        #expect(sec.surface("a1 (S › t › a)") == "promote\na1 (S › t › a)\na1 (S › t)\n")
        #expect(sec.surface("t (S)") == nil)
        #expect(rows.map { $0?.subs.count } == [3, 1, 0])
        #expect(placed(v, .slot(0), rows, in: sec) == "order\nv (S)\nt (S)\nu (S)\n")
        #expect(placed(a1, .slot(1), rows, in: sec) == "promote\na1 (S › t › a)\na1 (S › t)\n")
        let end = placed(a1, .slot(3), rows, in: sec)
        #expect(end == "promote\na1 (S › t › a)\na1 (S › t)\n\u{1E}\norder\nt (S)\nu (S)\nv (S)\na1 (S)\n")
        #expect(labels(end ?? "") == ["t (S)", "a (S › t)", "b (S › t)", "u (S)", "u1 (S › u)", "v (S)", "a1 (S)"])
        #expect(placed(v, .under("a (S › t)", 1), rows, in: sec) == "nest\na (S › t)\nv (S)\n")
        let first = placed(v, .under("a (S › t)", 0), rows, in: sec)
        #expect(first == "nest\na (S › t)\nv (S)\n\u{1E}\norder\nv (S › t › a)\na1 (S › t › a)\n")
        #expect(labels(first ?? "") == ["t (S)", "a (S › t)", "v (S › t › a)", "a1 (S › t › a)", "b (S › t)", "u (S)", "u1 (S › u)"])
        #expect(placed(v, .under("v (S)", 0), rows, in: sec) == nil)
        let out = placed(a1, .under("t (S)", 0), rows, in: sec)
        #expect(out == "nest\nt (S)\na1 (S › t › a)\n\u{1E}\norder\na1 (S › t)\na (S › t)\nb (S › t)\n")
        #expect(labels(out ?? "") == ["t (S)", "a1 (S › t)", "a (S › t)", "b (S › t)", "u (S)", "u1 (S › u)", "v (S)"])
        let b = sec.tasks[3]
        let swap = placed(b, .under("t (S)", 0), rows, in: sec)
        #expect(swap == "order\nb (S › t)\na (S › t)\n")
        #expect(labels(swap ?? "") == ["t (S)", "b (S › t)", "a (S › t)", "a1 (S › t › a)", "u (S)", "u1 (S › u)", "v (S)"])
        #expect(placed(b, .under("t (S)", 1), rows, in: sec) == nil)
        #expect(placed(b, .under("t (S)", 2), rows, in: sec) == nil)
        #expect(placed(a1, .under("a (S › t)", 0), rows, in: sec) == nil)
    }

    @Test func gapsOfferOneDropPerDepth() {
        func item(_ t: String, _ depth: Int, _ under: String = "") -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: Request.label(t, in: "S", under: under))
        }
        let sec = Snapshot.Section(name: "S", tasks: [
            item("t", 0), item("a", 1, "t"), item("a1", 2, "t › a"), item("b", 1, "t"),
            item("u", 0), item("u1", 1, "u"), item("v", 0),
        ])
        let rows: [Card?] = sec.cards()
        let t = sec.tasks[0], a1 = sec.tasks[2], v = sec.tasks[6]
        #expect(drops(v, between: "b (S › t)", "u (S)", rows, in: sec) == [0: .slot(1), 1: .under("t (S)", 2), 2: .under("b (S › t)", 0)])
        #expect(drops(v, between: "t (S)", "a (S › t)", rows, in: sec) == [1: .under("t (S)", 0)])
        #expect(drops(v, between: "t (S)", "u (S)", rows, in: sec, folded: ["t (S)"]) == [0: .slot(1)])
        #expect(drops(v, between: nil, "t (S)", rows, in: sec) == [0: .slot(0)])
        #expect(drops(a1, between: "a (S › t)", "b (S › t)", rows, in: sec) == [1: .under("t (S)", 1), 2: .under("a (S › t)", 0)])
        let nested = previewed(rows, v, .under("t (S)", 0))
        #expect(nested.map { $0?.subs.map(\.label) } == [["v (S)", "a (S › t)", "a1 (S › t › a)", "b (S › t)"], ["u1 (S › u)"]])
        #expect(nested[0]?.subs[0].depth == 1)
        #expect(previewed(rows, a1, .slot(1)).map { $0?.id } == ["t (S)", "a1 (S › t › a)", "u (S)", "v (S)"])
        #expect(previewed(rows, a1, .slot(1))[0]?.subs.map(\.label) == ["a (S › t)", "b (S › t)"])
        let moved = previewed(rows, t, .slot(3))
        #expect(moved.map { $0?.id } == ["u (S)", "v (S)", "t (S)"])
        #expect(moved[2]?.subs.isEmpty == true)
    }

    @Test func everyDragSavesWhatThePreviewShows() {
        func item(_ t: String, _ depth: Int, _ under: String = "") -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: Request.label(t, in: "S", under: under))
        }
        func page(_ s: Snapshot) -> [Card?] {
            let low: [Card?] = s.shelf("S")
            return (s.section("S")?.cards() ?? []) + (low.isEmpty ? [] : [nil] + low)
        }
        func labels(_ rows: [Card?]) -> [String] {
            rows.flatMap { row in row.map { ([$0.top] + $0.subs).map(\.label) } ?? [""] }
        }
        func frames(_ rows: [Card?]) -> [String: CGRect] {
            var y: CGFloat = 0
            var out: [String: CGRect] = [:]
            for row in rows {
                for (k, label) in labels([row]).enumerated() {
                    y += row == nil ? 0 : k == 0 ? 15 : 8
                    out[label] = CGRect(x: 0, y: y, width: 300, height: row == nil ? 32 : 28)
                    y = out[label]!.maxY
                }
                y += row == nil ? 8 : 23
            }
            return out
        }
        func outline(_ rows: [Card?], _ kids: [Snapshot.Item] = []) -> [String] {
            var out: [String] = []
            for row in rows {
                guard let row else { out.append("bench"); continue }
                for item in [row.top] + row.subs {
                    out.append("\(item.depth) \(item.text)")
                    guard item.text == kids.first?.text else { continue }
                    out += kids.dropFirst().map { "\($0.depth - kids[0].depth + item.depth) \($0.text)" }
                }
            }
            return out.last == "bench" ? out.dropLast() : out
        }
        func reach(_ item: Snapshot.Item, _ s: Snapshot, holding: Bool = true) -> [Drop] {
            let rows = page(s), section = s.section("S")!, boxes = frames(rows)
            let every = Set(rows.compactMap { $0?.id })
            let home = boxes[item.label]!.midY, end = boxes.values.map(\.maxY).max()! + 60
            var out: [Drop] = []
            for path in [stride(from: home, through: end, by: 4), stride(from: home, through: -20, by: -4)] {
                var aim: Drop?
                for y in path {
                    let shown = aim.map { previewed(rows, item, $0) } ?? rows
                    aim = landing(item, at: y, frames(shown), shown: labels(shown), inset: 15, rows, in: section, into: []) ?? aim
                    if let aim, !out.contains(aim) { out.append(aim) }
                    guard holding else { continue }
                    let now = aim.map { previewed(rows, item, $0) } ?? rows
                    let held = landing(item, at: y, frames(now), shown: labels(now), inset: 15, rows, in: section, into: every)
                    if let held, !out.contains(held) { out.append(held) }
                }
            }
            return out
        }
        func dropped(_ item: Snapshot.Item, _ aim: Drop, _ s: Snapshot) -> Snapshot {
            placed(item, aim, page(s), in: s.section("S")!).map { s.sent([$0]) } ?? s
        }
        func dragAll(_ s: Snapshot) -> [Snapshot] {
            var out: [Snapshot] = []
            let rows = page(s), cards = rows.compactMap { $0 }
            for card in cards {
                for item in [card.top] + card.subs {
                    let aims = reach(item, s)
                    #expect(!aims.isEmpty, "\(item.text) cannot be dragged in \(outline(rows))")
                    for aim in aims {
                        let after = dropped(item, aim, s)
                        let want = outline(previewed(rows, item, aim), card.tree(item.label))
                        #expect(outline(page(after)) == want, "\(item.text) to \(aim) in \(outline(rows))")
                        if !out.contains(after) { out.append(after) }
                    }
                }
            }
            return out
        }
        let sec = Snapshot.Section(name: "S", tasks: [
            item("t", 0), item("a", 1, "t"), item("a1", 2, "t › a"), item("b", 1, "t"),
            item("u", 0), item("u1", 1, "u"), item("v", 0),
        ])
        let s = Snapshot(day: "Dec 3", groups: [.init(name: "Personal", sections: [sec])],
                         bench: [.init(name: "S", tasks: [item("x", 0), item("x1", 1, "x")])])
        for next in dragAll(s) { _ = dragAll(next) }

        let b = sec.tasks[3], u = sec.tasks[4], v = sec.tasks[6]
        #expect(reach(b, s).contains(.slot(1)))
        #expect(reach(v, s).contains(.under("u (S)", 1)))
        let nested = dropped(v, .under("t (S)", 2), s)
        #expect(reach(u, nested).contains(.under("t (S)", 3)))

        let rows = page(s)
        func parent(_ drop: Drop?) -> String? {
            if case .under(let label, _) = drop { label } else { nil }
        }
        let quick = reach(v, s, holding: false)
        #expect(quick.allSatisfy { parent($0) == nil })
        #expect(quick.contains(.slot(0)) && quick.contains(.slot(1)))
        let across = reach(b, s, holding: false)
        #expect(across.contains(.slot(1)) && across.contains(.under("t (S)", 0)))
        #expect(!across.contains { parent($0).map { rows[1]!.tree($0).isEmpty } == false })

        let before = previewed(rows, v, .slot(1)), boxes = frames(before)
        let y = boxes["u (S)"]!.midY + 2
        let joined = landing(v, at: y, boxes, shown: labels(before), inset: 15, rows, in: sec, into: Set(rows.compactMap { $0?.id }))
        #expect(parent(joined) != nil)
        let after = previewed(rows, v, joined ?? .slot(1))
        #expect(parent(landing(v, at: y, frames(after), shown: labels(after), inset: 15, rows, in: sec, into: ["u (S)"])) != nil)
    }

    @Test func aShortCardDraggedOverATallOneStaysPut() {
        func index(_ x: CGFloat, _ y: CGFloat, _ order: [String], stacked: Bool = true) -> Int? {
            var frames: [String: CGRect] = [:], top: CGFloat = 0
            for name in order {
                let height: CGFloat = name == "a" ? 100 : 400
                frames[name] = CGRect(x: 0, y: top, width: 300, height: height)
                top += height
            }
            return tileIndex("a", at: CGPoint(x: x, y: y), frames, order, stacked: stacked)
        }
        #expect(index(150, 250, ["a", "b"]) == 0)
        #expect(index(150, 310, ["a", "b"]) == 1)
        #expect(index(150, 310, ["b", "a"]) == 1)
        #expect(index(150, 190, ["b", "a"]) == 0)
        #expect(index(150, 250, ["a", "b"], stacked: false) == 1)
        #expect(index(150, 600, ["a", "b"], stacked: false) == nil)
    }

    @Test func editBuildsRequestsInADependencySafeOrder() {
        func item(_ t: String, _ depth: Int, _ label: String) -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: label)
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [
            .init(name: "S", tasks: [
                item("t", 0, "t (S)"), item("a", 1, "a (S › t)"), item("a1", 2, "a1 (S › t › a)"),
                item("b", 1, "b (S › t)"), item("c", 1, "c (S › t)"),
            ]),
            .init(name: "Other", tasks: []),
        ])])
        var e = Edit("t (S)", in: s)!
        #expect(e.requests().isEmpty && e.label == "t (S)")
        #expect(Edit("nope", in: s) == nil)
        var m = e
        m.move([0], to: 4)
        #expect(m.subs.map(\.text) == ["b", "c", "a", "a1"])
        m.move([2], to: 4)
        #expect(m.subs.map(\.text) == ["b", "c", "a", "a1"])
        m.move([0], to: 4)
        #expect(m.subs.map(\.text) == ["c", "a", "a1", "b"])
        e.title = " T  two "
        e.section = "Other"
        e.subs[0].text = "A"
        e.subs[1].text = "a one"
        e.remove(e.subs[2].id)
        e.move([2], to: 0)
        e.add(" New  Kid ")
        e.add("NEW KID")
        #expect(e.subs.map(\.text) == ["New Kid", "c", "A", "a one"])
        #expect(e.requests() == [
            "rm\nb (S › t)\n",
            "order\nc (S › t)\na (S › t)\n",
            "rename\na1 (S › t › a)\na one\n",
            "rename\na (S › t)\nA\n",
            "sub\nt (S)\nNew Kid\n",
            "rename\nt (S)\nT two\n",
            "move\nT two (S)\nOther\n",
        ])
        #expect(e.label == "T two (Other)")
        let after = s.sent([Request.batch(e.requests())])
        #expect(after.section("S")?.tasks.isEmpty == true)
        #expect(after.section("Other")?.tasks.map(\.label)
            == ["T two (Other)", "New Kid (Other › T two)", "c (Other › T two)", "A (Other › T two)", "a one (Other › T two › A)"])
    }

    @Test func newSubtasksSaveWhereTheyWereDragged() {
        func item(_ t: String, _ depth: Int, _ label: String) -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: label)
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [
            .init(name: "S", tasks: [
                item("t", 0, "t (S)"), item("a", 1, "a (S › t)"), item("a1", 2, "a1 (S › t › a)"),
                item("b", 1, "b (S › t)"), item("c", 1, "c (S › t)"),
            ]),
        ])])
        func saved(_ e: Edit) -> [Snapshot.Item] {
            s.sent([Request.batch(e.requests())]).section("S")?.tasks ?? []
        }

        var end = Edit("t (S)", in: s)!
        end.add("n")
        end.move([0], to: 5)
        #expect(end.requests() == ["sub\nt (S)\nn\n", "order\na (S › t)\nb (S › t)\nc (S › t)\nn (S › t)\n"])
        #expect(saved(end).map(\.text) == ["t", "a", "a1", "b", "c", "n"])

        var middle = Edit("t (S)", in: s)!
        middle.add("n")
        middle.subs[0].item.done = true
        middle.subs[1].text = "A"
        middle.move([0], to: 3)
        #expect(middle.requests() == [
            "rename\na (S › t)\nA\n",
            "sub\nt (S)\nn\n",
            "order\nA (S › t)\nn (S › t)\nb (S › t)\nc (S › t)\n",
            "tick\nn (S › t)\n",
        ])
        #expect(saved(middle).map(\.text) == ["t", "A", "a1", "n", "b", "c"])
        #expect(saved(middle).filter(\.done).map(\.text) == ["n"])

        var above = Edit("t (S)", in: s)!
        above.add("n")
        above.move([3], to: 0)
        #expect(above.requests() == [
            "order\nb (S › t)\na (S › t)\nc (S › t)\n",
            "sub\nt (S)\nn\n",
            "order\nb (S › t)\nn (S › t)\na (S › t)\nc (S › t)\n",
        ])
        #expect(saved(above).map(\.text) == ["t", "b", "n", "a", "a1", "c"])

        var swapped = Edit("t (S)", in: s)!
        swapped.add("x")
        swapped.add("y")
        swapped.move([0], to: 2)
        #expect(swapped.requests() == ["sub\nt (S)\ny\nx\n"])
        #expect(saved(swapped).map(\.text) == ["t", "x", "y", "a", "a1", "b", "c"])

        var nested = Edit("t (S)", in: s)!
        nested.add("n")
        nested.move([0], to: 2)
        #expect(nested.requests() == ["sub\na (S › t)\nn\n"])
        #expect(saved(nested).map(\.text) == ["t", "a", "n", "a1", "b", "c"])
    }

    @Test func promoteMovesASubtaskUpALevel() {
        func item(_ t: String, _ depth: Int, _ label: String) -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: label)
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [.init(name: "S", tasks: [
            item("t", 0, "t (S)"), item("a", 1, "a (S › t)"), item("a1", 2, "a1 (S › t › a)"),
            item("b", 1, "b (S › t)"), item("c", 1, "c (S › t)"),
        ])])])
        func labels(_ snap: Snapshot) -> [String] { snap.section("S")?.tasks.map(\.label) ?? [] }
        #expect(labels(s.sent([Request.promote(["a1 (S › t › a)"])]))
            == ["t (S)", "a (S › t)", "a1 (S › t)", "b (S › t)", "c (S › t)"])
        #expect(s.sent([Request.promote(["t (S)"])]) == s.sent([]))
        var e = Edit("t (S)", in: s)!
        e.promote(e.subs[1].id)
        #expect(e.requests() == ["promote\na1 (S › t › a)\n"])
        #expect(e.subs.map(\.item.label) == ["a (S › t)", "a1 (S › t)", "b (S › t)", "c (S › t)"])
        e.remove(e.subs[1].id)
        #expect(e.requests() == ["promote\na1 (S › t › a)\n", "rm\na1 (S › t)\n"])
        var o = Edit("t (S)", in: s)!
        o.subs[0].text = "A"
        o.promote(o.subs[0].id)
        #expect(o.subs.map(\.text) == ["b", "c"])
        #expect(o.requests() == ["rename\na (S › t)\nA\n", "promote\nA (S › t)\n"])
        #expect(labels(s.sent([Request.batch(o.requests())]))
            == ["t (S)", "b (S › t)", "c (S › t)", "A (S)", "a1 (S › A)"])
        let ticked = s.sent([Request.batch([
            Request.tick("t (S)"), Request.promote(["c (S › t)", "b (S › t)", "a (S › t)"]),
        ])]).section("S")?.tasks ?? []
        #expect(ticked.map(\.label) == ["t (S)", "a (S)", "a1 (S › a)", "b (S)", "c (S)"])
        #expect(ticked.map(\.done) == [true, false, false, false, false])
    }

    @Test func editSavesTicksWithTheDraft() {
        func item(_ t: String, _ label: String, depth: Int = 1, done: Bool = false) -> Snapshot.Item {
            .init(text: t, done: done, depth: depth, label: label)
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [.init(name: "S", tasks: [
            item("t", "t (S)", depth: 0), item("a", "a (S › t)"), item("b", "b (S › t)", done: true),
        ])])])
        var e = Edit("t (S)", in: s)!
        e.subs[0].item.done = true
        e.subs[0].text = "A"
        e.subs[1].item.done = false
        e.add("kid")
        e.subs[0].item.done = true
        #expect(e.requests() == [
            "tick\na (S › t)\n", "untick\nb (S › t)\n", "rename\na (S › t)\nA\n", "sub\nt (S)\nkid\n", "tick\nkid (S › t)\n",
        ])
        #expect(s.sent([Request.batch(e.requests())]).section("S")?.tasks.map { "\($0.label) \($0.done)" }
            == ["t (S) false", "kid (S › t) true", "A (S › t) true", "b (S › t) false"])
    }

    @Test func tickingAParentCanTickItsOpenSubtasks() {
        func item(_ t: String, _ depth: Int, _ under: String, done: Bool = false) -> Snapshot.Item {
            .init(text: t, done: done, depth: depth, label: Request.label(t, in: "S", under: under))
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [.init(name: "S", tasks: [
            item("t", 0, ""), item("a", 1, "t"), item("a1", 2, "t › a", done: true), item("a2", 2, "t › a"),
            item("a3", 3, "t › a › a2"), item("b", 1, "t"),
        ])])])
        var e = Edit("t (S)", in: s)!
        let a = e.subs[0].id
        #expect(e.open(under: a).map(\.text) == ["a2", "a3"])
        #expect(e.open(under: e.subs[4].id).isEmpty)
        var only = e
        only.tick(a, all: false)
        #expect(only.requests() == ["promote\na2 (S › t › a)\n", "tick\na (S › t)\n"])
        #expect(only.subs.map { "\($0.text) \($0.item.depth)" } == ["a 1", "a1 2", "a2 1", "a3 2", "b 1"])
        e.tick(a, all: true)
        #expect(e.requests() == ["tick\na (S › t)\n", "tick\na2 (S › t › a)\n", "tick\na3 (S › t › a › a2)\n"])
        #expect(s.sent([Request.tick("t (S)\na (S › t)\nb (S › t)")]).section("S")?.tasks.map(\.done)
            == [true, true, true, false, false, true])
    }

    @Test func movingABranchKeepsEditsToEverythingBelowIt() {
        let pad = "# D\n## S #work\n- [ ] t\n  - [ ] a\n    - [ ] a1\n      - [ ] a2\n  - [ ] b\n    - [ ] c\n"
        let s = Pad.snapshot(Pad.Files(pad: pad))
        func saved(_ e: Edit) -> [String] {
            s.sent([Request.batch(e.requests())]).section("S")?.tasks.map { "\($0.depth) \($0.text) \($0.done)" } ?? []
        }
        func change(_ e: inout Edit) {
            let at = e.subs.firstIndex { $0.text == "a2" }!
            e.subs[at].item.done = true
            e.subs[at].text = "A2"
            e.add("n", under: e.subs[at].id)
            e.title = "T"
        }
        var nested = Edit("t (S)", in: s)!
        nested.nest(nested.subs[3].id)
        nested.move([3], to: 1)
        change(&nested)
        #expect(saved(nested) == ["0 T false", "1 a false", "2 b false", "3 c false", "2 a1 false", "3 A2 true", "4 n false"])
        var raised = Edit("t (S)", in: s)!
        raised.promote(raised.subs[1].id)
        change(&raised)
        #expect(saved(raised) == ["0 T false", "1 a false", "1 a1 false", "2 A2 true", "3 n false", "1 b false", "2 c false"])
        var out = Edit("t (S)", in: s)!
        change(&out)
        out.promote(out.subs[0].id)
        #expect(saved(out) == ["0 T false", "1 b false", "2 c false", "0 a false", "1 a1 false", "2 A2 true", "3 n false"])
        var deep = Edit("a (S › t)", in: s)!
        deep.promote(deep.subs[1].id)
        deep.subs[1].text = "A2"
        #expect(saved(deep) == ["0 t false", "1 a false", "2 a1 false", "2 A2 false", "1 b false", "2 c false"])
    }

    @Test func subtasksMoveBetweenGroups() {
        func item(_ t: String, _ depth: Int, _ under: String) -> Snapshot.Item {
            .init(text: t, done: false, depth: depth, label: Request.label(t, in: "S", under: under))
        }
        let s = Snapshot(day: "d", groups: [.init(name: "G", sections: [.init(name: "S", tasks: [
            item("t", 0, ""), item("a", 1, "t"), item("a1", 2, "t › a"), item("a2", 2, "t › a"), item("b", 1, "t"), item("c", 1, "t"),
        ])])])
        func rows(_ e: Edit) -> [String] { e.subs.map { "\($0.text) \($0.item.depth)" } }
        func saved(_ e: Edit) -> [String] {
            (s.sent([Request.batch(e.requests())]).section("S")?.tasks ?? []).dropFirst().map { "\($0.text) \($0.depth)" }
        }
        var keep = Edit("t (S)", in: s)!
        keep.move([1], to: 3)
        #expect(rows(keep) == ["a 1", "a2 2", "a1 2", "b 1", "c 1"])
        #expect(keep.requests() == ["order\na2 (S › t › a)\na1 (S › t › a)\n"])
        keep.move([3], to: 0)
        keep.move([0], to: 4)
        #expect(rows(keep) == ["a 1", "a2 2", "a1 2", "b 1", "c 1"])
        var out = Edit("t (S)", in: s)!
        out.move([1], to: 4)
        #expect(rows(out) == ["a 1", "a2 2", "b 1", "a1 1", "c 1"])
        #expect(out.requests() == ["nest\nt (S)\na1 (S › t › a)\n", "order\na (S › t)\nb (S › t)\na1 (S › t)\nc (S › t)\n"])
        #expect(saved(out) == rows(out))
        var into = Edit("t (S)", in: s)!
        into.move([4], to: 2)
        #expect(rows(into) == ["a 1", "a1 2", "c 2", "a2 2", "b 1"])
        #expect(into.requests() == ["nest\na (S › t)\nc (S › t)\n", "order\na1 (S › t › a)\nc (S › t › a)\na2 (S › t › a)\n"])
        #expect(saved(into) == rows(into))
        var n = Edit("t (S)", in: s)!
        #expect(n.host(n.subs[0].id) == nil)
        #expect(n.host(n.subs[3].id)?.text == "a")
        n.nest(n.subs[3].id)
        #expect(n.requests() == ["nest\na (S › t)\nb (S › t)\n"])
        n.add("kid", under: n.subs[3].id)
        n.add("grand", under: n.subs[4].id)
        n.add("KID", under: n.subs[3].id)
        n.add("top")
        #expect(rows(n) == ["top 1", "a 1", "a1 2", "a2 2", "b 2", "kid 3", "grand 4", "c 1"])
        #expect(n.requests() == ["nest\na (S › t)\nb (S › t)\n", "sub\nt (S)\ntop\n", "sub\nb (S › t › a)\nkid\n", "sub\nkid (S › t › a › b)\ngrand\n"])
        #expect(saved(n) == rows(n))
        #expect(n.host(n.subs[1].id) == nil)
        var gone = Edit("t (S)", in: s)!
        gone.add("kid", under: gone.subs[0].id)
        gone.promote(gone.subs[0].id)
        #expect(gone.requests() == ["sub\na (S › t)\nkid\n", "promote\na (S › t)\n"])
        #expect(s.sent([Request.batch(gone.requests())]).section("S")?.tasks.map(\.label)
            == ["t (S)", "b (S › t)", "c (S › t)", "a (S)", "kid (S › a)", "a1 (S › a)", "a2 (S › a)"])
    }
}
