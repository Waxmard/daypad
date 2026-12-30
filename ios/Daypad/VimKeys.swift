struct VimKeys {
    enum Mode { case normal, visual, lines }

    struct Stroke: Equatable {
        var op = ""
        var key: String
        var n: Int?
    }

    enum Result: Equatable { case wait, beep, run(Stroke) }

    private static func list(_ keys: String) -> Set<String> { Set(keys.split(separator: " ").map(String.init)) }
    private static let inside = list("h l w W b B e E 0 ^ $ ; ,")
    private static let between = list("j k G gg")
    private static let pages = list("^d ^u pageup pagedown return / n N")
    private static let objects = Set("wW()b{}B[]<>\"'`".flatMap { ["i\($0)", "a\($0)"] })
    private static let ops = list("d c y > < gu gU")
    private static let finds = list("f F t T")
    private static let edits = list("d c y x s > < ~ u U gu gU p P v V esc space")
    private static let moves = inside.union(between).union(objects)
    private static let normal = inside.union(between).union(pages).union(list(
        "i a I A o O x s D C S Y J p P ~ . u ^r v V esc space tab backtab zo zc zR gt gT ^n ^b ^p ^h ^j ^k ^l ?"))
    private static let visual = moves.union(pages).union(edits)
    private static let lines = between.union(pages).union(edits)
    private static let same = ["down": "j", "up": "k", "left": "h", "right": "l", "home": "^", "end": "$", "delete": "h", "forward": "x", " ": "space"]
    private static let most = 99_999

    private var typed = ""
    private var op = ""
    private var before: Int?
    private var count: Int?

    mutating func press(_ key: String, _ mode: Mode) -> Result {
        if key == "esc" || key == "^[" || key == "^c" && mode == .normal {
            let fresh = typed.isEmpty && op.isEmpty && count == nil
            self = VimKeys()
            return fresh ? .run(Stroke(key: "esc")) : .wait
        }
        if typed == "r" || Self.finds.contains(typed) { return key.count == 1 ? run(typed + key) : drop() }
        let key = key == "^c" ? "y" : Self.same[key] ?? key
        if typed.isEmpty, key.count == 1, let digit = Int(key), digit > 0 || count != nil {
            count = min((count ?? 0) * 10 + digit, Self.most)
            return .wait
        }
        let all = typed + key
        if !op.isEmpty, all == op || all == op.suffix(1) { return run("line") }
        let keys = !op.isEmpty ? Self.moves : mode == .normal ? Self.normal : mode == .visual ? Self.visual : Self.lines
        if keys.contains(all) { return run(all) }
        if op.isEmpty, mode == .normal, Self.ops.contains(all) {
            self = VimKeys(op: all, before: count)
            return .wait
        }
        let finding = Self.finds.contains(all) && mode != .lines || all == "r" && mode == .normal && op.isEmpty
        guard !key.isEmpty, finding || keys.contains(where: { $0.hasPrefix(all) }) else { return drop() }
        typed = all
        return .wait
    }

    private mutating func drop() -> Result {
        self = VimKeys()
        return .beep
    }

    private mutating func run(_ key: String) -> Result {
        let n = before == nil && count == nil ? nil : min((before ?? 1) * (count ?? 1), Self.most)
        defer { self = VimKeys() }
        return .run(Stroke(op: op, key: key, n: n))
    }
}
