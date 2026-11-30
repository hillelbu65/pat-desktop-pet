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
        return fan(
            ids: ids,
            anchor: anchor,
            heading: toward,
            span: Double.pi,
            radius: radius,
            rightToLeft: rightToLeft,
            safe: safe
        )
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
        rightToLeft: Bool,
        safe: PATRect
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
        points = shift(points, into: safe)
        return zip(ids, points).map { RingSlot(id: $0.0, center: $0.1) }
    }

    /// Moves the whole fan without pulling the buttons closer to Pebble.
    private static func shift(_ points: [PATPoint], into safe: PATRect) -> [PATPoint] {
        guard let minX = points.map(\.x).min(),
              let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(),
              let maxY = points.map(\.y).max() else { return points }
        var dx = 0.0
        var dy = 0.0
        if minX < safe.minX { dx = safe.minX - minX }
        if maxX + dx > safe.maxX { dx += safe.maxX - (maxX + dx) }
        if minY < safe.minY { dy = safe.minY - minY }
        if maxY + dy > safe.maxY { dy += safe.maxY - (maxY + dy) }
        if dx == 0 && dy == 0 { return points }
        return points.map { PATPoint(x: $0.x + dx, y: $0.y + dy) }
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
