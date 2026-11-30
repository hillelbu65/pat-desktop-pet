#if os(macOS)
import AppKit

enum PetLayout {
    static let margin: CGFloat = 20
    static let gap: CGFloat = 10
    static let pebble = CGSize(width: 176, height: 160)
    static let card = CGSize(width: 280, height: 168)
    /// The drawn blob, and the only part of the pebble frame that accepts clicks.
    static let bodyInset = NSEdgeInsets(top: 28, left: 22, bottom: 28, right: 22)

    static func windowSize(showsCard: Bool) -> NSSize {
        let contentWidth = showsCard ? max(pebble.width, card.width) : pebble.width
        let cardBlock = showsCard ? card.height + gap : 0
        return NSSize(
            width: contentWidth + margin * 2,
            height: pebble.height + cardBlock + margin * 2
        )
    }

    static func pebbleFrame(window: NSSize) -> NSRect {
        NSRect(
            x: (window.width - pebble.width) / 2,
            y: margin,
            width: pebble.width,
            height: pebble.height
        )
    }

    static func cardFrame(window: NSSize) -> NSRect {
        NSRect(
            x: (window.width - card.width) / 2,
            y: margin + pebble.height + gap,
            width: card.width,
            height: card.height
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

    static func hitsPet(_ point: NSPoint, window: NSSize, showsCard: Bool) -> Bool {
        let body = NSBezierPath(ovalIn: bodyFrame(in: pebbleFrame(window: window)))
        if body.contains(point) { return true }
        if showsCard {
            let card = NSBezierPath(roundedRect: cardFrame(window: window), xRadius: 16, yRadius: 16)
            if card.contains(point) { return true }
        }
        return false
    }
}
#endif
