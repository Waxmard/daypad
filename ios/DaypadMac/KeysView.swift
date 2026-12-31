import SwiftUI

struct KeysView: View {
    @Environment(\.dismiss) private var dismiss

    private static let menus = [
        ("Tasks, sections and lists", [("return", "New task below"), ("tab ⇧tab", "Make a subtask, move it out"),
                                       ("delete", "At the start, join the task above"), ("⌘Z ⇧⌘Z", "Undo, redo")]),
        ("Tasks", [("⌘N", "New task"), ("⇧⌘N", "New subtask"), ("⌥⌘N", "New section or list"), ("⇧⌘C", "Tick or untick"), ("⌘] ⌘[", "Indent, outdent"),
                   ("⌥⌘↑ ⌥⌘↓", "Move up, down"), ("⇧⌘B", "Bench or bring back")]),
        ("Selected task in Done", [("up down", "Select a task"), ("home end", "First, last task"), ("return", "Type in the task"),
                                   ("space", "Tick or untick"), ("delete", "Delete"), ("esc", "Clear the selection")]),
        ("Subtasks", [("⌘E", "Show all"), ("⇧⌘E", "Hide all")]),
        ("Go to", [("⌘1", "Tasks"), ("⌘2", "Done"), ("⌘F", "Find a page"), ("⌥⌘→ ⌥⌘←", "Next, previous section")]),
        ("View", [("⇧⌘F", "Switch All, Work, Personal"), ("⌘B", "Show or hide the sidebar"), ("⌘= ⌘-", "Bigger, smaller text"), ("⌘0", "Actual size"), ("⌘,", "Settings"), ("⌘?", "This list")]),
    ]
    private static let vimRows = [
        ("Move in Tasks, sections and lists", [("h j k l", "Left, down, up, right"), ("w b e", "Next, previous word, word end"), ("0 $", "Start, end of the task"),
                                               ("gg G", "First, last task"), ("ctrl+d ctrl+u", "Half a page down, up"), ("f t ; ,", "Jump to a character, again, back"),
                                               ("/ n N", "Search, next, previous")]),
        ("Edit", [("i a I A", "Type at the cursor, start or end"), ("jk", "Leave insert mode"), ("d c y", "Delete, change, copy: dd, cw, yiw"), ("x s r", "Delete, change, replace a letter"),
                  ("p P", "Paste after, before"), ("J", "Join the task below"), ("~ gu gU", "Swap, lower, upper case"), ("v V", "Select letters, tasks"),
                  (".", "Repeat the last edit"), ("u ctrl+r", "Undo, redo")]),
        ("Tasks and subtasks", [("o O", "New task below, above"), ("space", "Tick or untick"), (">> << tab ⇧tab", "Indent, outdent"), ("ctrl+t ctrl+d", "Indent, outdent while typing"),
                                ("zo zc", "Show, hide subtasks"), ("zR", "Show all subtasks")]),
        ("Panes in Tasks", [("ctrl+h j k l", "Go to the pane left, below, above, right")]),
        ("Selected task in Done", [("j k", "Select a task"), ("gg G", "First, last task"), ("i", "Type in the task"), ("o", "New task"), ("dd", "Delete"), ("/", "Find a page")]),
        ("Sidebar", [("ctrl+h", "Go to the sidebar"), ("j k", "Next, previous page"), ("gg G", "First, last page"), ("l esc ctrl+l", "Back to the page"), ("f", "Switch All, Work, Personal")]),
        ("Everywhere", [("ctrl+p", "Find a page"), ("gt gT ctrl+n ctrl+b", "Next, previous section"), ("?", "This list")]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Keyboard Shortcuts").font(Theme.type(.largeTitle, .bold)).accessibilityAddTraits(.isHeader)
                        Text("To change a menu shortcut, open System Settings > Keyboard > Keyboard Shortcuts > App Shortcuts, add Daypad and type the menu item's exact name. This list keeps showing the original keys.")
                            .font(Theme.type(.footnote)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    grid(Self.menus)
                    Text("With Vim keys on in Settings").font(Theme.type(.title, .bold)).accessibilityAddTraits(.isHeader)
                    grid(Self.vimRows)
                }
                .padding(32)
            }
            HStack {
                Spacer()
                Button { dismiss() } label: { Text("Done").sized() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(minWidth: 700, idealWidth: 1000, minHeight: 440, idealHeight: 720)
        .background(Theme.bg)
        .onExitCommand { dismiss() }
    }

    private func grid(_ groups: [(String, [(String, String)])]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 290 * Theme.scale), spacing: 24, alignment: .topLeading)], alignment: .leading, spacing: 28) {
            ForEach(groups, id: \.0) { group, rows in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group).font(Theme.type(.headline)).foregroundStyle(Theme.accent).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(rows, id: \.0) { keys, name in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(keys).bold().frame(width: 104 * Theme.scale, alignment: .leading)
                                Text(name).foregroundStyle(Theme.muted)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .font(Theme.type(.footnote))
                }
            }
        }
    }
}
