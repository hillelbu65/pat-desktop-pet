#if os(macOS)
import AppKit

/// Borderless panel that floats above ordinary windows and joins every Space.
/// Clicks land on Pebble only. The rest of the panel's rectangle passes through.
/// `sharingType` is `.none` so older capture paths skip the window. Screen sharing
/// still hides the panel, because a full display capture may ignore that flag.
final class OverlayPanel: NSPanel {
    var hitTester: ((NSPoint) -> Bool)?
    var dragLock = false
    var onKeyDown: ((NSEvent) -> Bool)?
    private var tracker: Timer?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        sharingType = .none
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PAT does not load panels from nibs")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true { return }
        super.keyDown(with: event)
    }

    func startTracking() {
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            self?.refreshClickThrough()
        }
        RunLoop.main.add(timer, forMode: .common)
        tracker = timer
    }

    deinit {
        tracker?.invalidate()
    }

    private func refreshClickThrough() {
        if dragLock {
            ignoresMouseEvents = false
            return
        }
        let mouse = NSEvent.mouseLocation
        guard frame.contains(mouse) else {
            ignoresMouseEvents = true
            return
        }
        let local = NSPoint(x: mouse.x - frame.origin.x, y: mouse.y - frame.origin.y)
        let inside = hitTester?(local) ?? false
        ignoresMouseEvents = !inside
    }
}
#endif
