import SwiftUI

@main
struct DaypadApp: App {
    #if os(macOS)
    var body: some Scene {
        Window("Daypad", id: "pad") {
            TodayView().frame(minWidth: 820, minHeight: 560)
                .containerBackground(Theme.bg, for: .window)
                .toolbarBackground(Theme.bg, for: .windowToolbar)
        }
        .defaultWindowPlacement { _, context in
            let screen = context.defaultDisplay.visibleRect.size
            return WindowPlacement(size: CGSize(width: min(1800, screen.width), height: min(1250, screen.height)))
        }
        .commands { Menus() }
        Settings { SettingsView() }
    }
    #else
    init() {
        UITextField.appearance().clearButtonMode = .whileEditing
    }

    var body: some Scene {
        WindowGroup {
            TodayView()
        }
    }
    #endif
}

#if os(macOS)
struct SettingsView: View {
    @AppStorage("textSize") private var textSize = 18.0
    @AppStorage("vim") private var vim = false

    var body: some View {
        Form {
            Toggle(isOn: $vim) {
                Text("Vim keys")
                Text("Use Vim in Tasks, sections and lists, and Vim-style keys in Done.")
            }
            LabeledContent("Text size") {
                HStack {
                    Slider(value: $textSize, in: 12...30, step: 1).labelsHidden().accessibilityLabel("Text size").frame(width: 200)
                    Text("\(Int(textSize))").monospacedDigit().frame(width: 24, alignment: .trailing)
                    Button("Reset") { textSize = 18 }.disabled(textSize == 18)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct Menus: Commands {
    @AppStorage("textSize") private var textSize = 18.0

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Item("New Task", .add, "n")
            Item("New Section or List", .section, "n", [.command, .option])
        }
        CommandMenu("Task") { TaskItems() }
        CommandMenu("Go") {
            Item("Tasks", .page("next"), "1")
            Item("Done", .page("done"), "2")
            Divider()
            Item("Find a Page", .find, "f")
            Item("Next Section", .next, .rightArrow, [.command, .option])
            Item("Previous Section", .previous, .leftArrow, [.command, .option])
        }
        CommandGroup(replacing: .sidebar) { Item("Show or Hide Sidebar", .sidebar, "b") }
        CommandGroup(before: .toolbar) {
            Item("Switch All, Work, Personal", .filter, "f", [.command, .shift])
            Divider()
            Button("Bigger Text") { textSize = min(textSize + 1, 30) }.keyboardShortcut("=")
            Button("Smaller Text") { textSize = max(textSize - 1, 12) }.keyboardShortcut("-")
            Button("Actual Size") { textSize = 18 }.keyboardShortcut("0")
            Divider()
        }
        CommandGroup(replacing: .help) { Item("Keyboard Shortcuts", .keys, "?") }
    }

    private struct Item: View {
        let title: String
        let command: RowCommand
        let key: KeyEquivalent?
        let with: EventModifiers

        init(_ title: String, _ command: RowCommand, _ key: KeyEquivalent? = nil, _ with: EventModifiers = .command) {
            (self.title, self.command, self.key, self.with) = (title, command, key, with)
        }

        var body: some View {
            Button(title) {
                if NSApp.mainWindow?.attachedSheet == nil { Rows.shared.send(command) } else { Rows.beep() }
            }
            .keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: with) })
        }
    }

    private struct TaskItems: View {
        var body: some View {
            Item("New Subtask", .sub, "n", [.command, .shift])
            Item("Tick or Untick", .tick, "c", [.command, .shift])
            Divider()
            Item("Move Up", .move(.earlier), .upArrow, [.command, .option])
            Item("Move Down", .move(.later), .downArrow, [.command, .option])
            Item("Indent", .move(.nest), "]")
            Item("Outdent", .move(.promote), "[")
            Item("Move to Top", .top)
            Menu("Move to Section") {
                ForEach(Rows.shared.sections.filter { $0 != Rows.shared.home }, id: \.self) { Item($0, .send($0)) }
            }
            Divider()
            Item("Show or Hide Subtasks", .fold)
            Item("Show All Subtasks", .unfoldAll, "e")
            Item("Hide All Subtasks", .foldAll, "e", [.command, .shift])
            Divider()
            Item("Bench or Bring Back", .bench, "b", [.command, .shift])
            Item("Delete", .delete)
        }
    }
}
#endif
