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
        let ordered = rightToLeft ? Array(ids.reversed()) : ids
        let safe = visibleRect.insetBy(dx: margin + hitDiameter / 2, dy: margin + hitDiameter / 2)
        let toward = direction(from: anchor, to: PATPoint(x: visibleRect.midX, y: visibleRect.midY))
        var span = Double.pi
        var radius = Self.radius(pebbleRadius: pebbleRadius)
        let minimum = pebbleRadius + gapFromPebbleEdge + 4
        var placed = place(ids: ordered, anchor: anchor, heading: toward, span: span, radius: radius)
        for _ in 0..<16 {
            if fits(placed, in: safe) { return placed }
            if radius > minimum + 6 {
                radius -= 6
            } else {
                span *= 0.82
            }
            placed = place(ids: ordered, anchor: anchor, heading: toward, span: span, radius: max(radius, minimum))
        }
        return placed
    }

    public static func fits(_ slots: [RingSlot], in rect: PATRect) -> Bool {
        slots.allSatisfy { rect.contains($0.center) }
    }

    private static func place(
        ids: [String],
        anchor: PATPoint,
        heading: Double,
        span: Double,
        radius: Double
    ) -> [RingSlot] {
        let count = ids.count
        return ids.enumerated().map { index, id in
            let t = count == 1 ? 0 : (Double(index) / Double(count - 1) - 0.5)
            let angle = heading + t * span
            return RingSlot(
                id: id,
                center: PATPoint(
                    x: anchor.x + cos(angle) * radius,
                    y: anchor.y + sin(angle) * radius
                )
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
