import Foundation

public enum CardControl: Equatable, Sendable {
    case close
    case escape
    case primary
}

public enum CardKey: Equatable, Sendable {
    case escape
    case `return`
    case e
}

public enum CardKeyEffect: Equatable, Sendable {
    case none
    case dismiss
    case approve
}

public enum CardApproval {
    /// Return and the Approve click share this gate.
    /// A future Edit action must never approve without returning to the card and its 1 s arming.
    public static func mayApprove(detailsHidden: Bool, armed: Bool) -> Bool {
        !detailsHidden && armed
    }
}

public enum CardKeys {
    /// A future Edit action must never approve without returning to the card and its 1 s arming.
    public static func effect(
        _ key: CardKey,
        focused: Bool,
        armed: Bool,
        detailsHidden: Bool = false
    ) -> CardKeyEffect {
        switch key {
        case .e:
            return .none
        case .escape:
            return focused ? .dismiss : .none
        case .return:
            // Hidden details are still untrusted. Return and Approve wait until they are on screen.
            if CardApproval.mayApprove(detailsHidden: detailsHidden, armed: focused && armed) {
                return .approve
            }
            return .none
        }
    }

    public static func showsReturnHint(armed: Bool, detailsHidden: Bool) -> Bool {
        armed && !detailsHidden
    }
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

    /// Show details starts the one-second wait over.
    public mutating func restart(now: Date) {
        armed = false
        if visible { visibleSince = now } else { visibleSince = nil }
        if focused { focusedSince = now } else { focusedSince = nil }
    }

    public func progress(now: Date) -> Double {
        guard visible, focused, let focusedSince else { return 0 }
        return min(1, max(0, now.timeIntervalSince(focusedSince) / Self.armDelay))
    }
}
