import Foundation
import Testing
@testable import Daypad

struct PadTests {
    let pad = """
    # Dec 3
    ## Daypad #personal
    - [ ] mac script
      - [ ] sub
      - [x] done sub
    ## Work stuff #work
    - [x] shipped
    - [ ] review
    ## Plain
    - [ ] p

    # Dec 2
    ## Daypad #personal
    - [ ] old
    ## Errands #personal
    - [ ] old errand

    """

    var old: String { String(pad[pad.range(of: "# Dec 2")!.lowerBound...]) }

    private func on(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func run(_ request: String, _ text: String? = nil, bench: String = Pad.bench, lists: String = Pad.lists) -> Pad.Files {
        Pad.apply(request, to: Pad.Files(pad: text ?? pad, bench: bench, lists: lists))
    }

    private func replacingFirst(_ text: String, _ old: String, _ new: String) -> String {
        guard let r = text.range(of: old) else { return text }
        var out = text
        out.replaceSubrange(r, with: new)
        return out
    }

    @Test func seedCarriesOpenTasksIntoANewDay() {
        let new = Pad.seed(pad, on: on(2026, 12, 4))
        #expect(new == "# Dec 4\n## Daypad #personal\n- [ ] mac script\n  - [ ] sub\n## Work stuff #work\n- [ ] review\n## Plain\n- [ ] p\n\n" + pad)
        #expect(Pad.seed(new, on: on(2026, 12, 4)) == new)
        #expect(Pad.seed(pad, on: on(2026, 12, 3)) == pad)
        let nested = "# D\n## S\n- [x] a\n  - [x] b\n    - [ ] c\n  - [x] d\n- [x] e\n  - [x] f\n## T\n- [x] g\n"
        #expect(Pad.seed(nested, on: on(2027, 1, 5)) == "# Jan 5\n## S\n- [ ] a\n  - [ ] b\n    - [ ] c\n## T\n\n" + nested)
        #expect(Pad.seed("", on: on(2026, 12, 16)) == "# Dec 16\n")
    }

    @Test func foldersZeroPadTheMonthSoTheySortAsText() {
        #expect(Pad.folder(on(2026, 12, 16)) == "2026/12-december")
        #expect(Pad.folder(on(2027, 1, 1)) == "2027/01-january")
        #expect(Pad.day(on(2027, 1, 1)) == "Jan 1")
    }

    @Test func readDayReadsTheTopBlockOnly() throws {
        let (day, sections) = try Pad.readDay(pad)
        #expect(day == "Dec 3")
        #expect(sections.map { [$0.name, $0.tag] } == [["Daypad", "personal"], ["Work stuff", "work"], ["Plain", ""]])
        #expect(sections[0].tasks == [
            Pad.Task(text: "mac script", done: false, depth: 0, parent: ""),
            Pad.Task(text: "sub", done: false, depth: 1, parent: "mac script", path: "mac script"),
            Pad.Task(text: "done sub", done: true, depth: 1, parent: "mac script", path: "mac script"),
        ])
    }

    @Test func addTaskLandsFirstAndKeepsTheOldBlock() throws {
        let new = try Pad.addTask(pad, "x", to: "daypad")
        #expect(new.changed)
        #expect(new.text.contains("## Daypad #personal\n- [ ] x\n- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n"))
        #expect(new.text.hasSuffix(old))
        let mixed = "# D\n## S\n- [x] a\n- [x] b\n  - [ ] c\n- [ ] d\n"
        let landed = try Pad.addTask(mixed, "n", to: "s").text
        #expect(landed == "# D\n## S\n- [ ] n\n- [x] a\n- [x] b\n  - [ ] c\n- [ ] d\n")
        let first = try Pad.addTask("# D\n## S\n- [x] a\n", "n", to: "s").text
        #expect(first == "# D\n## S\n- [ ] n\n- [x] a\n")
        let noted = try Pad.addTask("# D\n## S\nnote\n\n- [ ] a\n", "n", to: "s").text
        #expect(noted == "# D\n## S\nnote\n\n- [ ] n\n- [ ] a\n")
    }

    @Test func addTaskCreatesErrands() throws {
        let new = try Pad.addTask(pad, "milk").text
        #expect(new.contains("- [ ] p\n## Errands #personal\n- [ ] milk\n\n# Dec 2"))
        let top = "# Dec 3\n## Daypad\n- [ ] a\n"
        let added = try Pad.addTask(top, "b")
        #expect(added.text == top + "## Errands #personal\n- [ ] b\n" && added.changed)
    }

    @Test func addTaskSkipsExisting() throws {
        for task in ["Shipped", "REVIEW"] {
            let r = try Pad.addTask(pad, task, to: "work stuff")
            #expect(r.text == pad && !r.changed)
        }
    }

    @Test func addTaskErrorsAndKeepsTheTypedCase() throws {
        #expect(throws: (any Error).self) { try Pad.addTask(pad, "x", to: "nope") }
        #expect(throws: (any Error).self) { try Pad.addTask(pad, "  \t ") }
        #expect(throws: (any Error).self) { try Pad.addTask("## no day\n", "x") }
        let typed = try Pad.addTask(pad, "  Buy   MILK ", to: "plain").text
        #expect(typed.contains("## Plain\n- [ ] Buy MILK\n- [ ] p\n"))
    }

    @Test func routeFindsTheSectionFromAHashtag() throws {
        func routed(_ raw: String) throws -> [String] {
            let r = try Pad.route(pad, raw)
            return [r.section, r.task]
        }
        #expect(try routed("Fix it #daypad") == ["Daypad", "Fix it"])
        #expect(try routed("x #stuff") == ["Work stuff", "x"])
        #expect(try routed("buy  milk") == ["Errands", "buy milk"])
        #expect(try routed("x #errands") == ["Errands", "x"])
        #expect(try routed("x #nope") == ["Errands", "x #nope"])
        #expect(try routed("ticket #4521") == ["Errands", "ticket #4521"])
    }

    @Test func labelsMapOpenTasksToTheirLines() throws {
        func ordered(_ found: [String: Int]) -> [String] { found.sorted { $0.value < $1.value }.map(\.key) }
        let got = try Pad.labels(pad)
        #expect(ordered(got) == ["mac script (Daypad)", "sub (Daypad › mac script)", "review (Work stuff)", "p (Plain)"])
        #expect(got["sub (Daypad › mac script)"] == pad.components(separatedBy: "\n").firstIndex(of: "  - [ ] sub"))
        #expect(ordered(try Pad.labels(pad, done: true)) == ["done sub (Daypad › mac script)", "shipped (Work stuff)"])
    }

    @Test func tickHitsTheExactDuplicateSubtask() {
        let dup = "# D\n## S\n- [ ] a\n  - [ ] sub\n- [ ] b\n  - [ ] sub\n"
        #expect(run("tick\nsub (S › b)\n", dup).pad == "# D\n## S\n- [ ] a\n  - [ ] sub\n- [ ] b\n  - [x] sub\n")
    }

    @Test func tickKeepsATaskWithExtraSpaces() {
        #expect(run("tick\nspaced (S)\n", "# D\n## S\n- [ ]   spaced  \n").pad == "# D\n## S\n- [x]   spaced  \n")
    }

    @Test func plainLinesAddTasksAndUnknownLabelsAreIgnored() {
        let ticked = run("tick\nsub (Daypad › mac script)\nnot a label\n").pad
        #expect(ticked == replacingFirst(pad, "  - [ ] sub\n", "  - [x] sub\n"))
        let added = run("Buy Milk\nfix it #daypad\n").pad
        #expect(added.contains("## Daypad #personal\n- [ ] fix it\n- [ ] mac script\n"))
        #expect(added.contains("- [ ] p\n## Errands #personal\n- [ ] Buy Milk\n\n# Dec 2"))
        #expect(run("").pad == pad)
        #expect(run("TICK\n").pad == pad)
        let unticked = run("untick\nshipped (Work stuff)\nreview (Work stuff)\n").pad
        #expect(unticked == replacingFirst(pad, "- [x] shipped\n", "- [ ] shipped\n"))
    }

    @Test func groupsFollowTags() throws {
        let both = Pad.groups(try Pad.readDay(pad).sections)
        #expect(both.map(\.group) == ["Personal", "Work"])
        #expect(both.map(\.names) == [["Errands", "Daypad", "Plain"], ["Work stuff", "Plain"]])
        let twice = Pad.groups(try Pad.readDay("# D\n## A #personal\n## a #personal\n").sections)
        #expect(twice.map(\.group) == ["Personal"])
        #expect(twice.map(\.names) == [["Errands", "A"]])
    }

    @Test func addRequestFillsTheNamedSectionAndFallsBackToErrands() {
        let added = run("add\nwork stuff\nNew One #daypad\nsecond\n").pad
        #expect(added.contains("## Work stuff #work\n- [ ] second\n- [ ] New One #daypad\n- [x] shipped\n- [ ] review\n## Plain\n"))
        let missing = run("ADD\nGone\nx\n").pad
        #expect(missing.contains("## Errands #personal\n- [ ] x\n\n# Dec 2"))
        #expect(run("add\nDaypad\n").pad == pad)
        #expect(run("add\n").pad == pad)
    }

    @Test func subRequestGoesFirstUnderItsParent() {
        let got = run("sub\nmac script (Daypad)\nNew  Kid\nSUB\n").pad
        #expect(got.contains("- [ ] mac script\n  - [ ] New Kid\n  - [ ] sub\n  - [x] done sub\n"))
        let deep = run("sub\nsub (Daypad › mac script)\ndeep\n").pad
        #expect(deep.contains("  - [ ] sub\n    - [ ] deep\n  - [x] done sub\n"))
        let done = run("sub\nshipped (Work stuff)\nfollow up\n").pad
        #expect(done.contains("- [x] shipped\n  - [ ] follow up\n- [ ] review\n"))
        let orphan = run("sub\ngone (Daypad)\nOrphan\n").pad
        #expect(orphan.contains("## Errands #personal\n- [ ] Orphan\n\n# Dec 2"))
        #expect(run("sub\nmac script (Daypad)\n").pad == pad)
        #expect(run("sub\n").pad == pad)
    }

    @Test func historyListsFinishedWorkFromEarlierDays() {
        let older = "# Nov 30\n## Work stuff #work\n- [ ] a\n  - [x] b\n  - [ ] c\n- [x] d\n## Empty #work\n- [ ] e\n"
        let files = [(file: "dec", text: pad), (file: "nov", text: older)]
        #expect(Pad.history(files, days: 30) == [
            Day(day: "Nov 30", sections: [
                Snapshot.Section(name: "Work stuff", tasks: [
                    Snapshot.Item(text: "a", done: false, depth: 0, label: "a (Work stuff)"),
                    Snapshot.Item(text: "b", done: true, depth: 1, label: "b (Work stuff › a)"),
                    Snapshot.Item(text: "d", done: true, depth: 0, label: "d (Work stuff)"),
                ]),
            ], spot: .init(file: "nov", back: 0, day: "Nov 30")),
        ])
        #expect(Pad.history(files, days: 0).isEmpty)
        #expect(Pad.history([files[0]], days: 30).isEmpty)
        #expect(Pad.history(files, days: 30, open: true).map { $0.sections.map(\.tasks.count) } == [[1, 1], [4, 1]])
    }

    @Test func snapshotAlwaysHasErrandsAndTheTwoShelves() {
        let snap = Pad.snapshot(Pad.Files(pad: "# D\n## A #work\n- [ ] one\n  - [x] two\n"))
        #expect(snap == Snapshot(
            day: "D",
            groups: [
                Snapshot.Group(name: "Personal", sections: [Snapshot.Section(name: "Errands", tasks: [])]),
                Snapshot.Group(name: "Work", sections: [
                    Snapshot.Section(name: "A", tasks: [
                        Snapshot.Item(text: "one", done: false, depth: 0, label: "one (A)"),
                        Snapshot.Item(text: "two", done: true, depth: 1, label: "two (A › one)"),
                    ]),
                ]),
            ],
            bench: [],
            lists: []
        ))
    }

    @Test func editRequestsRenameRemoveAndMove() throws {
        let renamed = run("rename\nmac script (Daypad)\n  Mac   Script v2 \n").pad
        #expect(renamed.contains("- [ ] Mac Script v2\n  - [ ] sub\n"))
        #expect(try Pad.labels(renamed)["sub (Daypad › Mac Script v2)"] != nil)
        let kid = run("rename\ndone sub (Daypad › mac script)\nfinished\n").pad
        #expect(kid.contains("  - [x] finished\n"))
        #expect(run("rename\ngone (Daypad)\nx\n").pad == pad)
        #expect(run("rename\nmac script (Daypad)\n").pad == pad)
        let removed = run("rm\nmac script (Daypad)\nreview (Work stuff)\ngone (Plain)\n").pad
        #expect(removed.hasPrefix("# Dec 3\n## Daypad #personal\n## Work stuff #work\n- [x] shipped\n## Plain\n"))
        let moved = run("move\nmac script (Daypad)\nwork STUFF\n").pad
        #expect(moved.hasPrefix(
            "# Dec 3\n## Daypad #personal\n## Work stuff #work\n"
                + "- [x] shipped\n- [ ] review\n- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n"
                + "## Plain\n"
        ))
        let errands = run("move\np (Plain)\nErrands\n").pad
        #expect(errands.contains("## Plain\n## Errands #personal\n- [ ] p\n\n# Dec 2"))
        #expect(run("move\nmac script (Daypad)\nGone\n").pad == pad)
        #expect(run("move\nmac script (Daypad)\ndaypad\n").pad == pad)
        #expect(run("move\nmac script (Daypad)\n").pad == pad)
    }

    @Test func orderRequestRearrangesSiblingsInTheirSlots() {
        let text = "# D\n## S\n- [ ] t\n  - [ ] a\n    - [ ] a1\n  - [ ] b\nnote\n  - [x] c\n  - [ ] c\n- [ ] u\n"
        let got = run("order\nc (S › t)\na (S › t)\nb (S › t)\nc (S › t)\ngone (S › t)\n", text).pad
        #expect(got == "# D\n## S\n- [ ] t\n  - [x] c\n  - [ ] a\n    - [ ] a1\nnote\n  - [ ] b\n  - [ ] c\n- [ ] u\n")
        let top = run("order\nu (S)\nt (S)\n", text).pad
        #expect(top == "# D\n## S\n- [ ] u\n- [ ] t\n  - [ ] a\n    - [ ] a1\n  - [ ] b\nnote\n  - [x] c\n  - [ ] c\n")
        #expect(run("order\na1 (S › t › a)\na (S › t)\n", text).pad == text)
        #expect(run("order\n", text).pad == text)
    }

    @Test func promoteRequestMovesATaskUpOneLevel() {
        let text = "# D\n## S\n- [ ] t\n  - [ ] a\n    - [ ] a1\n  - [ ] b\nnote\n  - [x] c\n- [ ] u\n"
        #expect(run("promote\na1 (S › t › a)\n", text).pad == "# D\n## S\n- [ ] t\n  - [ ] a\n  - [ ] a1\n  - [ ] b\nnote\n  - [x] c\n- [ ] u\n")
        #expect(run("promote\nb (S › t)\na (S › t)\n", text).pad == "# D\n## S\n- [ ] t\nnote\n  - [x] c\n- [ ] a\n  - [ ] a1\n- [ ] b\n- [ ] u\n")
        #expect(run("promote\nu (S)\ngone (S › t)\n", text).pad == text)
        #expect(run("promote\n", text).pad == text)
        let got = run("tick\nmac script (Daypad)\n\u{1E}\npromote\nsub (Daypad › mac script)\n").pad
        #expect(got.contains("- [x] mac script\n  - [x] done sub\n- [ ] sub\n"))
        #expect(Pad.seed(got, on: on(2026, 12, 4)).hasPrefix("# Dec 4\n## Daypad #personal\n- [ ] sub\n"))
        let shelf = "# Bench\n## S\n- [ ] p\n  - [ ] k\n"
        #expect(run("promote\nk (S › p)\n", bench: shelf).bench == "# Bench\n## S\n- [ ] p\n- [ ] k\n")
    }

    @Test func nestRequestMovesTasksUnderAParent() {
        let text = "# D\n## S\n- [ ] t\n  - [ ] a\n    - [ ] a1\n  - [ ] b\nnote\n- [ ] u\n  - [x] u1\n- [ ] v\n## R\n- [ ] r\n"
        #expect(run("nest\nt (S)\nv (S)\n", text).pad == "# D\n## S\n- [ ] t\n  - [ ] a\n    - [ ] a1\n  - [ ] b\n  - [ ] v\nnote\n- [ ] u\n  - [x] u1\n## R\n- [ ] r\n")
        #expect(run("nest\na (S › t)\nu (S)\n", text).pad == "# D\n## S\n- [ ] t\n  - [ ] a\n    - [ ] a1\n    - [ ] u\n      - [x] u1\n  - [ ] b\nnote\n- [ ] v\n## R\n- [ ] r\n")
        #expect(run("nest\nt (S)\na1 (S › t › a)\n", text).pad == "# D\n## S\n- [ ] t\n  - [ ] a\n  - [ ] b\n  - [ ] a1\nnote\n- [ ] u\n  - [x] u1\n- [ ] v\n## R\n- [ ] r\n")
        for request in ["nest\na (S › t)\nt (S)\n", "nest\nt (S)\nt (S)\ngone (S)\n", "nest\ngone (S)\nv (S)\n", "nest\nt (S)\n", "nest\n"] {
            #expect(run(request, text).pad == text)
        }
        let shelf = "# Bench\n## S\n- [ ] p\n- [ ] k\n"
        #expect(run("nest\np (S)\nk (S)\n", "# D\n## S\n- [ ] z\n", bench: shelf).bench == "# Bench\n## S\n- [ ] p\n  - [ ] k\n")
    }

    @Test func batchAppliesEachPartInOrder() {
        let got = run("rename\nmac script (Daypad)\nscript\n\u{1E}\nmove\nscript (Daypad)\nPlain\n\u{1E}\ntick\nsub (Plain › script)\n").pad
        #expect(got.contains("## Plain\n- [ ] p\n- [ ] script\n  - [x] sub\n  - [x] done sub\n"))
        let ruled = run(Request.batch([Request.add("---", to: "S"), Request.rename("a (S)", to: "---")]), "# D\n## S\n- [ ] a\n").pad
        #expect(ruled == "# D\n## S\n- [ ] ---\n- [ ] ---\n")
    }

    @Test func benchRequestsShelveAndRestoreTasks() {
        let first = run("bench\nmac script (Daypad)\ngone (Daypad)\n")
        let text = first.pad, bench = first.bench
        #expect(text.hasPrefix("# Dec 3\n## Daypad #personal\n## Work stuff #work\n"))
        #expect(bench == "# Bench\n\n## Daypad #personal\n- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n")
        let more = run("bench\nreview (Work stuff)\np (Plain)\n", text, bench: bench).bench
        #expect(more == bench + "\n## Work stuff #work\n- [ ] review\n\n## Plain\n- [ ] p\n")
        let grown = run("add\ndaypad\nsecond\n", text).pad
        let shelf = run("bench\nsecond (Daypad)\n", grown, bench: bench).bench
        #expect(shelf.hasPrefix("# Bench\n\n## Daypad #personal\n- [ ] second\n"))
        #expect(shelf.hasSuffix("- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n"))
        let arranged = run("order\nmac script (Daypad)\nsecond (Daypad)\n", grown, bench: shelf)
        #expect(arranged.pad == grown)
        #expect(arranged.bench == "# Bench\n\n## Daypad #personal\n- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n- [ ] second\n")

        let back = run("unbench\nmac script (Daypad)\nplain\n", text, bench: bench)
        #expect(back.pad.contains("## Plain\n- [ ] p\n- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n"))
        #expect(back.bench == "# Bench\n\n## Daypad #personal\n")
        let gone = run("unbench\nmac script (Daypad)\nGone\n", text, bench: bench)
        #expect(gone.pad == text && gone.bench == bench)
        let errands = run("unbench\nmac script (Daypad)\nErrands\n", text, bench: bench).pad
        #expect(errands.contains("## Errands #personal\n- [ ] mac script\n  - [ ] sub\n"))
        let short = run("unbench\nmac script (Daypad)\n", text, bench: bench)
        #expect(short.pad == text && short.bench == bench)
    }

    @Test func editRequestsReachTheBench() {
        let first = run("bench\nmac script (Daypad)\n")
        let text = first.pad, bench = first.bench
        let ticked = run("tick\nsub (Daypad › mac script)\n", text, bench: bench)
        #expect(ticked.pad == text)
        #expect(ticked.bench.contains("  - [x] sub"))
        let renamed = run("rename\nmac script (Daypad)\nscript\n", text, bench: bench)
        #expect(renamed.pad == text)
        #expect(renamed.bench.contains("- [ ] script\n  - [ ] sub\n"))
        let subbed = run("sub\nmac script (Daypad)\nnew kid\n", text, bench: bench)
        #expect(subbed.pad == text)
        #expect(subbed.bench.contains("- [ ] mac script\n  - [ ] new kid\n  - [ ] sub\n"))
        let removed = run("rm\nsub (Daypad › mac script)\n", text, bench: bench)
        #expect(removed.pad == text)
        #expect(removed.bench.contains("- [ ] mac script\n  - [x] done sub\n"))
        let moved = run("move\nmac script (Daypad)\nPlain\n", text, bench: bench)
        #expect(moved.pad == text && moved.bench == bench)
        let both = run("unbench\nmac script (Daypad)\nDaypad\n\u{1E}\ntick\nmac script (Daypad)\n", text, bench: bench)
        #expect(both.pad.contains("## Daypad #personal\n- [x] mac script\n  - [ ] sub\n"))
        #expect(both.bench == "# Bench\n\n## Daypad #personal\n")
    }

    @Test func listRequestsKeepTheTypedCase() {
        #expect(run("section\nIdeas\nlist\n") == Pad.Files(pad: pad, bench: Pad.bench, lists: "# Lists\n## Ideas\n"))
        let lists = "# Lists\n## Ideas\n"
        let filled = run("add last\nideas\nBeard  Wash\nMucinex\nbeard wash\n", lists: lists)
        #expect(filled.pad == pad && filled.bench == Pad.bench)
        #expect(filled.lists == "# Lists\n## Ideas\n- [ ] Beard Wash\n- [ ] Mucinex\n")
        #expect(run("add\nideas\nLoofah\n", lists: filled.lists).lists == "# Lists\n## Ideas\n- [ ] Loofah\n- [ ] Beard Wash\n- [ ] Mucinex\n")
        let swapped = run("order\nMucinex (Ideas)\nBeard Wash (Ideas)\n", lists: filled.lists)
        #expect(swapped == Pad.Files(pad: pad, bench: Pad.bench, lists: "# Lists\n## Ideas\n- [ ] Mucinex\n- [ ] Beard Wash\n"))
        let renamed = run("rename\nMucinex (Ideas)\nLoofah\n", lists: filled.lists)
        #expect(renamed.lists == "# Lists\n## Ideas\n- [ ] Beard Wash\n- [ ] Loofah\n")
        let removed = run("rm\nMucinex (Ideas)\n", lists: filled.lists)
        #expect(removed == Pad.Files(pad: pad, bench: Pad.bench, lists: "# Lists\n## Ideas\n- [ ] Beard Wash\n"))
        #expect(run("tick\nMucinex (Ideas)\n", lists: filled.lists) == Pad.Files(pad: pad, bench: Pad.bench, lists: filled.lists))
        for skipped in ["section\nideas\npersonal\n", "section\nDaypad\nlist\n", "section\nErrands\nlist\n", "section\nX\nbogus\n", "section\nX\n"] {
            #expect(run(skipped, lists: lists) == Pad.Files(pad: pad, bench: Pad.bench, lists: lists))
        }
        let tagged = run("section\nGym  Days\nwork\n").pad
        #expect(tagged.contains("## Plain\n- [ ] p\n## Gym Days #work\n\n# Dec 2"))
        let fallback = run("add\nGone\nx\n", lists: lists).pad
        #expect(fallback.contains("## Errands #personal\n- [ ] x\n"))
        #expect(Pad.boxed("# Lists\n## A\n- one\n  - two\n- [x] three\n") == "# Lists\n## A\n- [ ] one\n  - [ ] two\n- [x] three\n")
        #expect(Pad.boxed("## A\n- [x] a\n  b\nc\n- d\n\n- [ ]\n") == "## A\n- [x] a\n  - [ ] b\n- [ ] c\n- [ ] d\n\n- [ ]\n")
        #expect(Pad.plain("## A\n- [ ] one\n- [x] two\n") == "## A\n- one\n- two\n")
    }

    @Test func lastRequestsGoAfterEverySibling() {
        let mixed = "# D\n## S\n- [ ] a\n  - [ ] k\n- [x] b\n  - [x] c\nnote\n## T\n"
        #expect(run(Request.add("n", to: "s", last: true), mixed).pad
            == "# D\n## S\n- [ ] a\n  - [ ] k\n- [x] b\n  - [x] c\n- [ ] n\nnote\n## T\n")
        #expect(run(Request.add("n", to: "s", last: true), "# D\n## S\n## T\n").pad == "# D\n## S\n- [ ] n\n## T\n")
        #expect(run(Request.add("A", to: "S", last: true), mixed).pad == mixed)
        let nested = "# D\n## S\n- [ ] a\n  - [ ] k\n    - [ ] deep\n- [ ] b\n"
        #expect(run(Request.sub("n", under: "a (S)", last: true), nested).pad
            == "# D\n## S\n- [ ] a\n  - [ ] k\n    - [ ] deep\n  - [ ] n\n- [ ] b\n")
        #expect(run(Request.sub("n", under: "b (S)", last: true), nested).pad
            == "# D\n## S\n- [ ] a\n  - [ ] k\n    - [ ] deep\n- [ ] b\n  - [ ] n\n")
    }

    @Test func retitleRenamesEverywhereAndRefusesClashes() {
        let bench = "# Bench\n\n## daypad #personal\n- [ ] later\n\n## Gone #work\n- [ ] g\n"
        let lists = "# Lists\n## Ideas\n- [ ] Mucinex\n"
        let renamed = run("retitle\ndaypad\nDay  Pad\n", bench: bench, lists: lists)
        #expect(renamed.pad == replacingFirst(pad, "## Daypad #personal", "## Day Pad #personal"))
        #expect(renamed.bench == bench.replacingOccurrences(of: "## daypad #personal", with: "## Day Pad #personal"))
        #expect(renamed.lists == lists)
        let notes = run("retitle\nIdeas\nNotes\n", bench: bench, lists: lists)
        #expect(notes == Pad.Files(pad: pad, bench: bench, lists: "# Lists\n## Notes\n- [ ] Mucinex\n"))
        let cased = run("retitle\nPlain\nPLAIN\n", bench: bench, lists: lists).pad
        #expect(cased.contains("## PLAIN\n- [ ] p\n"))
        let skipped = [
            "retitle\nDaypad\nPlain\n", "retitle\nDaypad\nideas\n", "retitle\nPlain\nGone\n", "retitle\nErrands\nChores\n",
            "retitle\nDaypad\nErrands\n", "retitle\nDaypad\n", "retitle\nMissing\nX\n",
        ]
        for request in skipped {
            #expect(run(request, bench: bench, lists: lists) == Pad.Files(pad: pad, bench: bench, lists: lists))
        }
    }

    @Test func regroupChangesTheTagInTodayAndTheBench() {
        let bench = "# Bench\n\n## daypad #personal\n- [ ] later\n"
        let work = run("regroup\nDAYPAD\nwork\n", bench: bench)
        #expect(work.pad == replacingFirst(pad, "## Daypad #personal", "## Daypad #work"))
        #expect(work.bench == "# Bench\n\n## daypad #work\n- [ ] later\n")
        #expect(Pad.snapshot(work).group("Daypad") == "Work")
        let both = run("regroup\nWork stuff\nboth\n")
        #expect(both.pad == replacingFirst(pad, "## Work stuff #work", "## Work stuff #both"))
        #expect(Pad.snapshot(both).group("Work stuff") == "Both")
        #expect(run("regroup\nPlain\npersonal\n").pad == replacingFirst(pad, "## Plain\n", "## Plain #personal\n"))
        for request in ["regroup\nDaypad\nlist\n", "regroup\nDaypad\n", "regroup\nMissing\nwork\n"] {
            #expect(run(request, bench: bench) == Pad.Files(pad: pad, bench: bench))
        }
        let errands = "# D\n## Errands #personal\n- [ ] a\n"
        #expect(run("regroup\nErrands\nwork\n", errands).pad == errands)
    }

    struct MergeCase: Sendable, CustomTestStringConvertible {
        var name: String
        var ours: String
        var theirs: String
        var result: String
        var testDescription: String { name }
    }

    static let mergeCases: [MergeCase] = {
        let d = "## Errands #personal\n"
        return [
            MergeCase(name: "same", ours: "# Dec 4\n\(d)- [x] a\nnote\n", theirs: "# Dec 4\n\(d)- [x] a\nnote\n", result: "# Dec 4\n\(d)- [x] a\nnote\n"),
            MergeCase(
                name: "tick plus add",
                ours: "# Dec 4\n\(d)- [x] a\n- [ ] b\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n- [ ] b\n- [ ] c\n",
                result: "# Dec 4\n\(d)- [x] a\n- [ ] b\n- [ ] c\n"
            ),
            MergeCase(
                name: "done wins, case ignored",
                ours: "# Dec 4\n\(d)- [ ] Buy Milk\n",
                theirs: "# Dec 4\n\(d)- [x] buy milk\n",
                result: "# Dec 4\n\(d)- [x] Buy Milk\n"
            ),
            MergeCase(
                name: "new day only in theirs",
                ours: "# Dec 3\n\(d)- [ ] a\n- [ ] z\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n\n# Dec 3\n\(d)- [ ] a\n",
                result: "# Dec 4\n\(d)- [ ] a\n\n# Dec 3\n\(d)- [ ] a\n- [ ] z\n"
            ),
            MergeCase(
                name: "both started the day",
                ours: "# Dec 4\n\(d)- [x] a\n- [ ] b\n\n# Dec 3\n\(d)- [ ] a\n- [ ] b\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n- [x] b\n\n# Dec 3\n\(d)- [ ] a\n- [ ] b\n",
                result: "# Dec 4\n\(d)- [x] a\n- [x] b\n\n# Dec 3\n\(d)- [ ] a\n- [ ] b\n"
            ),
            MergeCase(
                name: "subtask under same parent",
                ours: "# Dec 4\n\(d)- [ ] a\n  - [ ] s1\n- [ ] b\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n  - [ ] s2\n    - [ ] deep\n- [ ] b\n",
                result: "# Dec 4\n\(d)- [ ] a\n  - [ ] s1\n  - [ ] s2\n    - [ ] deep\n- [ ] b\n"
            ),
            MergeCase(
                name: "section only in theirs",
                ours: "# Dec 4\n\(d)- [ ] a\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n## Work #work\n- [ ] w\n",
                result: "# Dec 4\n\(d)- [ ] a\n## Work #work\n- [ ] w\n"
            ),
            MergeCase(
                name: "notes stay",
                ours: "# Dec 4\n\(d)- [ ] a\nnote line\n",
                theirs: "# Dec 4\n\(d)- [ ] a\n- [ ] c\n",
                result: "# Dec 4\n\(d)- [ ] a\n- [ ] c\nnote line\n"
            ),
        ]
    }()

    @Test(arguments: PadTests.mergeCases) func mergeKeepsEveryTask(_ c: MergeCase) {
        #expect(Pad.merge(c.ours, c.theirs) == c.result)
    }

    @Test func pickTicksOneTaskInTodaysBlock() throws {
        let one = try Pad.pick("tick", [("Daypad", "sub")], in: pad)
        #expect(one.count == 1)
        #expect(one.text == replacingFirst(pad, "  - [ ] sub\n", "  - [x] sub\n"))
        let dup = try Pad.pick("tick", [("s", "dup")], in: "# D\n## S\n- [x] dup\n- [ ] dup\n")
        #expect(dup.count == 1)
        #expect(dup.text == "# D\n## S\n- [x] dup\n- [x] dup\n")
        let done = try Pad.pick("tick", [("Work stuff", "shipped")], in: pad)
        #expect(done.count == 0)
        #expect(done.text == pad)
        let undone = try Pad.pick("untick", [("Work stuff", "shipped")], in: pad)
        #expect(undone.count == 1)
        #expect(undone.text == replacingFirst(pad, "- [x] shipped\n", "- [ ] shipped\n"))
    }

    @Test func pickRemovesTasksWithTheirSubtasks() throws {
        let sub = try Pad.pick("rm", [("Daypad", "sub")], in: pad)
        #expect(sub.count == 1)
        #expect(sub.text == replacingFirst(pad, "  - [ ] sub\n", ""))
        let bare = replacingFirst(pad, "- [ ] mac script\n  - [ ] sub\n  - [x] done sub\n", "")
        for pairs in [[("Daypad", "mac script")], [("Daypad", "mac script"), ("Daypad", "sub")]] {
            let all = try Pad.pick("rm", pairs, in: pad)
            #expect(all.count == 3)
            #expect(all.text == bare)
        }
        let dup = "# D\n## S\n- [ ] dup\n- [ ] dup\n"
        #expect(try Pad.pick("rm", [("s", "dup")], in: dup).text == "# D\n## S\n- [ ] dup\n")
        let both = try Pad.pick("rm", [("s", "dup"), ("s", "dup")], in: dup)
        #expect(both.count == 2)
        #expect(both.text == "# D\n## S\n")
    }

    @Test(arguments: ["tick", "untick", "rm"]) func pickRefusesATaskThatIsNotInTodaysBlock(_ verb: String) {
        let error = #expect(throws: Pad.Missing.self) { try Pad.pick(verb, [("Daypad", "nope")], in: pad) }
        #expect(error?.localizedDescription == "no task \"nope\" in \"## Daypad\"")
        #expect(throws: Pad.Missing.self) { try Pad.pick(verb, [("Daypad", "sub"), ("Daypad", "old")], in: pad) }
        #expect(throws: Pad.Missing.self) { try Pad.pick(verb, [("Errands", "old errand")], in: pad) }
    }

    @Test func rebaseKeepsBothSidesEdits() {
        #expect(Pad.rebase("a\nb\nc", mine: "A\nb\nc", theirs: "a\nB\nc") == "A\nB\nc")
        #expect(Pad.rebase("a\nb\nc", mine: "a\nc", theirs: "a\nb\nc\nd") == "a\nc\nd")
        #expect(Pad.rebase("a\nb", mine: "a\nx\nb", theirs: "a\nx\nb") == "a\nx\nb")
        #expect(Pad.rebase("a\nb", mine: "a1\nb", theirs: "a2\nb") == "a1\na2\nb")
        #expect(Pad.rebase("a\nb", mine: "b", theirs: "a\nb2") == "b2")
    }

    @Test func rebaseKeepsSubtasksWithTheirParent() {
        let x = "- [ ] X\n  - [ ] Email", y = "- [ ] Y\n  - [ ] Email"
        let a = "- [ ] A\n  - [x] Email", d = "- [x] D\n  - [x] Email"
        #expect(Pad.rebase("", mine: x, theirs: y) == x + "\n" + y)
        #expect(Pad.rebase("", mine: x, theirs: x + "\n" + y) == x + "\n" + y)
        #expect(Pad.rebase(a, mine: "", theirs: a + "\n" + d) == d)
        #expect(Pad.rebase(a + "\n- [ ] c", mine: "- [ ] c\n" + a, theirs: a + "\n" + d + "\n- [ ] c") == d + "\n- [ ] c\n" + a)
        #expect(Pad.rebase(a, mine: "- [ ] A2\n  - [x] Email", theirs: d + "\n" + a) == "- [ ] A2\n  - [x] Email\n" + d)
        #expect(Pad.rebase("- [ ] p", mine: "- [ ] p\n- [ ] z", theirs: "- [ ] p\n  - [ ] sub") == "- [ ] p\n  - [ ] sub\n- [ ] z")
        #expect(Pad.rebase(a, mine: "", theirs: a + "\n  - [ ] new") == a + "\n  - [ ] new")
    }

    @Test func visibleHidesFinishedBlocksUnlessKept() {
        let body = "- [x] a\n  - [x] k\n- [x] b\n  - [ ] open\n- [ ] c\n  - [x] sub\n- [x] d"
        #expect(Pad.visible(body, keep: []) == "- [x] b\n  - [ ] open\n- [ ] c\n  - [x] sub")
        #expect(Pad.visible(body, keep: ["a", "d"]) == body)
    }

    @Test func cleanDropsEmptyItemsAndGuardsHeadings() {
        #expect(Pad.clean("- [ ] a\n- [ ] \n## x\n# y\n\n") == "- [ ] a\n ## x\n # y")
        #expect(Pad.clean("- [ ] \n  - [ ] k\n- \n- [ ] \n  - [ ] ") == "- [ ] \n  - [ ] k")
    }
}

struct BoxTests {
    let d = "## Errands #personal\n"
    let pad = "2026/12-december/sprintpad.md"

    private func on(_ year: Int, _ month: Int, _ day: Int, second: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12, second: second))!
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func put(_ text: String, _ path: String, in root: URL) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func text(_ path: String, in root: URL) -> String? {
        try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func snapshot(_ state: Box.State) -> Snapshot? {
        if case .ready(let snapshot) = state { return snapshot }
        return nil
    }

    private func stamps(_ state: Box.State) -> [String: Int] {
        let sections = snapshot(state)?.groups.flatMap(\.sections) ?? []
        return Dictionary(uniqueKeysWithValues: sections.map { ($0.name, $0.edited ?? -1) })
    }

    @Test func loadFoldsADuplicateMonthFile() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let copy = "2026/12-december/sprintpad 2.md"
        let main = "# Dec 4\n\(d)- [ ] a\n"
        let other = "# Dec 4\n\(d)- [ ] b\n"
        try put(main, pad, in: root)
        try put(other, copy, in: root)
        let tasks = { (state: Box.State) in snapshot(state)?.groups.flatMap(\.sections).flatMap(\.tasks).map(\.text).sorted() }
        #expect(tasks(Box.load(root: root, now: on(2026, 12, 4))) == ["a", "b"])
        #expect(text(copy, in: root) == other)
        #expect(text(pad, in: root) == main)
        #expect(tasks(Box.load(writing: true, root: root, now: on(2026, 12, 4))) == ["a", "b"])
        #expect(text(copy, in: root) == nil)
        #expect(text(pad, in: root)?.contains("- [ ] a") == true)
        #expect(text(pad, in: root)?.contains("- [ ] b") == true)
    }

    @Test func loadIgnoresANonNumberedMonthCopy() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let copy = "2026/12-december/sprintpad copy.md"
        let other = "# Dec 4\n\(d)- [ ] b\n"
        try put("# Dec 4\n\(d)- [ ] a\n", pad, in: root)
        try put(other, copy, in: root)
        let tasks = snapshot(Box.load(writing: true, root: root, now: on(2026, 12, 4)))?.groups.flatMap(\.sections).flatMap(\.tasks).map(\.text)
        #expect(tasks == ["a"])
        #expect(text(copy, in: root) == other)
    }

    @Test(arguments: ["bench.md", "lists.md"])
    func anUndownloadedShelfBlocksLoadAndEdits(_ shelf: String) throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [ ] a\n", pad, in: root)
        try put("", ".\(shelf).icloud", in: root)
        #expect(Box.load(writing: true, root: root, now: on(2026, 12, 4)) == .loading)
        #expect(throws: CocoaError.self) { try Box.send(Request.bench(["a (Errands)"]), root: root, now: on(2026, 12, 4)) }
        #expect(text(shelf, in: root) == nil)
    }

    @Test func prefsWaitForAnUndownloadedFile() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Box.prefs(root: root) == Prefs())
        try put("", ".prefs.json.icloud", in: root)
        #expect(Box.prefs(root: root) == nil)
    }

    @Test func loadStartsTheDayOnceAndWritesIt() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 3\n\(d)- [x] a\n- [ ] b\n", pad, in: root)
        let started = "# Dec 4\n\(d)- [ ] b\n\n# Dec 3\n\(d)- [x] a\n- [ ] b\n"
        let state = Box.load(writing: true, root: root, now: on(2026, 12, 4))
        #expect(text(pad, in: root) == started)
        #expect(snapshot(state)?.day == "Dec 4")
        _ = Box.load(writing: true, root: root, now: on(2026, 12, 4))
        #expect(text(pad, in: root) == started)
    }

    @Test func loadTurnsPlainLinesIntoTasks() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = "\n# Dec 3\n\(d)- [x] b\nold\n"
        try put("# Dec 4\n\(d)- [ ] a\n  why\nbuy stamps\n" + old, pad, in: root)
        let boxed = "# Dec 4\n\(d)- [ ] a\n  - [ ] why\n- [ ] buy stamps\n" + old
        _ = Box.load(writing: true, root: root, now: on(2026, 12, 4))
        #expect(text(pad, in: root) == boxed)
        _ = Box.load(writing: true, root: root, now: on(2026, 12, 4))
        #expect(text(pad, in: root) == boxed)
    }

    @Test func readOnlyLoadStartsTheDayInMemoryOnly() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = "# Dec 3\n\(d)- [x] a\n- [ ] b\n"
        try put(before, pad, in: root)
        let state = Box.load(root: root, now: on(2026, 12, 4))
        #expect(snapshot(state)?.day == "Dec 4")
        #expect(snapshot(state)?.groups.flatMap(\.sections).flatMap(\.tasks).map(\.text) == ["b"])
        #expect(text(pad, in: root) == before)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("edits").path))
    }

    @Test func todayReadsAndEditWritesTheNewDay() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = "# Dec 3\n\(d)- [x] a\n- [ ] b\n"
        try put(before, pad, in: root)
        #expect(Box.today(root: root, now: on(2026, 12, 4)) == "# Dec 4\n\(d)- [ ] b\n\n" + before)
        #expect(text(pad, in: root) == before)
        try Box.edit(root: root, now: on(2026, 12, 4)) { try Pad.pick("tick", [("Errands", "b")], in: $0).text }
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [x] b\n\n" + before)
    }

    @Test func loadStartsANewMonthFileOnce() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let next = "2027/01-january/sprintpad.md"
        let before = "# Dec 31\n\(d)- [x] a\n- [ ] b\n"
        try put(before, pad, in: root)
        for _ in 0..<2 {
            _ = Box.load(writing: true, root: root, now: on(2027, 1, 1))
            #expect(text(next, in: root) == "# Jan 1\n\(d)- [ ] b\n")
            #expect(text(pad, in: root) == before)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("2027/02-february").path))
    }

    @Test func historyReadsThePreviousMonthAcrossARollover() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 31\n\(d)- [x] a\n- [ ] b\n", pad, in: root)
        try put("# Jan 1\n\(d)- [ ] b\n", "2027/01-january/sprintpad.md", in: root)
        #expect(Box.history(root: root, now: on(2027, 1, 1)).map(\.day) == ["Dec 31"])
    }

    @Test func aPastDayEditChangesOnlyThatDay() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), nov = "2026/11-november/sprintpad.md"
        let december = "# Dec 4\n\(d)- [ ] a\n\n# Dec 1\n\(d)- [ ] a\n"
        try put(december, pad, in: root)
        try put("# Dec 1\n\(d)- [ ] a\n\n# Nov 12\n\(d)- [x] a\n\n# Nov 12\n\(d)- [x] a\n  - [x] k\n", nov, in: root)
        let days = Box.history(open: true, root: root, now: now)
        #expect(days.map(\.day) == ["Dec 1", "Dec 1", "Nov 12", "Nov 12"])
        #expect(Set(days.map(\.id)).count == 4)
        let spots = days.compactMap(\.spot)
        _ = try Box.send(Request.tick("a (Errands)"), to: spots[1], root: root, now: now)
        _ = try Box.send(Request.untick("a (Errands)"), to: spots[2], root: root, now: now)
        _ = try Box.send(Request.rm(["a (Errands)"]), to: spots[3], root: root, now: now)
        #expect(text(pad, in: root) == december)
        #expect(text(nov, in: root) == "# Dec 1\n\(d)- [x] a\n\n# Nov 12\n\(d)- [ ] a\n\n# Nov 12\n\(d)")
        let old = Snapshot.Item(text: "a", done: false, depth: 0, label: "a (Errands)")
        _ = try Box.send(Typed(old: old, spot: spots[0], text: "b"), root: root, now: now)
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] a\n\n# Dec 1\n\(d)- [ ] b\n")
    }

    @Test func aPastDayEditRefusesAMovedDayOrAMissingFile() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), start = "# Dec 4\n\(d)- [ ] a\n\n# Dec 3\n\(d)- [ ] a\n"
        try put(start, pad, in: root)
        let file = "2026/12-december"
        for spot in [Day.Spot(file: file, back: 0, day: "Dec 2"), .init(file: file, back: 5, day: "Dec 3")] {
            #expect(throws: Pad.Changed.self) { try Box.send(Request.tick("a (Errands)"), to: spot, root: root, now: now) }
        }
        try put("", "2026/11-november/.sprintpad.md.icloud", in: root)
        let gone = Day.Spot(file: "2026/11-november", back: 0, day: "Nov 30")
        #expect(throws: CocoaError.self) { try Box.send(Request.tick("a (Errands)"), to: gone, root: root, now: now) }
        #expect(text(pad, in: root) == start)
    }

    @Test func sendEditsTodaysBlockAndReturnsTheNewState() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 3\n\(d)- [x] a\n", pad, in: root)
        let now = on(2026, 12, 4)
        _ = try Box.send(Request.add("Buy Milk", to: "Errands"), root: root, now: now)
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] Buy Milk\n\n# Dec 3\n\(d)- [x] a\n")
        let state = try Box.send(Request.tick("Buy Milk (Errands)"), root: root, now: now)
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [x] Buy Milk\n\n# Dec 3\n\(d)- [x] a\n")
        let milk = snapshot(state)?.groups.flatMap(\.sections).flatMap(\.tasks).first { $0.text == "Buy Milk" }
        #expect(milk?.done == true)
    }

    @Test func firstLaunchStartsAPadOnlyOnRequest() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 16)
        #expect(Box.load(writing: true, root: root, now: now) == .empty)
        #expect(throws: CocoaError.self) { try Box.send(Request.add("x", to: "Errands"), root: root, now: now) }
        #expect(text(pad, in: root) == nil)
        let state = try Box.start(root: root, now: now)
        #expect(snapshot(state)?.day == "Dec 16")
        #expect(text(pad, in: root) == "# Dec 16\n")
        let kept = "# Dec 16\n\(d)- [ ] kept\n"
        try put(kept, pad, in: root)
        _ = try Box.start(root: root, now: now)
        #expect(text(pad, in: root) == kept)
    }

    @Test func benchAndListsLiveInTheirOwnFiles() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [ ] a\n- [ ] b\n", pad, in: root)
        let now = on(2026, 12, 4)
        let state = try Box.send(Request.bench(["b (Errands)"]), root: root, now: now)
        #expect(text("bench.md", in: root) == "# Bench\n\n\(d)- [ ] b\n")
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] a\n")
        #expect(snapshot(state)?.bench?.map(\.name) == ["Errands"])
        _ = try Box.send(Request.section("Gym", kind: "list"), root: root, now: now)
        _ = try Box.send(Request.add("Arms", to: "Gym"), root: root, now: now)
        #expect(text("lists.md", in: root) == "# Lists\n## Gym\n- Arms\n")
    }

    @Test func stampsFollowEachSectionsLastChange() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)## Work #work\n- [ ] w\n", pad, in: root)
        let t1 = on(2026, 12, 4), t2 = on(2026, 12, 4, second: 30)
        let first = Int(t1.timeIntervalSince1970), second = Int(t2.timeIntervalSince1970)
        #expect(stamps(Box.load(writing: true, root: root, now: t1)) == ["Errands": first, "Work": first])
        let state = try Box.send(Request.add("x", to: "Errands"), root: root, now: t2)
        #expect(stamps(state) == ["Errands": second, "Work": first])
        let t3 = on(2026, 12, 4, second: 40), t4 = on(2026, 12, 4, second: 50)
        _ = try Box.send(Request.section("Gym", kind: "list"), root: root, now: t2)
        let listed = try Box.send(Request.add("Arms", to: "Gym"), root: root, now: t3)
        #expect(snapshot(listed)?.lists?.first?.edited == Int(t3.timeIntervalSince1970))
        let benched = try Box.send(Request.bench(["w (Work)"]), root: root, now: t4)
        #expect(stamps(benched) == ["Errands": second, "Work": Int(t4.timeIntervalSince1970)])
    }

    @Test func aNewDayIsNotAnEdit() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [x] a\n- [ ] b\n", pad, in: root)
        let t1 = on(2026, 12, 4), first = Int(t1.timeIntervalSince1970)
        _ = Box.load(writing: true, root: root, now: t1)
        for writing in [false, true, true] {
            let state = Box.load(writing: writing, root: root, now: on(2026, 12, 5))
            #expect(snapshot(state)?.day == "Dec 5")
            #expect(stamps(state) == ["Errands": first])
        }
    }

    @Test func anotherDevicesEditTimeWinsUntilTheNextEdit() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [ ] a\n", pad, in: root)
        let edits = root.appendingPathComponent("edits"), away = root.appendingPathComponent("away.json")
        func at(_ n: Int) -> Date { on(2026, 12, 4, second: n) }
        func time(_ state: Box.State) -> Int? { stamps(state)["Errands"] }
        func seconds(_ n: Int) -> Int { Int(at(n).timeIntervalSince1970) }
        _ = Box.load(writing: true, root: root, now: at(1))
        _ = try Box.send(Request.add("x", to: "Errands"), root: root, now: at(2))
        let names = try FileManager.default.contentsOfDirectory(atPath: edits.path)
        try #require(names.count == 1)
        try FileManager.default.moveItem(at: edits.appendingPathComponent(names[0]), to: away)
        #expect(time(Box.load(writing: true, root: root, now: at(3))) == seconds(3))
        try FileManager.default.moveItem(at: away, to: edits.appendingPathComponent("phone.json"))
        #expect(time(Box.load(writing: true, root: root, now: at(4))) == seconds(2))
        _ = try Box.send(Request.rm(["x (Errands)"]), root: root, now: at(5))
        #expect(time(try Box.send(Request.add("x", to: "Errands"), root: root, now: at(6))) == seconds(6))
        #expect(time(Box.load(writing: true, root: root, now: at(7))) == seconds(6))
    }

    private func sync(
        _ root: URL, _ base: Pad.Page?, _ mine: Pad.Page?, in section: String = "Errands", list: Bool = false, day: Int = 4
    ) throws -> Pad.Page {
        try Box.sync(section, list: list, base: base, mine: mine, root: root, now: on(2026, 12, day)).page
    }

    @Test func syncKeepsAHiddenFinishedTaskBesideAnEdit() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [ ] a\n- [x] done\n- [ ] b\n", pad, in: root)
        var shown = try sync(root, nil, nil)
        shown.tasks = Pad.visible(shown.tasks, keep: [])
        _ = try sync(root, shown, Pad.Page(tasks: "- [ ] a2\n- [ ] b"))
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] a2\n- [x] done\n- [ ] b\n")
    }

    @Test func syncMergesAnOutsideChange() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n\(d)- [ ] a\n- [ ] b\n- [ ] c\n", pad, in: root)
        let page = try sync(root, Pad.Page(tasks: "- [ ] a\n- [ ] b"), Pad.Page(tasks: "- [ ] a2\n- [ ] b"))
        #expect(page.tasks == "- [ ] a2\n- [ ] b\n- [ ] c")
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] a2\n- [ ] b\n- [ ] c\n")
    }

    @Test func syncMovesALineBetweenThePadAndTheBench() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let both = "# Dec 4\n\(d)- [ ] a\n- [ ] b\n"
        try put(both, pad, in: root)
        let up = Pad.Page(tasks: "- [ ] a\n- [ ] b"), down = Pad.Page(tasks: "- [ ] a", bench: "- [ ] b")
        _ = try sync(root, up, down)
        #expect(text(pad, in: root) == "# Dec 4\n\(d)- [ ] a\n")
        #expect(text("bench.md", in: root) == "# Bench\n\n\(d)- [ ] b\n")
        _ = try sync(root, down, up)
        #expect(text(pad, in: root) == both)
        #expect(text("bench.md", in: root) == "# Bench\n\n\(d)")
    }

    @Test func syncLandsALateEditInTheNewDay() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = "# Dec 4\n\(d)- [x] done\n- [ ] a\n"
        try put(old, pad, in: root)
        _ = try sync(root, Pad.Page(tasks: "- [ ] a"), Pad.Page(tasks: "- [ ] a2"), day: 5)
        #expect(text(pad, in: root) == "# Dec 5\n\(d)- [ ] a2\n\n" + old)
    }

    @Test func syncWritesNothingForAMissingSection() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = "# Dec 4\n\(d)- [ ] a\n"
        try put(before, pad, in: root)
        #expect(throws: Pad.Gone.self) {
            try sync(root, Pad.Page(tasks: "- [ ] w"), Pad.Page(tasks: "- [ ] w2", bench: "- [ ] x"), in: "Work")
        }
        #expect(text(pad, in: root) == before)
        #expect(text("bench.md", in: root) == nil)
    }

    @Test func syncAddsAMissingErrandsHeading() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n## Work #work\n- [ ] w\n\n# Dec 3\n\(d)- [ ] old\n", pad, in: root)
        _ = try sync(root, Pad.Page(), Pad.Page(tasks: "- [ ] milk"))
        #expect(text(pad, in: root) == "# Dec 4\n## Work #work\n- [ ] w\n\(d)- [ ] milk\n\n# Dec 3\n\(d)- [ ] old\n")
    }

    @Test func renamingAVanishedTaskFails() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), before = "# Dec 4\n\(d)- [x] b\n\n# Dec 3\n\(d)- [x] b\n"
        try put(before, pad, in: root)
        let old = Snapshot.Item(text: "a", done: true, depth: 0, label: "a (Errands)")
        for spot in [nil, Day.Spot(file: "2026/12-december", back: 0, day: "Dec 3")] {
            #expect(throws: Pad.Lost.self) {
                try Box.send(Typed(old: old, spot: spot, text: "c"), root: root, now: now)
            }
        }
        #expect(text(pad, in: root) == before)
    }

    @Test func syncRefusesAnUndownloadedBench() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = "# Dec 4\n\(d)- [ ] a\n"
        try put(before, pad, in: root)
        try put("", ".bench.md.icloud", in: root)
        #expect(throws: CocoaError.self) { try sync(root, Pad.Page(tasks: "- [ ] a"), Pad.Page(tasks: "- [ ] a2")) }
        #expect(text(pad, in: root) == before)
        #expect(text("bench.md", in: root) == nil)
    }

    @Test func syncRoundTripsAList() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 4\n", pad, in: root)
        try put("# Lists\n## Gym\n- Arms\n", "lists.md", in: root)
        let shown = try sync(root, nil, nil, in: "Gym", list: true)
        #expect(shown == Pad.Page(tasks: "- Arms"))
        let mine = Pad.Page(tasks: "- Arms\n  - Curls\n- Legs")
        #expect(try sync(root, shown, mine, in: "Gym", list: true) == mine)
        #expect(text("lists.md", in: root) == "# Lists\n## Gym\n- Arms\n  - Curls\n- Legs\n")
    }

    @Test func addingATaskThatIsAlreadyThereThrows() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), day = "# Dec 4\n## Errands #personal\n- [x] Buy milk\n  - [ ] oat\n"
        try put(day, pad, in: root)
        let twin = Pad.Twin(task: "buy milk", home: "Errands")
        for request in [Request.add("buy  milk", to: "Errands"), Request.sub("Oat", under: "Buy milk (Errands)")] {
            #expect(throws: Pad.Twin.self) { try Box.send(request, root: root, now: now, lost: twin) }
        }
        #expect(text(pad, in: root) == day)
        _ = try Box.send(Request.add("eggs", to: "Errands"), root: root, now: now, lost: twin)
        #expect(text(pad, in: root)?.contains("- [ ] eggs\n") == true)
    }

    @Test func addingATaskWithSubtasksSavesThemTogether() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), head = "# Dec 4\n## Errands #personal\n"
        let day = head + "- [x] Buy milk\n  - [ ] oat\n"
        try put(day, pad, in: root)
        let twin = Pad.Twin(task: "buy milk", home: "Errands")
        #expect(throws: Pad.Twin.self) {
            try Box.send(Request.add("buy milk", to: "Errands"), then: (["x"], "buy milk (Errands)", "Errands"), root: root, now: now, lost: twin)
        }
        #expect(text(pad, in: root) == day)
        _ = try Box.send(Request.add("eggs", to: "Errands"), then: (["brown", "dozen"], "eggs (Errands)", "Errands"), root: root, now: now, lost: twin)
        _ = try Box.send(Request.sub("Bread", under: "Buy milk (Errands)", last: true),
                         then: (["rye"], "Bread (Errands › Buy milk)", "Buy milk"), root: root, now: now, lost: twin)
        #expect(text(pad, in: root) == head
            + "- [ ] eggs\n  - [ ] brown\n  - [ ] dozen\n- [x] Buy milk\n  - [ ] oat\n  - [ ] Bread\n    - [ ] rye\n")
    }

    @Test func sameNamedParentsKeepTheirOwnSubtasks() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), head = "# Dec 4\n## Work #work\n"
        let one = "- [ ] Release 1\n  - [ ] Testing\n    - [ ] Unit tests\n", two = "- [ ] Release 2\n  - [ ] Testing\n"
        try put(head + one + two, pad, in: root)
        let label = "Unit tests (Work › Release 2 › Testing)"
        _ = try Box.send(Request.sub("Unit tests", under: "Testing (Work › Release 2)"), then: (["Login"], label, "Testing"), root: root, now: now)
        #expect(text(pad, in: root) == head + one + two + "    - [ ] Unit tests\n      - [ ] Login\n")
        _ = try Box.send(Request.rename(label, to: "Checks"), root: root, now: now)
        #expect(text(pad, in: root) == head + one + two + "    - [ ] Checks\n      - [ ] Login\n")
        _ = try Box.send(Request.rename("Checks (Work › Release 2 › Testing)", to: "Unit tests"), root: root, now: now)
        _ = try Box.send(Request.rm([label]), root: root, now: now)
        #expect(text(pad, in: root) == head + one + two)
    }

    @Test func addingSubtasksWhereTheHomeIsGoneSavesNothing() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), day = "# Dec 4\n## Errands #personal\n- [ ] a\n", lists = "# Lists\n## Gym\n- Legs\n"
        try put(day, pad, in: root)
        try put(lists, "lists.md", in: root)
        #expect(throws: Pad.Lost.self) {
            try Box.send(Request.add("Plant", to: "Garden"), then: (["Soil"], "Plant (Garden)", "Garden"), root: root, now: now)
        }
        #expect(throws: Pad.Lost.self) {
            try Box.send(Request.sub("Plant", under: "Beds (Errands)"), then: (["Soil"], "Plant (Errands › Beds)", "Beds"), root: root, now: now)
        }
        #expect(text(pad, in: root) == day)
        _ = try Box.send(Request.add("Arms", to: "Gym"), then: (["Curls"], "Arms (Gym)", "Gym"), root: root, now: now)
        #expect(text("lists.md", in: root) == "# Lists\n## Gym\n- Arms\n  - Curls\n- Legs\n")
    }

    @Test func addingABenchedTaskIsRefused() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try Box.refuseBenched("Call Bob", in: "Errands", root: root)
        try put("# Bench\n\n## Errands #personal\n- [ ] Call Bob\n  - [ ] number\n", "bench.md", in: root)
        #expect(throws: Pad.Benched.self) { try Box.refuseBenched("call bob", in: "errands", root: root) }
        try Box.refuseBenched("number", in: "Errands", root: root)
        try Box.refuseBenched("Call Bob", in: "Work", root: root)
        try put("", ".bench.md.icloud", in: root)
        try FileManager.default.removeItem(at: root.appendingPathComponent("bench.md"))
        #expect(throws: CocoaError.self) { try Box.refuseBenched("Call Bob", in: "Errands", root: root) }
    }

    @Test func editingAMissingTaskThrowsAndSavesNothing() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), day = "# Dec 4\n## Errands #personal\n- [ ] a\n"
        try put(day, pad, in: root)
        let gone = Snapshot.Item(text: "Gone", done: false, depth: 0, label: "Gone (Errands)")
        let edit = Request.batch([Request.rename(gone.label, to: "x"), Request.sub("kid", under: "x (Errands)")])
        #expect(throws: Pad.Lost.self) { try Box.send(edit, task: gone, root: root, now: now) }
        #expect(text(pad, in: root) == day)
        let here = Snapshot.Item(text: "a", done: false, depth: 0, label: "a (Errands)")
        _ = try Box.send(Request.order([here.label]), task: here, root: root, now: now)
        _ = try Box.send(Request.bench([here.label]), task: here, root: root, now: now)
        _ = try Box.send(Request.rename(here.label, to: "b"), task: here, root: root, now: now)
        #expect(text("bench.md", in: root)?.contains("- [ ] b\n") == true)
    }

    @Test func aDayThatCannotBeWrittenReportsTheFailure() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        try put("# Dec 3\n## Errands #personal\n- [ ] a\n", pad, in: root)
        let month = root.appendingPathComponent(pad).deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: month)
        var failures = 0
        _ = Box.load(writing: true, root: root, now: on(2026, 12, 4)) { _ in failures += 1 }
        #expect(failures == 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: month)
        _ = Box.load(writing: true, root: root, now: on(2026, 12, 4)) { _ in failures += 1 }
        #expect(failures == 1)
    }

    @Test func editingAListItemStaysInsideIt() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = on(2026, 12, 4), day = "# Dec 4\n\(d)- [ ] a\n"
        try put(day, pad, in: root)
        try put("# Lists\n## Points\n- United\n  - Status\n    - Gold\n- Delta\n  - Status\n    - Gold\n- IHG\n", "lists.md", in: root)
        let snap = try #require(snapshot(Box.load(root: root, now: now)))
        var edit = try #require(Edit("Delta (Points)", in: snap))
        #expect(edit.list)
        #expect(!edit.benched)
        let gold = try #require(edit.subs.firstIndex { $0.text == "Gold" })
        edit.subs[gold].text = "Silver"
        edit.add("45,000 miles")
        _ = try Box.send(Request.batch(edit.requests()), item: edit.top, root: root, now: now)
        let after = "# Lists\n## Points\n- United\n  - Status\n    - Gold\n- Delta\n  - 45,000 miles\n  - Status\n    - Silver\n- IHG\n"
        #expect(text("lists.md", in: root) == after)
        #expect(text(pad, in: root) == day)
        let gone = Snapshot.Item(text: "Gone", done: false, depth: 0, label: "Gone (Points)")
        #expect(throws: Pad.Lost.self) {
            try Box.send(Request.rename(gone.label, to: "x"), item: gone, root: root, now: now)
        }
        #expect(text("lists.md", in: root) == after)
    }
}
