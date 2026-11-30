import Foundation

/// Body state for Pebble. Capturing is not a case: it is an overlay flag
/// that can be on during any of these, including hidden and paused.
public enum PebbleState: String, CaseIterable, Codable, Sendable {
    case idle
    case listening
    case thinking
    case working
    case needsApproval
    case done
    case error
    case hidden
    case paused
    case sleep

    public var menuTitle: String {
        switch self {
        case .idle: return "Idle"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .working: return "Working"
        case .needsApproval: return "Needs approval"
        case .done: return "Done"
        case .error: return "Something went wrong"
        case .hidden: return "Hidden"
        case .paused: return "Paused"
        case .sleep: return "Asleep"
        }
    }

    public var next: PebbleState {
        let all = Array(Self.allCases)
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}
