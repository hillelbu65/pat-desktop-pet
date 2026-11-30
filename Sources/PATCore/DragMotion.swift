import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum DragMotion {
    public static let clickDistance: Double = 4
    public static let clickMaxDuration: TimeInterval = 0.3
    public static let glideSpeed: Double = 800
    /// The throw itself stays well under 750 points.
    public static let maxGlideDistance: Double = 420
    public static let edgeSnap: Double = 24
    public static let maxTiltDegrees: Double = 8
    public static let maxStretch: Double = 0.06

    public static func isClick(distance: Double, duration: TimeInterval) -> Bool {
        distance < clickDistance && duration < clickMaxDuration
    }

    /// Window origin so the grab point stays under the cursor. No easing.
    public static func origin(cursor: PATPoint, grabOffset: PATPoint) -> PATPoint {
        PATPoint(x: cursor.x - grabOffset.x, y: cursor.y - grabOffset.y)
    }

    public static func tiltDegrees(horizontalVelocity: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return 0 }
        let scaled = horizontalVelocity / 1200
        return min(maxTiltDegrees, max(-maxTiltDegrees, scaled * maxTiltDegrees))
    }

    public static func stretch(speed: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return 0 }
        return min(maxStretch, max(0, speed / 4000))
    }

    public static func shouldGlide(speed: Double, reduceMotion: Bool) -> Bool {
        !reduceMotion && speed > glideSpeed
    }

    /// One display-synced step. Velocity is points per second.
    public static func glideStep(velocity: PATVector, dt: Double) -> (velocity: PATVector, delta: PATVector) {
        let decay = exp(-3.2 * dt)
        let next = PATVector(dx: velocity.dx * decay, dy: velocity.dy * decay)
        return (next, PATVector(dx: next.dx * dt, dy: next.dy * dt))
    }

    public static func clamp(origin: PATPoint, size: PATSize, visible: PATRect) -> PATPoint {
        var x = origin.x
        var y = origin.y
        if visible.size.width >= size.width {
            x = min(max(x, visible.minX), visible.maxX - size.width)
        }
        if visible.size.height >= size.height {
            y = min(max(y, visible.minY), visible.maxY - size.height)
        }
        return PATPoint(x: x, y: y)
    }

    /// Snap within 24pt of a side. A center past the side tucks away.
    public static func snap(origin: PATPoint, size: PATSize, visible: PATRect) -> (origin: PATPoint, tucked: Bool) {
        let centerX = origin.x + size.width / 2
        if centerX < visible.minX || centerX > visible.maxX {
            return (origin, true)
        }
        var snapped = clamp(origin: origin, size: size, visible: visible)
        if abs(snapped.x - visible.minX) <= edgeSnap { snapped.x = visible.minX }
        if abs((visible.maxX - size.width) - snapped.x) <= edgeSnap { snapped.x = visible.maxX - size.width }
        if abs(snapped.y - visible.minY) <= edgeSnap { snapped.y = visible.minY }
        if abs((visible.maxY - size.height) - snapped.y) <= edgeSnap { snapped.y = visible.maxY - size.height }
        return (snapped, false)
    }
}
