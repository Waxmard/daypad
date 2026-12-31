import XCTest

final class ProbeTests: PadCase {
    override func setUp() async throws {
        try await super.setUp()
        app.launchArguments += ["-folded", "()"]
    }

    private func drag(_ from: CGFloat, to: CGFloat, inset: CGFloat = 50) {
        let x = app.frame.width - inset, page = app.coordinate(withNormalizedOffset: .zero)
        page.withOffset(CGVector(dx: x, dy: from))
            .press(forDuration: 0.1, thenDragTo: page.withOffset(CGVector(dx: x, dy: to)), withVelocity: .slow, thenHoldForDuration: 0)
    }

    private func openErrands(_ n: Int) {
        app.launch()
        open("Tasks", showing: "Errands, \(n) open")
        press("Errands, \(n) open")
        see("Standup")
        see("Plan trip")
    }

    private func order(_ names: [String]) {
        var last: [String] = []
        let end = Date.now.addingTimeInterval(5)
        repeat {
            if case .ready(let pad) = Box.load(root: root) { last = pad.errands.map { "\($0.depth)\($0.text)" } }
            if last.map({ String($0.dropFirst()) }) == names { return }
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        } while Date.now < end
        XCTFail("saved \(last); milk \(find("Buy milk").frame) trip \(find("Plan trip").frame) hotel \(find("Book hotel").frame) bags \(find("Pack bags").frame)")
    }

    private func dragMilk() {
        openErrands(3)
        drag(find("Buy milk").frame.midY, to: find("Plan trip").frame.minY - 15)
        order(["Call mom", "Buy milk", "Plan trip"])
    }

    func testP1Dragged() {
        dragMilk()
        print("PROBE title \(find("Buy milk").frame) tick \(find("Tick Buy milk").frame) call \(find("Tick Call mom").frame) count \(app.buttons.matching(identifier: "Tick Buy milk").count) hittable \(find("Tick Buy milk").isHittable)")
        press("Tick Buy milk")
        see("Untick Buy milk")
    }

    func testP2Neighbor() {
        dragMilk()
        press("Tick Call mom")
        see("Untick Call mom")
    }

    func testP3Stayed() {
        dragMilk()
        press("Tick Plan trip")
        see("Untick Plan trip")
    }

    func testP4Menu() {
        openErrands(3)
        find("Plan trip").press(forDuration: 1)
        press("Move to Top")
        order(["Plan trip", "Buy milk", "Call mom"])
        let end = Date.now.addingTimeInterval(5)
        while find("Plan trip").frame.minY > find("Buy milk").frame.minY, Date.now < end { RunLoop.current.run(until: .now.addingTimeInterval(0.2)) }
        XCTAssertLessThan(find("Plan trip").frame.minY, find("Buy milk").frame.minY)
        press("Tick Plan trip")
        see("Untick Plan trip")
    }

    func testP5Count() throws {
        try send(Request.sub("Book hotel", under: Request.label("Plan trip", in: "Errands"), last: true))
        openErrands(4)
        drag(find("Plan trip").frame.midY, to: find("Buy milk").frame.minY - 10)
        order(["Plan trip", "Book hotel", "Buy milk", "Call mom"])
        press("Subtasks of Plan trip")
        let count = find("Subtasks of Plan trip")
        let done = expectation(for: NSPredicate(format: "value CONTAINS 'collapsed'"), evaluatedWith: count)
        wait(for: [done], timeout: 5)
    }

    func testP6Section() throws {
        try send(Request.section("Home", kind: "personal"))
        try send(Request.add("Paint wall", to: "Home", last: true))
        app.launch()
        open("Tasks", showing: "Errands, 3 open")
        see("Home, 1 open")
        let from = find("Errands, 3 open").frame.midY, to = find("Home, 1 open").frame.midY
        XCTAssertGreaterThan(to, from)
        drag(from, to: to + 40, inset: 42)
        let end = Date.now.addingTimeInterval(5)
        var names: [String] = []
        repeat {
            names = Box.prefs(root: root)?.sectionOrder ?? []
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        } while names.isEmpty && Date.now < end
        let home = try XCTUnwrap(names.firstIndex(of: "Home")), errands = try XCTUnwrap(names.firstIndex(of: "Errands"))
        XCTAssertLessThan(home, errands)
        press("Tick Buy milk")
        see("Untick Buy milk")
        XCTAssertFalse(find("Standup").exists)
    }

    func testP7Subtask() throws {
        try send(Request.sub("Book hotel", under: Request.label("Plan trip", in: "Errands"), last: true))
        try send(Request.sub("Pack bags", under: Request.label("Plan trip", in: "Errands"), last: true))
        openErrands(5)
        see("Pack bags")
        drag(find("Book hotel").frame.midY, to: find("Pack bags").frame.maxY)
        order(["Buy milk", "Call mom", "Plan trip", "Pack bags", "Book hotel"])
        press("Tick Book hotel")
        see("Untick Book hotel")
    }

    private func finger(_ task: String, x: CGFloat) {
        print("PROBE \(task) title \(find(task).frame) tick \(find("Tick \(task)").frame)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: find(task).frame.midY)).tap()
        see("Untick \(task)")
    }

    func testP8FingerTask() {
        openErrands(3)
        let x = find("Tick Buy milk").frame.midX
        drag(find("Buy milk").frame.midY, to: find("Plan trip").frame.minY - 15)
        order(["Call mom", "Buy milk", "Plan trip"])
        finger("Buy milk", x: x)
    }

    func testP9FingerSection() throws {
        try send(Request.section("Home", kind: "personal"))
        try send(Request.add("Paint wall", to: "Home", last: true))
        app.launch()
        open("Tasks", showing: "Errands, 3 open")
        let x = find("Tick Buy milk").frame.midX, y = find("Buy milk").frame.midY
        drag(find("Errands, 3 open").frame.midY, to: find("Home, 1 open").frame.midY + 40, inset: 42)
        let end = Date.now.addingTimeInterval(5)
        while find("Buy milk").frame.midY <= y, Date.now < end { RunLoop.current.run(until: .now.addingTimeInterval(0.2)) }
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertGreaterThan(find("Buy milk").frame.midY, y)
        finger("Buy milk", x: x)
    }

    func testP10FingerSubtask() throws {
        try send(Request.sub("Book hotel", under: Request.label("Plan trip", in: "Errands"), last: true))
        try send(Request.sub("Pack bags", under: Request.label("Plan trip", in: "Errands"), last: true))
        openErrands(5)
        let x = find("Tick Book hotel").frame.midX
        drag(find("Book hotel").frame.midY, to: find("Pack bags").frame.maxY)
        order(["Buy milk", "Call mom", "Plan trip", "Pack bags", "Book hotel"])
        finger("Book hotel", x: x)
    }
}
