import Foundation

struct Fail: LocalizedError { let errorDescription: String? }

struct Listing: Encodable {
    let day: String
    let sections: [Pad.Section]
}

let usage = "usage: pad [--root DIR] list | add TEXT | (tick | untick | rm) SECTION TEXT [SECTION TEXT ...]"

func run(_ cmd: String, _ rest: [String], in root: URL) throws -> String {
    guard let text = Box.today(root: root) else { throw Fail(errorDescription: "no readable sprintpad under \(root.path)") }
    var out = ""
    switch cmd {
    case "list":
        let (day, sections) = try Pad.readDay(text)
        let json = JSONEncoder()
        json.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        out = String(decoding: try json.encode(Listing(day: day, sections: sections)), as: UTF8.self)
    case "add":
        guard !squeeze(rest[0]).isEmpty else { throw Fail(errorDescription: "empty task") }
        try Box.edit(root: root) { text in
            let (section, task) = try Pad.route(text, rest[0])
            let (new, changed) = try Pad.addTask(text, task, to: section)
            if changed { try Box.refuseBenched(task, in: section, root: root) }
            out = "\(changed ? "added" : "already there"): \(section) <- \(task)"
            return new
        }
    default:
        let pairs = stride(from: 0, to: rest.count, by: 2).map { (section: rest[$0], task: rest[$0 + 1]) }
        try Box.edit(root: root) { text in
            let (new, count) = try Pad.pick(cmd, pairs, in: text)
            out = "\(["tick": "ticked", "untick": "unticked", "rm": "removed"][cmd]!): \(count)"
            return new
        }
    }
    return out
}

var args = Array(CommandLine.arguments.dropFirst())
var root = URL(fileURLWithPath: NSHomeDirectory())
    .appendingPathComponent("Library/Mobile Documents")
    .appendingPathComponent(Box.container.replacingOccurrences(of: ".", with: "~"))
    .appendingPathComponent("Documents")
if args.first == "--root", args.count > 1 {
    root = URL(fileURLWithPath: args[1])
    args.removeFirst(2)
}
let cmd = args.first ?? ""
var rest = Array(args.dropFirst())
if rest.first == "--" { rest.removeFirst() }
let valid = switch cmd {
case "list": rest.isEmpty
case "add": rest.count == 1
case "tick", "untick", "rm": !rest.isEmpty && rest.count.isMultiple(of: 2)
default: false
}
guard valid else {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
}
do {
    print(try run(cmd, rest, in: root.resolvingSymlinksInPath()))
} catch {
    FileHandle.standardError.write(Data("pad: \(error.localizedDescription)\n".utf8))
    exit(1)
}
