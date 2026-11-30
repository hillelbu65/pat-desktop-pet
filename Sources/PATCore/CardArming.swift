import Foundation

public enum CardControl: Equatable, Sendable {
    case close
    case escape
    case primary
}

/// One clock for the approval card and the update card.
/// Close works before focus. Escape works once the card is focused.
/// The primary control waits until the card has been both visible and focused for a second,
/// and losing focus starts that second over.
public struct CardArming: Equatable, Sendable {
    public static let armDelay: TimeInterval = 1

    public var visible = false
    public var focused = false
    public private(set) var armed = false
    public private(set) var visibleSince: Date?
    public private(set) var focusedSince: Date?

    public init() {}

    public mutating func note(visible: Bool, focused: Bool, now: Date) {
        if !visible {
            self.visible = false
            self.focused = false
            visibleSince = nil
            focusedSince = nil
            armed = false
            return
        }
        if visibleSince == nil { visibleSince = now }
        self.visible = true
        if focused {
            if focusedSince == nil { focusedSince = now }
        } else {
            focusedSince = nil
            armed = false
        }
        self.focused = focused
        armed = allows(.primary, now: now)
    }

    public func allows(_ control: CardControl, now: Date) -> Bool {
        switch control {
        case .close:
            return true
        case .escape:
            return focused
        case .primary:
            guard visible, focused, let visibleSince, let focusedSince else { return false }
            return now.timeIntervalSince(visibleSince) >= Self.armDelay
                && now.timeIntervalSince(focusedSince) >= Self.armDelay
        }
    }

    public func progress(now: Date) -> Double {
        guard visible, focused, let focusedSince else { return 0 }
        return min(1, max(0, now.timeIntervalSince(focusedSince) / Self.armDelay))
    }
}
