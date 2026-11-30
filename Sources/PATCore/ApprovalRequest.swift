import Foundation

public struct ApprovalRequest: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public var action: String
    public var detail: String?
    public var recipient: String?
    public var amount: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        action: String,
        detail: String? = nil,
        recipient: String? = nil,
        amount: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.action = action
        self.detail = detail
        self.recipient = recipient
        self.amount = amount
        self.createdAt = createdAt
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case allowed
    case denied
}
