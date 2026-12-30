import AppIntents
import Observation

@MainActor @Observable final class Router {
    static let shared = Router()
    var adding = false
    var editing: String?
    var renaming: Snapshot.Section?
    var folded: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "folded") ?? []) {
        didSet { UserDefaults.standard.set(Array(folded), forKey: "folded") }
    }
}

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Daypad Task"
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Router.shared.adding = true
        return .result()
    }
}
