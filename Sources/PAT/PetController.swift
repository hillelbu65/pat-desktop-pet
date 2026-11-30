#if os(macOS)
import AppKit
import PATCore

final class PetController: NSObject, NSMenuDelegate {
    let model = PetModel()
    private var store: PetStore?
    private var panel: OverlayPanel?
    private var hosting: ClearHostingView<PetOverlayView>?
    private var statusItem: NSStatusItem?
    private let monitor = PresenceMonitor()
    private var appliedChrome: Chrome?
    private var restingOrigin: NSPoint?
    private var dragAnchor: NSPoint?
    private var stateBeforeHide: PebbleState?
    private var stateBeforePause: PebbleState?
    private var idleToken = UUID()

    func start() {
        openDatabase()
        let panel = OverlayPanel(
            contentRect: NSRect(origin: .zero, size: PetLayout.windowSize(showsCard: false))
        )
        panel.hitTester = { [weak self] point in
            self?.hit(point) ?? false
        }
        let hosting = ClearHostingView(
            rootView: PetOverlayView(
                model: model,
                onAllow: { [weak self] in self?.decide(ApprovalDecision.allowed) },
                onDeny: { [weak self] in self?.decide(ApprovalDecision.denied) },
                onDragChanged: { [weak self] translation in self?.dragChanged(translation) },
                onDragEnded: { [weak self] in self?.dragEnded() },
                onSliverClick: { [weak self] in self?.showFromSliver() }
            )
        )
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting
        panel.startTracking()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = menu
        statusItem = item
        refreshIcon()

        monitor.onChange = { [weak self] sharing, fullscreen in
            guard let self else { return }
            self.model.screenSharing = sharing
            self.model.fullscreen = fullscreen
            self.applyChrome(force: true)
        }
        monitor.start()
        applyChrome(force: true)
    }

    func menuWillOpen(_ menu: NSMenu) {
        StatusMenu.rebuild(
            menu,
            model: model,
            cipherVersion: store?.cipherVersion ?? "",
            target: self
        )
    }

    func setCapturing(_ capturing: Bool) {
        model.isCapturing = capturing
        refreshIcon()
    }

    @objc func toggleHidden(_ sender: NSMenuItem) {
        if model.state == .hidden {
            showFromSliver()
        } else {
            stateBeforeHide = model.state
            model.state = .hidden
            persistState()
            applyChrome(force: true)
        }
    }

    func showFromSliver() {
        let restored = stateBeforeHide ?? .idle
        stateBeforeHide = nil
        model.state = restored == .hidden ? .idle : restored
        persistState()
        applyChrome(force: true)
    }

    @objc func togglePause(_ sender: NSMenuItem) {
        idleToken = UUID()
        if model.state == .paused {
            model.state = stateBeforePause ?? .idle
            stateBeforePause = nil
        } else {
            stateBeforePause = model.state
            model.state = .paused
        }
        persistState()
        applyChrome(force: true)
    }

    @objc func togglePresenting(_ sender: NSMenuItem) {
        model.presenting.toggle()
        writeSetting("presenting", model.presenting ? "1" : "0")
        applyChrome(force: true)
    }

    @objc func toggleHideWhileSharing(_ sender: NSMenuItem) {
        model.hideWhileScreenSharing.toggle()
        writeSetting("hideWhileScreenSharing", model.hideWhileScreenSharing ? "1" : "0")
        applyChrome(force: true)
    }

    #if DEBUG
    @objc func cycleState(_ sender: NSMenuItem) {
        applyDebugState(model.state.next)
    }

    @objc func pickState(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let state = PebbleState(rawValue: raw) else { return }
        applyDebugState(state)
    }

    @objc func toggleCapturing(_ sender: NSMenuItem) {
        setCapturing(!model.isCapturing)
    }

    @objc func previewApproval(_ sender: NSMenuItem) {
        applyDebugState(.needsApproval)
    }

    private func applyDebugState(_ state: PebbleState) {
        idleToken = UUID()
        stateBeforePause = nil
        if state == .hidden {
            if model.state != .hidden { stateBeforeHide = model.state }
        } else {
            stateBeforeHide = nil
        }
        model.state = state
        model.approval = state == .needsApproval ? .debugPreview : nil
        model.approvalNote = nil
        persistState()
        applyChrome(force: true)
    }
    #endif

    private func decide(_ decision: ApprovalDecision) {
        guard let request = model.approval else { return }
        guard let store else {
            model.databaseAvailable = false
            model.approvalNote = "Couldn't save that answer. Nothing was sent."
            return
        }
        do {
            try store.recordApproval(request, decision: decision)
        } catch {
            model.databaseAvailable = false
            model.approvalNote = "Couldn't save that answer. Nothing was sent."
            return
        }
        model.approval = nil
        model.approvalNote = nil
        switch decision {
        case .allowed:
            model.state = .done
            scheduleReturnToIdle()
        case .denied:
            model.state = .idle
        }
        persistState()
        applyChrome(force: true)
    }

    private func dragChanged(_ translation: CGSize) {
        guard let panel else { return }
        if dragAnchor == nil {
            dragAnchor = panel.frame.origin
            panel.dragLock = true
        }
        guard let anchor = dragAnchor else { return }
        panel.setFrameOrigin(NSPoint(x: anchor.x + translation.width, y: anchor.y - translation.height))
    }

    private func dragEnded() {
        guard let panel else { return }
        panel.dragLock = false
        let frame = panel.frame
        dragAnchor = nil
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) {
            let visible = screen.visibleFrame
            if frame.midX >= visible.maxX - 24 || frame.midX <= visible.minX + 24 {
                if model.state != .hidden {
                    stateBeforeHide = model.state
                }
                model.state = .hidden
                persistState()
                applyChrome(force: true)
                return
            }
        }
        restingOrigin = frame.origin
        saveOrigin(frame.origin)
    }

    private func openDatabase() {
        do {
            let key = try DatabaseKeychain.loadOrCreateKey()
            let opened = try PetStore(directory: PetPaths.applicationSupportDirectory(), key: key)
            store = opened
            model.databaseAvailable = true
            if let value = try? opened.setting("hideWhileScreenSharing") {
                model.hideWhileScreenSharing = value != "0"
            }
            if let value = try? opened.setting("presenting") {
                model.presenting = value == "1"
            }
            if let rawX = try? opened.setting("originX"),
               let rawY = try? opened.setting("originY"),
               let x = Double(rawX),
               let y = Double(rawY) {
                restingOrigin = NSPoint(x: x, y: y)
            }
            try? opened.recordEvent(kind: "launch", payload: "open")
        } catch {
            store = nil
            model.databaseAvailable = false
            model.state = .error
            fputs("PAT database: \(error)\n", stderr)
        }
    }

    private func applyChrome(force: Bool) {
        guard let panel else { return }
        let next = chrome
        if next == appliedChrome && !force {
            refreshIcon()
            return
        }
        let previous = appliedChrome
        appliedChrome = next
        switch next {
        case .concealed:
            if case .pet = previous {
                restingOrigin = panel.frame.origin
                saveOrigin(panel.frame.origin)
            }
            panel.orderOut(nil)
        case .sliver:
            if case .pet = previous {
                restingOrigin = panel.frame.origin
                saveOrigin(panel.frame.origin)
            }
            panel.setFrame(sliverFrame(), display: true)
            panel.orderFrontRegardless()
        case .pet(let showsCard):
            let size = PetLayout.windowSize(showsCard: showsCard)
            let origin = petOrigin(previous: previous, size: size)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
            restingOrigin = origin
            panel.orderFrontRegardless()
        }
        refreshIcon()
    }

    private var chrome: Chrome {
        if model.isConcealed { return .concealed }
        if model.state == .hidden { return .sliver }
        return .pet(showsCard: model.showsApprovalCard)
    }

    private func hit(_ point: NSPoint) -> Bool {
        guard let panel, !model.isConcealed else { return false }
        if model.state == .hidden { return true }
        return PetLayout.hitsPet(point, window: panel.frame.size, showsCard: model.showsApprovalCard)
    }

    private func petOrigin(previous: Chrome?, size: NSSize) -> NSPoint {
        if case .pet = previous, let panel, panel.isVisible {
            let old = panel.frame
            let origin = NSPoint(x: old.midX - size.width / 2, y: old.minY)
            if isOnScreen(NSRect(origin: origin, size: size)) { return origin }
        }
        if let restingOrigin, isOnScreen(NSRect(origin: restingOrigin, size: size)) {
            return restingOrigin
        }
        return defaultOrigin(size)
    }

    private func sliverFrame() -> NSRect {
        let visible = (panel?.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let size = NSSize(width: 28, height: 88)
        return NSRect(
            x: visible.maxX - size.width,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func defaultOrigin(_ size: NSSize) -> NSPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        return NSPoint(x: visible.maxX - size.width - 48, y: visible.minY + 48)
    }

    private func isOnScreen(_ rect: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(rect.insetBy(dx: 8, dy: 8)) }
    }

    private func refreshIcon() {
        guard let button = statusItem?.button else { return }
        button.image = StatusGlyph.image(for: model.state, capturing: model.isCapturing)
        button.imageScaling = .scaleProportionallyDown
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        let tip = model.isCapturing ? (hebrew ? "אני רואה את המסך" : "I can see your screen") : "PAT"
        button.toolTip = tip
        button.setAccessibilityLabel(tip)
    }

    private func persistState() {
        guard let store else { return }
        do {
            try store.recordEvent(kind: "state", payload: model.state.rawValue)
        } catch {
            model.databaseAvailable = false
        }
    }

    private func writeSetting(_ key: String, _ value: String) {
        guard let store else { return }
        do {
            try store.setSetting(key, value)
        } catch {
            model.databaseAvailable = false
        }
    }

    private func saveOrigin(_ origin: NSPoint) {
        writeSetting("originX", String(Double(origin.x)))
        writeSetting("originY", String(Double(origin.y)))
    }

    private func scheduleReturnToIdle() {
        let token = UUID()
        idleToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.idleToken == token, self.model.state == .done else { return }
            self.model.state = .idle
            self.persistState()
            self.applyChrome(force: true)
        }
    }
}

private enum Chrome: Equatable {
    case concealed
    case sliver
    case pet(showsCard: Bool)
}

#if DEBUG
extension ApprovalRequest {
    static var debugPreview: ApprovalRequest {
        ApprovalRequest(
            action: "open the weather in Safari",
            detail: "This is a debug preview. Nothing runs and nothing leaves this Mac."
        )
    }
}
#endif
#endif
