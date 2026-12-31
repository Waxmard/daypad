import XCTest

@MainActor class PadCase: XCTestCase {
    let app = XCUIApplication()
    private(set) var root = URL(fileURLWithPath: "/tmp/daypad-ui-\(UUID().uuidString)")

    override func setUp() async throws {
        continueAfterFailure = false
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        _ = try Box.start(root: root)
        for task in ["Buy milk", "Call mom", "Plan trip"] { try send(Request.add(task, to: "Errands", last: true)) }
        app.launchEnvironment["DAYPAD_BOX"] = root.path
    }

    override func tearDown() async throws {
        app.terminate()
        try FileManager.default.removeItem(at: root)
    }

    func send(_ request: String) throws { _ = try Box.send(request, root: root) }

    func find(_ label: String) -> XCUIElement { app.descendants(matching: .any)[label].firstMatch }

    func see(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(find(label).waitForExistence(timeout: 10), "\(label) is not on screen", file: file, line: line)
    }

    func press(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        see(label, file: file, line: line)
        find(label).tap()
    }

    func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
    }

    func open(_ name: String, showing card: String) {
        openTab(name)
        if !find(card).waitForExistence(timeout: 3) { app.navigationBars.buttons.firstMatch.tap() }
        see(card)
    }

    func openErrands() {
        app.launch()
        open("Tasks", showing: "Errands, 3 open")
        press("Errands, 3 open")
        see("Standup")
    }

    func saved(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ check: (Snapshot) -> Bool) {
        let end = Date.now.addingTimeInterval(5)
        repeat {
            if case .ready(let snapshot) = Box.load(root: root), check(snapshot) { return }
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        } while Date.now < end
        XCTFail("The saved pad does not show: \(what)", file: file, line: line)
    }
}

extension Snapshot {
    var errands: [Item] { groups.flatMap(\.sections).first { $0.name == "Errands" }?.tasks ?? [] }
}

final class FlowTests: PadCase {
    func testAdd() {
        openErrands()
        press("Add task")
        let field = app.textFields["Task"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Walk dog")
        app.buttons["Add"].tap()
        see("Tick Walk dog")
        saved("Walk dog in Errands") { $0.errands.contains { $0.text == "Walk dog" } }
    }

    func testTick() {
        openErrands()
        press("Tick Buy milk")
        see("Untick Buy milk")
        saved("Buy milk ticked") { $0.errands.contains { $0.text == "Buy milk" && $0.done } }
    }

    func testReorder() {
        openErrands()
        see("Plan trip")
        let x = app.frame.width - 50, page = app.coordinate(withNormalizedOffset: .zero)
        let from = page.withOffset(CGVector(dx: x, dy: find("Buy milk").frame.midY))
        let to = page.withOffset(CGVector(dx: x, dy: find("Plan trip").frame.maxY + 60))
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0)
        saved("Buy milk last") { $0.errands.map(\.text) == ["Call mom", "Plan trip", "Buy milk"] && $0.errands.allSatisfy { $0.depth == 0 } }
        XCTAssertGreaterThan(find("Buy milk").frame.minY, find("Plan trip").frame.maxY)
        press("Tick Buy milk")
        see("Untick Buy milk")
        saved("Buy milk ticked after the drag") { $0.errands.contains { $0.text == "Buy milk" && $0.done } }
    }

    func testBench() {
        openErrands()
        press("Call mom")
        press("Send to Bench")
        see("Bench tasks")
        saved("Call mom on the bench") { pad in
            !pad.errands.contains { $0.text == "Call mom" } && (pad.bench ?? []).flatMap(\.tasks).contains { $0.text == "Call mom" }
        }
    }
}
