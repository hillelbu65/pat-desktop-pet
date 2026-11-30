import Foundation

public struct ApprovalRequest: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public var action: String
    public var detail: String?
    public var recipient: String?
    public var amount: String?
    /// A type-level phrase, such as "send an email", with no recipient or amount.
    public var genericAction: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        action: String,
        detail: String? = nil,
        recipient: String? = nil,
        amount: String? = nil,
        genericAction: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.action = action
        self.detail = detail
        self.recipient = recipient
        self.amount = amount
        self.genericAction = genericAction
        self.createdAt = createdAt
    }
}

public enum ApprovalHeadline {
    /// While details are hidden the title names the kind of action, never a recipient or amount.
    public static func phrase(action: String, genericAction: String?, detailsHidden: Bool) -> String {
        guard detailsHidden else { return action }
        if let genericAction {
            let trimmed = genericAction.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        let lower = action.lowercased()
        if lower.contains("email") || lower.contains("mail") { return "send an email" }
        if lower.contains("screen") { return "look at the screen" }
        return "continue"
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case allowed
    case denied
}
