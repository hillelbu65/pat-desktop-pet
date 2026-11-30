#if os(macOS)
import AppKit
import PATCore

enum StatusGlyph {
    static func image(for state: PebbleState, capturing: Bool, shareHidden: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let ink = capturing ? NSColor.labelColor : NSColor.black
            ink.setStroke()
            ink.setFill()
            let dome = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 2.5, width: 13, height: 11))
            dome.lineWidth = 1.5
            dome.stroke()
            drawEyes(for: state, ink: ink)
            if shareHidden {
                stroke(from: NSPoint(x: 2, y: 4), to: NSPoint(x: 14, y: 13))
            } else {
                drawCue(for: state, ink: ink)
            }
            if capturing {
                let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let lilac = dark
                    ? NSColor(srgbRed: 164 / 255, green: 139 / 255, blue: 1, alpha: 1)
                    : NSColor(srgbRed: 139 / 255, green: 108 / 255, blue: 240 / 255, alpha: 1)
                lilac.setFill()
                NSBezierPath(ovalIn: NSRect(x: 12, y: 1, width: 5, height: 5)).fill()
            }
            return true
        }
        image.isTemplate = !capturing
        return image
    }

    private static func drawEyes(for state: PebbleState, ink: NSColor) {
        ink.setStroke()
        ink.setFill()
        if state == .sleep {
            stroke(from: NSPoint(x: 4.2, y: 8.2), to: NSPoint(x: 6.6, y: 8.2))
            stroke(from: NSPoint(x: 9.2, y: 8.2), to: NSPoint(x: 11.6, y: 8.2))
            return
        }
        NSBezierPath(ovalIn: NSRect(x: 4.4, y: 7.2, width: 2.1, height: 2.5)).fill()
        NSBezierPath(ovalIn: NSRect(x: 9.3, y: 7.2, width: 2.1, height: 2.5)).fill()
    }

    private static func drawCue(for state: PebbleState, ink: NSColor) {
        ink.setStroke()
        ink.setFill()
        switch state {
        case .listening:
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 14.2, y: 8), radius: 2.4, startAngle: 300, endAngle: 60, clockwise: false)
            arc.lineWidth = 1.5
            arc.stroke()
        case .thinking:
            NSBezierPath(ovalIn: NSRect(x: 7.4, y: 14.6, width: 2.2, height: 2.2)).fill()
        case .working:
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 8, y: 8), radius: 7.2, startAngle: 300, endAngle: 20, clockwise: false)
            arc.lineWidth = 1.5
            arc.stroke()
        case .needsApproval:
            NSBezierPath(ovalIn: NSRect(x: 12.2, y: 12.2, width: 4.2, height: 4.2)).fill()
        case .done:
            stroke(from: NSPoint(x: 12.2, y: 4.2), to: NSPoint(x: 13.6, y: 2.6))
            stroke(from: NSPoint(x: 13.6, y: 2.6), to: NSPoint(x: 16.4, y: 6.2))
        case .error:
            stroke(from: NSPoint(x: 14.6, y: 6.5), to: NSPoint(x: 14.6, y: 10))
            NSBezierPath(ovalIn: NSRect(x: 13.9, y: 4.2, width: 1.5, height: 1.5)).fill()
        case .hidden:
            stroke(from: NSPoint(x: 15.2, y: 2), to: NSPoint(x: 15.2, y: 15))
        case .paused:
            NSBezierPath(rect: NSRect(x: 12.6, y: 12.2, width: 1.6, height: 4)).fill()
            NSBezierPath(rect: NSRect(x: 15, y: 12.2, width: 1.6, height: 4)).fill()
        case .idle, .sleep:
            break
        }
    }

    private static func stroke(from start: NSPoint, to end: NSPoint) {
        let line = NSBezierPath()
        line.move(to: start)
        line.line(to: end)
        line.lineWidth = 1.5
        line.lineCapStyle = .round
        line.stroke()
    }
}
#endif
