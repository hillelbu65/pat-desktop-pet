#if os(macOS)
import AppKit
import Carbon.HIToolbox
import CoreVideo
import PATCore
import QuartzCore
import SwiftUI

final class PetController: NSObject, NSMenuDelegate {
    let model = PetModel()
    private var store: PetStore?
    private var panel: OverlayPanel?
    private var root: ClickRootView?
    private var pebbleBox: NSView?
    private var capture: PebbleCaptureView?
    private var overlay: PassThroughHostingView<PetChromeView>?
    private var statusItem: NSStatusItem?
    private let monitor = PresenceMonitor()
    private let updates = SparkleUpdateController()
    private let hotKey = RingHotKey()
    private var appliedChrome: Chrome?
    private var restingOrigin: NSPoint?
    private var stateBeforeHide: PebbleState?
    private var stateBeforePause: PebbleState?
    private var idleToken = UUID()
    private var outsideMonitor: Any?
    private var pointer: PointerTrack?
    private var glideClock: FrameClock?
    private var glideVelocity = CGVector.zero
    private var motionVelocity = CGVector.zero
    private var glideTravel = 0.0
    private var motionView: NSView?
    private var preparingRing = false
    private var landing = false
    private var landingElapsed = 0.0
    private var armTimer: Timer?

    func start() {
        model.bundleSealed = BundleIntegrity.currentBundleAllowsActions()
        openDatabase()
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: PetLayout.windowSize(showsCard: false)))
        panel.hitTester = { [weak self] point in
            self?.hit(point) ?? false
        }
        panel.onKeyDown = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        let root = ClickRootView(frame: panel.contentView?.bounds ?? .zero)
        root.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        root.onMouseDown = { [weak self] _ in
            self?.closeRing()
        }
        let pebbleBox = NSView(frame: .zero)
        pebbleBox.wantsLayer = true
        let motionView = NSView(frame: .zero)
        motionView.wantsLayer = true
        motionView.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        motionView.layer?.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        pebbleBox.addSubview(motionView)
        self.motionView = motionView
        let pebbleHost = NSHostingView(rootView: PebbleChrome(model: model))
        pebbleHost.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        motionView.addSubview(pebbleHost)
        let capture = PebbleCaptureView(frame: .zero)
        capture.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        capture.onMouseDown = { [weak self] event in self?.pointerDown(event) }
        capture.onMouseDragged = { [weak self] event in self?.pointerDragged(event) }
        capture.onMouseUp = { [weak self] event in self?.pointerUp(event) }
        pebbleBox.addSubview(capture)
        let overlay = PassThroughHostingView(
            rootView: PetChromeView(
                model: model,
                onAllow: { [weak self] in self?.approveFromClick() },
                onDeny: { [weak self] in self?.decide(ApprovalDecision.denied) },
                onInstall: { [weak self] in self?.installUpdate() },
                onLater: { [weak self] in self?.laterUpdate() },
                onSkip: { [weak self] in self?.skipUpdate() },
                onRing: { [weak self] id in self?.runRing(id) },
                onAskSubmit: { [weak self] in self?.submitAsk() },
                onFocusCard: { [weak self] in self?.focusCard() },
                onCloseCard: { [weak self] in self?.dismissCard() },
                onOpenLimited: { [weak self] in self?.openLimitedCard() },
                onShowDetails: { [weak self] in self?.revealCardDetails() },
                onOpenSettings: { [weak self] in self?.openPrivacySettings() }
            )
        )
        overlay.accepts = { [weak self] point in
            self?.overlayAccepts(point) ?? false
        }
        overlay.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        root.addSubview(pebbleBox)
        root.addSubview(overlay)
        panel.contentView = root
        self.panel = panel
        self.root = root
        self.pebbleBox = pebbleBox
        self.capture = capture
        self.overlay = overlay
        panel.startTracking()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = menu
        statusItem = item
        refreshIcon()

        monitor.onChange = { [weak self] verdict, fullscreen in
            guard let self else { return }
            self.model.share = verdict
            self.model.fullscreen = fullscreen
            if !verdict.concealPebble { self.model.showDespiteShare = false }
            if verdict.concealPebble || verdict.collapseCards || verdict.badge || fullscreen {
                self.closeRing()
                self.watchOutside(false)
            }
            if self.model.knownShareLocksCards {
                self.model.limitedCardOpen = false
            }
            self.showWelcomeIfNeeded()
            self.applyChrome(force: true)
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cardFocusChanged),
            name: NSWindow.didBecomeKeyNotification,
            object: panel
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cardFocusChanged),
            name: NSWindow.didResignKeyNotification,
            object: panel
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(motionSettingChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        monitor.start()
        if model.bundleSealed {
            startUpdates()
        } else {
            model.automaticUpdateChecks = false
            updates.setAutomaticChecks(false)
        }
        hotKey.onPress = { [weak self] in self?.toggleRing() }
        hotKey.onFailure = { [weak self] message in
            self?.model.updateStatus = message
        }
        hotKey.install()
        showWelcomeIfNeeded()
        showPermissionNoticeIfNeeded()
        showUpdatedNoticeIfNeeded()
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
            hidePebble()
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

    @objc func showAnyway(_ sender: NSMenuItem) {
        model.showDespiteShare = true
        applyChrome(force: true)
    }

    @objc func checkForUpdates(_ sender: NSMenuItem) {
        guard model.bundleSealed else { return }
        model.updateUserInitiated = true
        model.updateStatus = nil
        updates.checkNow()
    }

    @objc func toggleAutomaticChecks(_ sender: NSMenuItem) {
        guard model.bundleSealed else { return }
        model.automaticUpdateChecks.toggle()
        writeSetting("automaticUpdateChecks", model.automaticUpdateChecks ? "1" : "0")
        updates.setAutomaticChecks(model.automaticUpdateChecks)
    }

    @objc func lookAtScreen(_ sender: NSMenuItem) {
        guard RingGate.canOpen(cardsCollapsed: model.cardsCollapsed, concealed: model.isConcealed, actionsLocked: !model.bundleSealed, entry: .menu) else { return }
        model.approval = ApprovalRequest(
            action: "look at the screen",
            detail: "PAT will ask before anything leaves this Mac."
        )
        model.state = .needsApproval
        persistState()
        applyChrome(force: true)
    }

    @objc func cardFocusChanged() {
        refreshArming()
    }

    @objc func motionSettingChanged() {
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
        if decision == .allowed, !model.cardArming.allows(.primary, now: Date()) { return }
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

    private func pointerDown(_ event: NSEvent) {
        guard let panel else { return }
        stopGlide()
        let cursor = NSEvent.mouseLocation
        pointer = PointerTrack(
            down: cursor,
            time: event.timestamp,
            grab: PATPoint(x: Double(cursor.x - panel.frame.origin.x), y: Double(cursor.y - panel.frame.origin.y)),
            samples: [(event.timestamp, cursor)]
        )
        panel.dragLock = true
    }

    private func pointerDragged(_ event: NSEvent) {
        guard var pointer else { return }
        let cursor = NSEvent.mouseLocation
        pointer.samples.append((event.timestamp, cursor))
        if pointer.samples.count > 8 { pointer.samples.removeFirst() }
        let distance = hypot(cursor.x - pointer.down.x, cursor.y - pointer.down.y)
        let duration = event.timestamp - pointer.time
        if !pointer.dragging && !DragMotion.isClick(distance: Double(distance), duration: duration) {
            pointer.dragging = true
            model.isDragging = true
            closeRing()
        }
        self.pointer = pointer
        guard pointer.dragging else { return }
        move(to: cursor, grab: pointer.grab)
        let velocity = velocity(from: pointer.samples)
        let speed = hypot(velocity.dx, velocity.dy)
        let tilt = DragMotion.tiltDegrees(horizontalVelocity: Double(velocity.dx), reduceMotion: model.reduceMotion)
        let stretch = DragMotion.stretch(speed: Double(speed), reduceMotion: model.reduceMotion)
        motionVelocity = velocity
        applyMotion(tilt: tilt, stretch: stretch, lifted: true, squash: 1)
        let maxSpeed = max(speed, 1)
        model.dragLook = CGSize(width: velocity.dx / maxSpeed, height: velocity.dy / maxSpeed)
    }

    private func pointerUp(_ event: NSEvent) {
        guard let panel, let pointer else { return }
        panel.dragLock = false
        let cursor = NSEvent.mouseLocation
        let distance = hypot(cursor.x - pointer.down.x, cursor.y - pointer.down.y)
        let duration = event.timestamp - pointer.time
        self.pointer = nil
        if DragMotion.isClick(distance: Double(distance), duration: duration) && !pointer.dragging {
            model.isDragging = false
            clearMotion()
            handleClick()
            return
        }
        let velocity = velocity(from: pointer.samples)
        let speed = hypot(velocity.dx, velocity.dy)
        model.isDragging = false
        model.dragLook = .zero
        let moved = Double(distance) >= DragMotion.clickDistance
        if moved, DragMotion.shouldGlide(speed: Double(speed), reduceMotion: model.reduceMotion) {
            glideVelocity = velocity
            glideTravel = 0
            startGlide()
            return
        }
        finishDrag(landing: moved)
    }

    private func handleClick() {
        if model.state == .hidden {
            showFromSliver()
            return
        }
        if model.showsApprovalCard || model.showsUpdateCard {
            panel?.makeKey()
            return
        }
        if model.ringOpen {
            closeRing()
            return
        }
        openRing()
    }

    private func move(to cursor: NSPoint, grab: PATPoint) {
        guard let panel else { return }
        let next = DragMotion.origin(
            cursor: PATPoint(x: Double(cursor.x), y: Double(cursor.y)),
            grabOffset: grab
        )
        var origin = NSPoint(x: next.x, y: next.y)
        if let screen = screen(containing: NSRect(origin: origin, size: panel.frame.size)) {
            let clamped = DragMotion.clamp(
                origin: PATPoint(x: Double(origin.x), y: Double(origin.y)),
                size: PATSize(width: Double(panel.frame.width), height: Double(panel.frame.height)),
                visible: patRect(screen.visibleFrame)
            )
            // Stay on a visible display, but allow the tuck past the side edge.
            let centerX = origin.x + panel.frame.width / 2
            if centerX >= screen.visibleFrame.minX && centerX <= screen.visibleFrame.maxX {
                origin = NSPoint(x: clamped.x, y: clamped.y)
            } else {
                origin.y = clamped.y
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrameOrigin(origin)
        CATransaction.commit()
    }

    private func finishDrag(landing: Bool) {
        guard let panel else { return }
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? self.screen(containing: panel.frame) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? panel.frame
        let snapped = DragMotion.snap(
            origin: PATPoint(x: Double(panel.frame.origin.x), y: Double(panel.frame.origin.y)),
            size: PATSize(width: Double(panel.frame.width), height: Double(panel.frame.height)),
            visible: patRect(visible)
        )
        if snapped.tucked {
            clearMotion()
            if model.state != .hidden { stateBeforeHide = model.state }
            model.state = .hidden
            persistState()
            applyChrome(force: true)
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrameOrigin(NSPoint(x: snapped.origin.x, y: snapped.origin.y))
        CATransaction.commit()
        restingOrigin = panel.frame.origin
        saveOrigin(panel.frame.origin, screen: screen)
        if landing && !model.reduceMotion {
            startLanding()
        } else {
            clearMotion()
        }
    }

    private func startGlide() {
        glideClock?.stop()
        let clock = FrameClock()
        clock.onFrame = { [weak self] dt in
            self?.stepGlide(dt)
        }
        if let panel { clock.start(on: panel) }
        glideClock = clock
    }

    private func stepGlide(_ dt: Double) {
        guard let panel else { return }
        let step = DragMotion.glideStep(
            velocity: PATVector(dx: Double(glideVelocity.dx), dy: Double(glideVelocity.dy)),
            dt: dt
        )
        glideVelocity = CGVector(dx: step.velocity.dx, dy: step.velocity.dy)
        glideTravel += hypot(step.delta.dx, step.delta.dy)
        let origin = NSPoint(x: panel.frame.origin.x + step.delta.dx, y: panel.frame.origin.y + step.delta.dy)
        move(to: NSPoint(x: origin.x + pointerGrabX, y: origin.y + pointerGrabY), grab: PATPoint(x: pointerGrabX, y: pointerGrabY))
        let speed = hypot(glideVelocity.dx, glideVelocity.dy)
        if speed < 40 || glideTravel >= DragMotion.maxGlideDistance {
            stopGlide()
            finishDrag(landing: true)
        }
    }

    private var pointerGrabX: Double { Double(panel?.frame.width ?? 0) / 2 }
    private var pointerGrabY: Double { Double(panel?.frame.height ?? 0) / 2 }

    private func startLanding() {
        landing = true
        landingElapsed = 0
        glideClock?.stop()
        let clock = FrameClock()
        clock.onFrame = { [weak self] dt in
            guard let self else { return }
            self.landingElapsed += dt
            let t = min(1, self.landingElapsed / 0.08)
            let squash = t < 0.45 ? (1 - 0.08 * (t / 0.45)) : (0.92 + 0.08 * ((t - 0.45) / 0.55))
            self.applyMotion(tilt: 0, stretch: 0, lifted: false, squash: squash)
            if t >= 1 {
                self.clearMotion()
            }
        }
        if let panel { clock.start(on: panel) }
        glideClock = clock
    }

    private func stopGlide() {
        glideClock?.stop()
        glideClock = nil
        glideVelocity = .zero
        landing = false
    }

    private func applyMotion(tilt: Double, stretch: Double, lifted: Bool, squash: Double) {
        guard let layer = motionView?.layer else { return }
        let lift: CGFloat = lifted ? 1.05 : 1
        let angle = atan2(motionVelocity.dy, motionVelocity.dx)
        var transform = CATransform3DIdentity
        transform.m34 = -1.0 / 400.0
        transform = CATransform3DRotate(transform, angle, 0, 0, 1)
        transform = CATransform3DScale(transform, lift * CGFloat(1 + stretch), lift * CGFloat(squash), 1)
        transform = CATransform3DRotate(transform, -angle, 0, 0, 1)
        transform = CATransform3DRotate(transform, CGFloat(tilt) * .pi / 180, 0, 0, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        if let motionView {
            layer.position = CGPoint(x: motionView.bounds.midX, y: motionView.bounds.midY)
        }
        layer.transform = transform
        layer.shadowOpacity = lifted ? 0.28 : 0
        layer.shadowRadius = lifted ? 18 : 0
        layer.shadowOffset = CGSize(width: 0, height: -8)
        CATransaction.commit()
    }

    private func clearMotion() {
        stopGlide()
        model.dragLook = .zero
        if let layer = motionView?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.transform = CATransform3DIdentity
            layer.shadowOpacity = 0
            CATransaction.commit()
        }
        applyChrome(force: true)
    }

    private func velocity(from samples: [(TimeInterval, NSPoint)]) -> CGVector {
        guard let last = samples.last else { return .zero }
        let recent = samples.filter { last.0 - $0.0 <= 0.08 }
        guard let first = recent.first, last.0 > first.0 else { return .zero }
        let dt = last.0 - first.0
        return CGVector(dx: (last.1.x - first.1.x) / dt, dy: (last.1.y - first.1.y) / dt)
    }

    private func openRing() {
        guard model.state != .hidden else { return }
        guard RingGate.canOpen(cardsCollapsed: model.cardsCollapsed, concealed: model.isConcealed, actionsLocked: !model.bundleSealed, entry: .ring) else { return }
        if model.showsApprovalCard || model.showsUpdateCard {
            focusCard()
            return
        }
        model.askOpen = false
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        let ids: [(String, String, String)] = [
            ("ask", hebrew ? "שאל" : "Ask", "sparkles"),
            ("look", hebrew ? "הסתכל על המסך" : "Look at screen", "eye"),
            ("presenting", hebrew ? "מצב הצגה" : "Presenting", "person.wave.2"),
            ("hide", hebrew ? "הסתר" : "Hide", "eye.slash"),
            ("settings", hebrew ? "הגדרות" : "Settings", "gearshape"),
        ]
        let opens = Int(readSetting("ringOpens") ?? "0") ?? 0
        model.ringShowsLabels = opens < 3
        writeSetting("ringOpens", String(opens + 1))
        model.ringSelection = 0
        model.ringOpen = false
        preparingRing = true
        applyChrome(force: true)
        layoutRing(ids)
        preparingRing = false
        if !model.reduceMotion { model.ringCue = true }
        DispatchQueue.main.async { [weak self] in
            self?.model.ringOpen = true
            self?.panel?.makeKey()
        }
        if !model.reduceMotion {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.model.ringCue = false
            }
        }
        watchOutside(true)
    }

    private func layoutRing(_ ids: [(String, String, String)]) {
        guard let panel else { return }
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let pebble = PetLayout.pebbleFrame(window: panel.frame.size, ring: true)
        let anchor = PATPoint(
            x: Double(panel.frame.minX + pebble.midX),
            y: Double(panel.frame.minY + pebble.midY)
        )
        let rtl = Locale.preferredLanguages.first?.hasPrefix("he") == true
        let slots = RingGeometry.layout(
            anchor: anchor,
            pebbleRadius: Double(PetLayout.pebbleRadius),
            ids: ids.map(\.0),
            visibleRect: patRect(visible),
            margin: 8,
            rightToLeft: rtl
        )
        model.ringButtons = slots.map { slot in
            let meta = ids.first { $0.0 == slot.id } ?? ids[0]
            return RingButtonModel(
                id: slot.id,
                title: meta.1,
                symbol: meta.2,
                center: CGPoint(
                    x: CGFloat(slot.center.x) - panel.frame.minX,
                    y: CGFloat(slot.center.y) - panel.frame.minY
                )
            )
        }
    }

    private func closeRing() {
        watchOutside(false)
        guard model.ringOpen || model.askOpen || !model.ringButtons.isEmpty else { return }
        model.ringOpen = false
        model.askOpen = false
        let delay = model.reduceMotion ? 0.15 : 0.12
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.model.ringOpen else { return }
            self.model.ringButtons = []
            self.applyChrome(force: true)
        }
    }

    private func toggleRing() {
        guard RingGate.canOpen(cardsCollapsed: model.cardsCollapsed, concealed: model.isConcealed, actionsLocked: !model.bundleSealed, entry: .hotkey) else { return }
        if model.ringOpen { closeRing() } else { openRing() }
    }

    private func runRing(_ id: String) {
        guard model.bundleSealed else { return }
        switch id {
        case "ask":
            model.askOpen = true
            model.ringOpen = false
            panel?.makeKey()
            applyChrome(force: true)
        case "look":
            closeRing()
            model.approval = ApprovalRequest(
                action: "look at the screen",
                detail: "PAT will ask before anything leaves this Mac."
            )
            model.state = .needsApproval
            persistState()
            applyChrome(force: true)
        case "presenting":
            closeRing()
            togglePresenting(NSMenuItem())
        case "hide":
            closeRing()
            hidePebble()
        case "settings":
            closeRing()
            statusItem?.button?.performClick(nil)
        default:
            closeRing()
        }
    }

    private func submitAsk() {
        guard model.bundleSealed else { return }
        model.askText = ""
        model.askOpen = false
        model.state = .listening
        persistState()
        scheduleReturnToIdle(from: .listening)
        applyChrome(force: true)
    }

    private func hidePebble() {
        stateBeforeHide = model.state
        model.state = .hidden
        closeRing()
        persistState()
        applyChrome(force: true)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if model.showsApprovalCard || model.showsUpdateCard {
            return handleCardKey(event)
        }
        if event.keyCode == 53 {
            if model.ringOpen || model.askOpen {
                closeRing()
                return true
            }
            return false
        }
        guard model.ringOpen else { return false }
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        switch event.keyCode {
        case 123: // left
            shiftRing(hebrew ? 1 : -1)
            return true
        case 125:
            shiftRing(-1)
            return true
        case 124: // right
            shiftRing(hebrew ? -1 : 1)
            return true
        case 126:
            shiftRing(1)
            return true
        case 36, 76:
            if model.ringButtons.indices.contains(model.ringSelection) {
                runRing(model.ringButtons[model.ringSelection].id)
            }
            return true
        default:
            if let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first,
               let number = Int(String(scalar)),
               number >= 1, number <= model.ringButtons.count {
                runRing(model.ringButtons[number - 1].id)
                return true
            }
            return false
        }
    }

    private func shiftRing(_ delta: Int) {
        guard !model.ringButtons.isEmpty else { return }
        let count = model.ringButtons.count
        model.ringSelection = (model.ringSelection + delta + count) % count
    }

    private func handleCardKey(_ event: NSEvent) -> Bool {
        let now = Date()
        if event.keyCode == 53 {
            if model.cardArming.allows(.escape, now: now) { dismissCard() }
            return true
        }
        let letter = event.charactersIgnoringModifiers?.lowercased()
        let key: CardKey
        if event.keyCode == 36 || event.keyCode == 76 {
            key = .return
        } else if letter == "e" {
            key = .e
        } else {
            return false
        }
        // A future Edit action must never approve without returning to the card and its 1 s arming.
        let detailsHidden = model.showsApprovalCard && model.detectionLimited && !model.detailsRevealed
        switch CardKeys.effect(
            key,
            focused: model.cardArming.focused,
            armed: model.cardArming.allows(.primary, now: now),
            detailsHidden: detailsHidden
        ) {
        case .none:
            return true
        case .dismiss:
            dismissCard()
            return true
        case .approve:
            confirmCard()
            return true
        }
    }

    private func focusCard() {
        panel?.makeKey()
        refreshArming()
    }

    private func dismissCard() {
        if model.showsUpdateCard {
            laterUpdate()
        } else if model.showsApprovalCard {
            decide(ApprovalDecision.denied)
        }
    }

    private func confirmCard() {
        if model.showsUpdateCard {
            installUpdate()
        } else if model.showsApprovalCard {
            approveFromClick()
        }
    }

    /// Approve from Return or a click. Both do nothing while details are hidden or the card is not armed.
    private func approveFromClick() {
        let detailsHidden = model.showsApprovalCard && model.detectionLimited && !model.detailsRevealed
        let armed = model.cardArming.allows(.primary, now: Date())
        guard CardApproval.mayApprove(detailsHidden: detailsHidden, armed: armed) else { return }
        decide(ApprovalDecision.allowed)
    }

    private func refreshArming() {
        let visible = model.showsApprovalCard || model.showsUpdateCard
        if visible {
            if armTimer == nil {
                let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
                    self?.refreshArming()
                }
                RunLoop.main.add(timer, forMode: .common)
                armTimer = timer
            }
        } else {
            armTimer?.invalidate()
            armTimer = nil
        }
        let focused = (panel?.isKeyWindow == true) && visible
        var arming = model.cardArming
        arming.note(visible: visible, focused: focused, now: Date())
        if arming != model.cardArming { model.cardArming = arming }
    }

    func openLimitedCard() {
        guard model.detectionLimited else { return }
        model.limitedCardOpen = true
        model.detailsRevealed = false
        applyChrome(force: true)
        refreshArming()
    }

    func revealCardDetails() {
        model.detailsRevealed = true
        var arming = model.cardArming
        arming.restart(now: Date())
        model.cardArming = arming
        refreshArming()
    }

    private func watchOutside(_ on: Bool) {
        if let outsideMonitor {
            NSEvent.removeMonitor(outsideMonitor)
            self.outsideMonitor = nil
        }
        guard on else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeRing()
        }
    }

    private func startUpdates() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.1"
        updates.currentVersion = version
        updates.setAutomaticChecks(model.automaticUpdateChecks)
        updates.isQuiet = { [weak self] in
            guard let self else { return false }
            return self.model.state == .idle
                && self.model.approval == nil
                && !self.model.showsUpdateCard
                && !self.model.isDragging
                && !self.model.ringOpen
                && !self.model.isConcealed
        }
        updates.onOffer = { [weak self] offer, userInitiated in
            guard let self else { return }
            if self.readSetting("skippedVersion") == offer.version, !userInitiated {
                self.updates.chooseSkip()
                return
            }
            let snoozed = self.readSetting("snoozedVersion") == offer.version && !userInitiated
            self.model.updateOffer = offer
            self.model.updateSnoozed = snoozed
            self.model.updateUserInitiated = userInitiated
            self.model.updateStatus = nil
            if snoozed {
                self.updates.chooseLater()
                self.refreshIcon()
                return
            }
            self.refreshArming()
            self.applyChrome(force: true)
        }
        updates.onClearOffer = { [weak self] in
            self?.model.updateOffer = nil
            self?.model.updateSnoozed = false
            self?.applyChrome(force: true)
        }
        updates.onStatus = { [weak self] message in
            self?.model.updateStatus = message
        }
        updates.onInstalled = { [weak self] version in
            self?.writeUpdatedFlag(version)
        }
        updates.start()
        updates.setAutomaticChecks(model.automaticUpdateChecks)
    }

    private func installUpdate() {
        guard model.cardArming.allows(.primary, now: Date()) else { return }
        model.updateUserInitiated = false
        model.updateSnoozed = true
        updates.chooseInstall()
        applyChrome(force: true)
    }

    private func laterUpdate() {
        if let version = model.updateOffer?.version {
            writeSetting("snoozedVersion", version)
        }
        model.updateSnoozed = true
        model.updateUserInitiated = false
        updates.chooseLater()
        applyChrome(force: true)
    }

    private func skipUpdate() {
        if let version = model.updateOffer?.version {
            writeSetting("skippedVersion", version)
        }
        model.updateOffer = nil
        model.updateSnoozed = false
        model.updateUserInitiated = false
        updates.chooseSkip()
        applyChrome(force: true)
    }

    private func writeUpdatedFlag(_ version: String) {
        let url = PetPaths.applicationSupportDirectory().appendingPathComponent("updated-to")
        try? version.write(to: url, atomically: true, encoding: .utf8)
    }

    private func openPrivacySettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ]
        for text in urls {
            guard let url = URL(string: text) else { continue }
            if NSWorkspace.shared.open(url) {
                writeSetting("newSignatureNotice", "1")
                model.showPermissionNotice = false
                applyChrome(force: true)
                return
            }
        }
    }

    private func showPermissionNoticeIfNeeded() {
        guard model.bundleSealed else { return }
        guard readSetting("newSignatureNotice") != "1" else { return }
        model.showPermissionNotice = true
    }

    private func showWelcomeIfNeeded() {
        guard readSetting("welcomed") != "1" else { return }
        guard !model.isConcealed, !model.cardsCollapsed else { return }
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        model.welcomeText = hebrew ? "היי, אני PAT." : "Hi, I'm PAT."
        writeSetting("welcomed", "1")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.model.welcomeText = nil
        }
    }

    private func showUpdatedNoticeIfNeeded() {
        let url = PetPaths.applicationSupportDirectory().appendingPathComponent("updated-to")
        guard let version = try? String(contentsOf: url, encoding: .utf8), !version.isEmpty else { return }
        try? FileManager.default.removeItem(at: url)
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        model.updatedNotice = hebrew ? "עודכן ל־v\(version)" : "Updated to v\(version)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.model.updatedNotice = nil
        }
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
            if let value = try? opened.setting("automaticUpdateChecks") {
                model.automaticUpdateChecks = value != "0"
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
        guard let panel, !model.isDragging, glideClock == nil else {
            refreshIcon()
            return
        }
        let next = chrome
        if next == appliedChrome && !force {
            refreshIcon()
            layoutPebble()
            return
        }
        let previous = appliedChrome
        appliedChrome = next
        switch next {
        case .concealed:
            if case .pet = previous {
                restingOrigin = panel.frame.origin
                saveOrigin(panel.frame.origin, screen: panel.screen)
            }
            panel.orderOut(nil)
        case .sliver:
            if case .pet = previous {
                restingOrigin = panel.frame.origin
                saveOrigin(panel.frame.origin, screen: panel.screen)
            }
            panel.setFrame(sliverFrame(), display: true)
            panel.orderFrontRegardless()
        case .pet:
            let size = windowSize
            let origin = petOrigin(previous: previous, size: size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
            CATransaction.commit()
            restingOrigin = origin
            panel.orderFrontRegardless()
        }
        layoutPebble()
        refreshIcon()
        refreshArming()
    }

    private var windowSize: NSSize {
        PetLayout.windowSize(
            showsCard: model.showsApprovalCard || model.showsSignatureCard || model.showPermissionNotice,
            showsUpdate: model.showsUpdateCard,
            ring: model.ringOpen || !model.ringButtons.isEmpty || preparingRing
        )
    }

    private var chrome: Chrome {
        if !model.bundleSealed { return .pet }
        if model.isConcealed { return .concealed }
        if model.state == .hidden { return .sliver }
        return .pet
    }

    private func layoutPebble() {
        guard let panel, let pebbleBox else { return }
        let ring = (model.ringOpen || preparingRing || !model.ringButtons.isEmpty) && chrome == .pet
        if model.state == .hidden && !model.isConcealed {
            pebbleBox.frame = panel.contentView?.bounds ?? .zero
        } else {
            pebbleBox.frame = PetLayout.pebbleFrame(window: panel.frame.size, ring: ring)
        }
        overlay?.frame = panel.contentView?.bounds ?? .zero
    }

    private func hit(_ point: NSPoint) -> Bool {
        guard let panel, !model.isConcealed else { return false }
        if model.ringOpen || !model.ringButtons.isEmpty || model.state == .hidden { return true }
        if model.showsUpdateCard, PetLayout.cardFrame(window: panel.frame.size, update: true).contains(point) {
            return true
        }
        if model.showsSignatureCard || model.showPermissionNotice,
           PetLayout.cardFrame(window: panel.frame.size).contains(point) {
            return true
        }
        if model.askOpen || model.welcomeText != nil || model.updatedNotice != nil {
            let band = NSRect(
                x: 0,
                y: PetLayout.margin + PetLayout.pebble.height,
                width: panel.frame.width,
                height: 64
            )
            if band.contains(point) { return true }
        }
        return PetLayout.hitsPet(point, window: panel.frame.size, showsCard: model.showsApprovalCard, ring: false)
    }

    private func overlayAccepts(_ point: NSPoint) -> Bool {
        guard let panel else { return false }
        if model.showsApprovalCard || model.showsSignatureCard || model.showPermissionNotice,
           PetLayout.cardFrame(window: panel.frame.size).contains(point) { return true }
        if model.showsUpdateCard, PetLayout.cardFrame(window: panel.frame.size, update: true).contains(point) { return true }
        if model.askOpen || model.welcomeText != nil || model.updatedNotice != nil {
            let band = NSRect(x: 0, y: PetLayout.margin + PetLayout.pebble.height, width: panel.frame.width, height: 64)
            if band.contains(point) { return true }
        }
        if model.ringOpen {
            for button in model.ringButtons {
                let dx = point.x - button.center.x
                let dy = point.y - button.center.y
                if (dx * dx) + (dy * dy) <= 22 * 22 { return true }
            }
        }
        return false
    }

    private func petOrigin(previous: Chrome?, size: NSSize) -> NSPoint {
        if case .pet = previous, let panel, panel.isVisible {
            let old = panel.frame
            let oldPebble = PetLayout.pebbleFrame(window: old.size, ring: appliedRing(previous))
            let newPebble = PetLayout.pebbleFrame(
            window: size,
            ring: model.ringOpen || preparingRing || !model.ringButtons.isEmpty
        )
            let origin = NSPoint(
                x: old.minX + oldPebble.midX - newPebble.midX,
                y: old.minY + oldPebble.midY - newPebble.midY
            )
            if isOnScreen(NSRect(origin: origin, size: size)) { return origin }
        }
        if let last = readSetting("origin.lastDisplay"),
           let remembered = screen(withID: last),
           let saved = savedOrigin(on: remembered),
           isOnScreen(NSRect(origin: saved, size: size)) {
            return saved
        }
        let screen = self.screen(containing: NSRect(origin: defaultOrigin(size), size: size))
        if let saved = savedOrigin(on: screen), isOnScreen(NSRect(origin: saved, size: size)) {
            return saved
        }
        if let restingOrigin, isOnScreen(NSRect(origin: restingOrigin, size: size)) {
            return restingOrigin
        }
        return defaultOrigin(size)
    }

    private func appliedRing(_ chrome: Chrome?) -> Bool {
        if case .pet = chrome { return model.ringOpen }
        return false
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

    private func screen(containing rect: NSRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main
    }

    private func refreshIcon() {
        guard let button = statusItem?.button else { return }
        let shareHidden = model.isConcealed && model.shareConceals && !model.presenting && !model.fullscreen
        button.image = StatusGlyph.image(for: model.state, capturing: model.isCapturing, shareHidden: shareHidden)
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

    private func readSetting(_ key: String) -> String? {
        try? store?.setting(key)
    }

    private func saveOrigin(_ origin: NSPoint, screen: NSScreen?) {
        writeSetting("originX", String(Double(origin.x)))
        writeSetting("originY", String(Double(origin.y)))
        let key = displayKey(screen)
        writeSetting("origin.\(key).x", String(Double(origin.x)))
        writeSetting("origin.\(key).y", String(Double(origin.y)))
        writeSetting("origin.lastDisplay", key)
    }

    private func savedOrigin(on screen: NSScreen?) -> NSPoint? {
        let key = displayKey(screen)
        guard let rawX = readSetting("origin.\(key).x"),
              let rawY = readSetting("origin.\(key).y"),
              let x = Double(rawX),
              let y = Double(rawY) else { return nil }
        return NSPoint(x: x, y: y)
    }

    private func displayKey(_ screen: NSScreen?) -> String {
        let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.stringValue ?? "main"
    }

    private func screen(withID key: String) -> NSScreen? {
        NSScreen.screens.first { displayKey($0) == key }
    }

    private func scheduleReturnToIdle(from expected: PebbleState = .done) {
        let token = UUID()
        idleToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.idleToken == token, self.model.state == expected else { return }
            self.model.state = .idle
            self.persistState()
            self.applyChrome(force: true)
        }
    }

    private func patRect(_ rect: NSRect) -> PATRect {
        PATRect(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.width), height: Double(rect.height))
    }
}

private struct PointerTrack {
    var down: NSPoint
    var time: TimeInterval
    var grab: PATPoint
    var samples: [(TimeInterval, NSPoint)]
    var dragging = false
}

private enum Chrome: Equatable {
    case concealed
    case sliver
    case pet
}

private final class FrameClockBox {
    weak var clock: FrameClock?
}

private final class FrameClock: NSObject {
    private var link: Any?
    private var cv: CVDisplayLink?
    private let box = FrameClockBox()
    var onFrame: ((Double) -> Void)?
    private var last = CACurrentMediaTime()

    override init() {
        super.init()
        box.clock = self
    }

    deinit {
        stop()
    }

    func start(on window: NSWindow) {
        stop()
        last = CACurrentMediaTime()
        if #available(macOS 14.0, *) {
            let displayLink = window.displayLink(target: self, selector: #selector(step(_:)))
            displayLink.add(to: .main, forMode: .common)
            link = displayLink
        } else {
            startLegacy()
        }
    }

    func stop() {
        if #available(macOS 14.0, *), let displayLink = link as? CADisplayLink {
            displayLink.invalidate()
        }
        link = nil
        if let cv {
            CVDisplayLinkStop(cv)
        }
        cv = nil
    }

    @available(macOS 14.0, *)
    @objc private func step(_ displayLink: CADisplayLink) {
        tick()
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0, now - last))
        last = now
        onFrame?(dt)
    }

    private func startLegacy() {
        var link: CVDisplayLink?
        guard CVDisplayLinkCreateWithActiveCGDisplays(&link) == kCVReturnSuccess, let link else { return }
        let opaque = Unmanaged.passUnretained(box).toOpaque()
        CVDisplayLinkSetOutputCallback(link, { _, _, _, _, _, user in
            guard let user else { return kCVReturnSuccess }
            let box = Unmanaged<FrameClockBox>.fromOpaque(user).takeUnretainedValue()
            guard let clock = box.clock else { return kCVReturnSuccess }
            DispatchQueue.main.async { clock.tick() }
            return kCVReturnSuccess
        }, opaque)
        CVDisplayLinkStart(link)
        cv = link
    }
}

private final class RingHotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPress: (() -> Void)?
    var onFailure: ((String) -> Void)?

    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, user in
            guard let user else { return noErr }
            Unmanaged<RingHotKey>.fromOpaque(user).takeUnretainedValue().onPress?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let identity = EventHotKeyID(signature: OSType(0x50415431), id: 1)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_P),
            UInt32(controlKey | optionKey),
            identity,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
        if status != noErr {
            onFailure?("The ring hotkey could not be registered (\(status)).")
        }
    }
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
