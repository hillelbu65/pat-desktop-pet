import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct RingSlot: Equatable, Sendable {
    public var id: String
    public var center: PATPoint

    public init(id: String, center: PATPoint) {
        self.id = id
        self.center = center
    }
}

/// A half-circle fan that opens toward the middle of the screen.
/// Ask is always the highest button. Hebrew mirrors the fan across Pebble.
public enum RingGeometry {
    public static let buttonDiameter: Double = 36
    public static let hitDiameter: Double = 44
    public static let gapFromPebbleEdge: Double = 28

    public static func radius(pebbleRadius: Double) -> Double {
        pebbleRadius + gapFromPebbleEdge + buttonDiameter / 2
    }

    public static func layout(
        anchor: PATPoint,
        pebbleRadius: Double,
        ids: [String],
        visibleRect: PATRect,
        margin: Double,
        rightToLeft: Bool
    ) -> [RingSlot] {
        guard !ids.isEmpty else { return [] }
        let safe = visibleRect.insetBy(dx: margin + hitDiameter / 2, dy: margin + hitDiameter / 2)
        let toward = direction(from: anchor, to: PATPoint(x: visibleRect.midX, y: visibleRect.midY))
        let radius = Self.radius(pebbleRadius: pebbleRadius)
        let headings = [toward, toward + Double.pi]
        var last = fan(
            ids: ids,
            anchor: anchor,
            heading: toward,
            span: Double.pi,
            radius: radius,
            rightToLeft: rightToLeft
        )
        for heading in headings {
            var span = Double.pi
            for _ in 0..<16 {
                let placed = fan(
                    ids: ids,
                    anchor: anchor,
                    heading: heading,
                    span: span,
                    radius: radius,
                    rightToLeft: rightToLeft
                )
                last = placed
                if fits(placed, in: safe) { return placed }
                span *= 0.82
            }
        }
        return last
    }

    public static func fits(_ slots: [RingSlot], in rect: PATRect) -> Bool {
        slots.allSatisfy { rect.contains($0.center) }
    }

    private static func fan(
        ids: [String],
        anchor: PATPoint,
        heading: Double,
        span: Double,
        radius: Double,
        rightToLeft: Bool
    ) -> [RingSlot] {
        let count = ids.count
        let start = heading - span / 2
        let end = heading + span / 2
        let highFirst = sin(end) >= sin(start)
        var points: [PATPoint] = (0..<count).map { index in
            let t = count == 1 ? 0 : Double(index) / Double(count - 1)
            let angle = highFirst ? end - t * span : start + t * span
            return PATPoint(
                x: anchor.x + cos(angle) * radius,
                y: anchor.y + sin(angle) * radius
            )
        }
        if rightToLeft {
            points = points.map { PATPoint(x: (2 * anchor.x) - $0.x, y: $0.y) }
        }
        return zip(ids, points).map { RingSlot(id: $0.0, center: $0.1) }
    }

    private static func direction(from: PATPoint, to: PATPoint) -> Double {
        let dx = to.x - from.x
        let dy = to.y - from.y
        if abs(dx) < 0.5 && abs(dy) < 0.5 { return Double.pi / 2 }
        return atan2(dy, dx)
    }
}

public enum RingEntry: Equatable, Sendable {
    case ring
    case hotkey
    case menu
}

/// Sharing collapses cards. Nothing that can look at the screen may open then.
public enum RingGate {
    public static func canOpen(
        cardsCollapsed: Bool,
        concealed: Bool,
        actionsLocked: Bool = false,
        entry: RingEntry
    ) -> Bool {
        _ = entry
        return !cardsCollapsed && !concealed && !actionsLocked
    }
}
