import XCTest

final class AuditTests: PadCase {
    func testLargestText() throws {
        try send(Request.sub("Book hotel", under: Request.label("Plan trip", in: "Errands")))
        try send(Request.section("Groceries", kind: "list"))
        try send(Request.add("Eggs", to: "Groceries"))
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        open("Tasks", showing: "Errands, 4 open")
        try send(Request.tick(Request.label("Buy milk", in: "Errands")))
        see("Errands, 3 open")
        continueAfterFailure = true

        try audit("Tasks")
        press("New section")
        see("Create")
        try audit("New Section")
        press("Cancel")
        press("Add task")
        see("Add to")
        try audit("Add Task")
        press("Cancel")

        press("Errands, 3 open")
        see("Plan trip")
        try audit("Errands")
        press("Standup")
        see("Errands Standup")
        try audit("Standup")
        app.navigationBars.buttons["Done"].tap()
        press("Plan trip")
        see("Edit Task")
        try audit("Edit Task")
        press("Cancel")

        openTab("Done")
        see("Buy milk")
        try audit("Done")
        press("Day")
        app.buttons["All days"].firstMatch.tap()

        open("Lists", showing: "Groceries, 1, item")
        press("Groceries, 1, item")
        see("Eggs")
        try audit("Groceries")
        app.navigationBars.buttons.firstMatch.tap()
        see("Groceries, 1, item")
        try audit("Lists")
    }

    private func audit(_ screen: String) throws {
        let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch, app.keyboards.firstMatch].filter(\.exists).map(\.frame)
            + app.segmentedControls.allElementsBoundByIndex.map(\.frame)
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription, .hitRegion, .trait]) { issue in
            guard let element = issue.element, element.exists else { return true }
            let frame = element.frame, middle = CGPoint(x: frame.midX, y: frame.midY)
            if bars.contains(where: { $0.contains(middle) }) { return true }
            if issue.auditType == .textClipped, element.elementType == .textField { return true }
            print("AUDIT \(screen): \(issue.compactDescription) | \(element.elementType.rawValue) \(element.label) \(frame)")
            return false
        }
    }
}
