#if os(macOS)
import AppKit
import PATCore

enum PetLayout {
    static let margin: CGFloat = 20
    static let gap: CGFloat = 10
    static let pebble = CGSize(width: 176, height: 160)
    static let card = CGSize(width: 280, height: 168)
    static let updateCard = CGSize(width: 300, height: 220)
    static let pebbleRadius: CGFloat = 66
    static let ringVisual: CGFloat = 36
    static let ringHit: CGFloat = 44
    /// The drawn blob, and the only part of the pebble frame that accepts clicks.
    static let bodyInset = NSEdgeInsets(top: 28, left: 22, bottom: 28, right: 22)

    static func windowSize(showsCard: Bool, showsUpdate: Bool = false, ring: Bool = false) -> NSSize {
        if ring {
            let reach = CGFloat(RingGeometry.radius(pebbleRadius: Double(pebbleRadius))) + 36
            let side = reach * 2 + margin
            return NSSize(width: side, height: side)
        }
        let cardSize = showsUpdate ? updateCard : card
        let contentWidth = (showsCard || showsUpdate) ? max(pebble.width, cardSize.width) : pebble.width
        let cardBlock = (showsCard || showsUpdate) ? cardSize.height + gap : 0
        return NSSize(
            width: contentWidth + margin * 2,
            height: pebble.height + cardBlock + margin * 2
        )
    }

    static func pebbleFrame(window: NSSize, ring: Bool = false) -> NSRect {
        if ring {
            return NSRect(
                x: (window.width - pebble.width) / 2,
                y: (window.height - pebble.height) / 2,
                width: pebble.width,
                height: pebble.height
            )
        }
        return NSRect(
            x: (window.width - pebble.width) / 2,
            y: margin,
            width: pebble.width,
            height: pebble.height
        )
    }

    static func cardFrame(window: NSSize, update: Bool = false) -> NSRect {
        let size = update ? updateCard : card
        return NSRect(
            x: (window.width - size.width) / 2,
            y: margin + pebble.height + gap,
            width: size.width,
            height: size.height
        )
    }

    static func bodyFrame(in pebbleFrame: NSRect) -> NSRect {
        NSRect(
            x: pebbleFrame.minX + bodyInset.left,
            y: pebbleFrame.minY + bodyInset.bottom,
            width: pebbleFrame.width - bodyInset.left - bodyInset.right,
            height: pebbleFrame.height - bodyInset.top - bodyInset.bottom
        )
    }

    static func hitsPet(_ point: NSPoint, window: NSSize, showsCard: Bool, ring: Bool = false) -> Bool {
        let body = NSBezierPath(ovalIn: bodyFrame(in: pebbleFrame(window: window, ring: ring)))
        if body.contains(point) { return true }
        if showsCard {
            let card = NSBezierPath(roundedRect: cardFrame(window: window), xRadius: 16, yRadius: 16)
            if card.contains(point) { return true }
        }
        return false
    }
}
#endif
