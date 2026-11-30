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
        var span = Double.pi
        var radius = Self.radius(pebbleRadius: pebbleRadius)
        let minimum = pebbleRadius + gapFromPebbleEdge + 4
        var placed = fan(ids: ids, anchor: anchor, heading: toward, span: span, radius: radius, rightToLeft: rightToLeft)
        for _ in 0..<16 {
            if fits(placed, in: safe) { return placed }
            if radius > minimum + 6 {
                radius -= 6
            } else {
                span *= 0.82
            }
            placed = fan(
                ids: ids,
                anchor: anchor,
                heading: toward,
                span: span,
                radius: max(radius, minimum),
                rightToLeft: rightToLeft
            )
        }
        return placed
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
        let points: [PATPoint] = (0..<count).map { index in
            let t = count == 1 ? 0 : (Double(index) / Double(count - 1) - 0.5)
            let angle = heading + t * span
            return PATPoint(
                x: anchor.x + cos(angle) * radius,
                y: anchor.y + sin(angle) * radius
            )
        }
        let top = points.indices.max(by: { points[$0].y < points[$1].y }) ?? 0
        var order = [top]
        var step = 1
        while order.count < count {
            let right = top + step
            let left = top - step
            if right < count { order.append(right) }
            if left >= 0 && order.count < count { order.append(left) }
            step += 1
        }
        let slots = order.enumerated().map { index, pointIndex in
            RingSlot(id: ids[index], center: points[pointIndex])
        }
        guard rightToLeft else { return slots }
        return slots.map { slot in
            RingSlot(
                id: slot.id,
                center: PATPoint(x: (2 * anchor.x) - slot.center.x, y: slot.center.y)
            )
        }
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
    public static func canOpen(cardsCollapsed: Bool, concealed: Bool, entry: RingEntry) -> Bool {
        _ = entry
        return !cardsCollapsed && !concealed
    }
}
