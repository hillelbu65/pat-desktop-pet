#if os(macOS)
import AppKit
import Carbon.HIToolbox
import CoreVideo
import PATCore
import QuartzCore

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
    private var landing = false
    private var landingElapsed = 0.0
    private var updateVisibleSince: Date?
    private var armTimer: Timer?

    func start() {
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
        let pebbleHost = NSHostingView(rootView: PebbleChrome(model: model))
        pebbleHost.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        pebbleBox.addSubview(pebbleHost)
        let capture = PebbleCaptureView(frame: .zero)
        capture.autoresizingMask = NSView.AutoresizingMask([.width, .height])
        capture.onMouseDown = { [weak self] event in self?.pointerDown(event) }
        capture.onMouseDragged = { [weak self] event in self?.pointerDragged(event) }
        capture.onMouseUp = { [weak self] event in self?.pointerUp(event) }
        pebbleBox.addSubview(capture)
        let overlay = PassThroughHostingView(
            rootView: PetChromeView(
                model: model,
                onAllow: { [weak self] in self?.decide(ApprovalDecision.allowed) },
                onDeny: { [weak self] in self?.decide(ApprovalDecision.denied) },
                onInstall: { [weak self] in self?.installUpdate() },
                onLater: { [weak self] in self?.laterUpdate() },
                onSkip: { [weak self] in self?.skipUpdate() },
                onRing: { [weak self] id in self?.runRing(id) },
                onAskSubmit: { [weak self] in self?.submitAsk() },
                installArmed: false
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
            self.applyChrome(force: true)
        }
        monitor.start()
        startUpdates()
        hotKey.onPress = { [weak self] in self?.toggleRing() }
        hotKey.install()
        showWelcomeIfNeeded()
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
        model.updateUserInitiated = true
        model.updateStatus = nil
        updates.checkNow()
    }

    @objc func toggleAutomaticChecks(_ sender: NSMenuItem) {
        model.automaticUpdateChecks.toggle()
        writeSetting("automaticUpdateChecks", model.automaticUpdateChecks ? "1" : "0")
        updates.setAutomaticChecks(model.automaticUpdateChecks)
    }

    @objc func chooseAskToInstall(_ sender: NSMenuItem) {
        model.updateInstallMode = .ask
        updates.installMode = .ask
        writeSetting("updateInstallMode", UpdateInstallMode.ask.rawValue)
    }

    @objc func chooseAutomaticInstall(_ sender: NSMenuItem) {
        model.updateInstallMode = .automatic
        updates.installMode = .automatic
        writeSetting("updateInstallMode", UpdateInstallMode.automatic.rawValue)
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
        guard let panel, var pointer else { return }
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
        if DragMotion.shouldGlide(speed: Double(speed), reduceMotion: model.reduceMotion) {
            glideVelocity = velocity
            startGlide()
            return
        }
        finishDrag(landing: true)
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
        let screen = self.screen(containing: panel.frame) ?? NSScreen.main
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
        let origin = NSPoint(x: panel.frame.origin.x + step.delta.dx, y: panel.frame.origin.y + step.delta.dy)
        move(to: NSPoint(x: origin.x + pointerGrabX, y: origin.y + pointerGrabY), grab: PATPoint(x: pointerGrabX, y: pointerGrabY))
        let speed = hypot(glideVelocity.dx, glideVelocity.dy)
        if speed < 40 {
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
        guard let layer = pebbleBox?.layer else { return }
        let lift: CGFloat = lifted ? 1.05 : 1
        var transform = CATransform3DIdentity
        transform.m34 = -1.0 / 400.0
        transform = CATransform3DScale(transform, lift * CGFloat(1 + stretch), lift * CGFloat(squash), 1)
        transform = CATransform3DRotate(transform, CGFloat(tilt) * .pi / 180, 0, 0, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = transform
        layer.shadowOpacity = lifted ? 0.28 : 0
        layer.shadowRadius = lifted ? 18 : 0
        layer.shadowOffset = CGSize(width: 0, height: -8)
        CATransaction.commit()
    }

    private func clearMotion() {
        stopGlide()
        model.dragLook = .zero
        if let layer = pebbleBox?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.transform = CATransform3DIdentity
            layer.shadowOpacity = 0
            CATransaction.commit()
        }
        applyChrome(force: true)
    }

    private func velocity(from samples: [(TimeInterval, NSPoint)]) -> CGVector {
        guard let last = samples.last, let first = samples.first, last.0 > first.0 else { return .zero }
        let dt = last.0 - first.0
        return CGVector(dx: (last.1.x - first.1.x) / dt, dy: (last.1.y - first.1.y) / dt)
    }

    private func openRing() {
        guard !model.isConcealed, model.state != .hidden else { return }
        if model.showsApprovalCard || model.updateOffer != nil && model.showsUpdateCard {
            panel?.makeKey()
            return
        }
        model.askOpen = false
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        let ids: [(String, String, String)] = [
            ("ask", hebrew ? "שאלו" : "Ask", "sparkles"),
            ("look", hebrew ? "הסתכלו על המסך" : "Look at screen", "eye"),
            ("presenting", hebrew ? "מציג" : "Presenting", "person.wave.2"),
            ("hide", hebrew ? "הסתר" : "Hide", "eye.slash"),
            ("settings", hebrew ? "הגדרות" : "Settings", "gearshape"),
        ]
        let opens = Int(readSetting("ringOpens") ?? "0") ?? 0
        model.ringShowsLabels = opens < 3
        writeSetting("ringOpens", String(opens + 1))
        model.ringOpen = true
        model.ringSelection = 0
        applyChrome(force: true)
        layoutRing(ids)
        panel?.makeKey()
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
        guard model.ringOpen || model.askOpen else { return }
        model.ringOpen = false
        model.ringButtons = []
        model.askOpen = false
        watchOutside(false)
        applyChrome(force: true)
    }

    private func toggleRing() {
        if model.ringOpen { closeRing() } else { openRing() }
    }

    private func runRing(_ id: String) {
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
        if event.keyCode == 53 {
            if model.ringOpen || model.askOpen {
                closeRing()
                return true
            }
            return false
        }
        guard model.ringOpen else { return false }
        switch event.keyCode {
        case 123, 125: // left, down
            model.ringSelection = max(0, model.ringSelection - 1)
            return true
        case 124, 126:
            model.ringSelection = min(model.ringButtons.count - 1, model.ringSelection + 1)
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
        updates.installMode = model.updateInstallMode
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
            self.armUpdateCard()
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
        guard let since = updateVisibleSince, UpdatePolicy.installArmed(visibleSince: since, now: Date()) else { return }
        model.updateUserInitiated = false
        model.updateSnoozed = true
        refreshUpdateCard()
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

    private func armUpdateCard() {
        updateVisibleSince = nil
        armTimer?.invalidate()
        refreshUpdateCard()
        armTimer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else { return }
            if self.model.showsUpdateCard {
                if self.updateVisibleSince == nil { self.updateVisibleSince = Date() }
            } else {
                self.updateVisibleSince = nil
            }
            self.refreshUpdateCard()
            if let since = self.updateVisibleSince, UpdatePolicy.installArmed(visibleSince: since, now: Date()) {
                timer.invalidate()
            }
        }
        if let armTimer { RunLoop.main.add(armTimer, forMode: .common) }
    }

    private func refreshUpdateCard() {
        let armed: Bool
        if let since = updateVisibleSince {
            armed = UpdatePolicy.installArmed(visibleSince: since, now: Date())
        } else {
            armed = false
        }
        overlay?.rootView = PetChromeView(
            model: model,
            onAllow: { [weak self] in self?.decide(ApprovalDecision.allowed) },
            onDeny: { [weak self] in self?.decide(ApprovalDecision.denied) },
            onInstall: { [weak self] in self?.installUpdate() },
            onLater: { [weak self] in self?.laterUpdate() },
            onSkip: { [weak self] in self?.skipUpdate() },
            onRing: { [weak self] id in self?.runRing(id) },
            onAskSubmit: { [weak self] in self?.submitAsk() },
            installArmed: armed
        )
    }

    private func writeUpdatedFlag(_ version: String) {
        let url = PetPaths.applicationSupportDirectory().appendingPathComponent("updated-to")
        try? version.write(to: url, atomically: true, encoding: .utf8)
    }

    private func showWelcomeIfNeeded() {
        guard readSetting("welcomed") != "1" else { return }
        let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") == true
        model.welcomeText = hebrew ? "היי, אני פבל." : "Hi, I'm Pebble."
        writeSetting("welcomed", "1")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.model.welcomeText = nil
        }
    }

    private func showUpdatedNoticeIfNeeded() {
        let url = PetPaths.applicationSupportDirectory().appendingPathComponent("updated-to")
        guard let version = try? String(contentsOf: url, encoding: .utf8), !version.isEmpty else { return }
        try? FileManager.default.removeItem(at: url)
        model.updatedNotice = "Updated to v\(version)"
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
            if let value = try? opened.setting("updateInstallMode"), let mode = UpdateInstallMode(rawValue: value) {
                model.updateInstallMode = mode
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
        refreshUpdateCard()
    }

    private var windowSize: NSSize {
        PetLayout.windowSize(
            showsCard: model.showsApprovalCard,
            showsUpdate: model.showsUpdateCard,
            ring: model.ringOpen
        )
    }

    private var chrome: Chrome {
        if model.isConcealed { return .concealed }
        if model.state == .hidden { return .sliver }
        return .pet
    }

    private func layoutPebble() {
        guard let panel, let pebbleBox else { return }
        let ring = model.ringOpen && chrome == .pet
        if model.state == .hidden && !model.isConcealed {
            pebbleBox.frame = panel.contentView?.bounds ?? .zero
        } else {
            pebbleBox.frame = PetLayout.pebbleFrame(window: panel.frame.size, ring: ring)
        }
        overlay?.frame = panel.contentView?.bounds ?? .zero
    }

    private func hit(_ point: NSPoint) -> Bool {
        guard let panel, !model.isConcealed else { return false }
        if model.ringOpen || model.state == .hidden { return true }
        if model.showsUpdateCard, PetLayout.cardFrame(window: panel.frame.size, update: true).contains(point) {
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
        if model.showsApprovalCard, PetLayout.cardFrame(window: panel.frame.size).contains(point) { return true }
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
            let newPebble = PetLayout.pebbleFrame(window: size, ring: model.ringOpen)
            let origin = NSPoint(
                x: old.minX + oldPebble.midX - newPebble.midX,
                y: old.minY + oldPebble.midY - newPebble.midY
            )
            if isOnScreen(NSRect(origin: origin, size: size)) { return origin }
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
    }

    private func displayKey(_ screen: NSScreen?) -> String {
        let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.stringValue ?? "main"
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

private final class FrameClock: NSObject {
    private var link: Any?
    private var cv: CVDisplayLink?
    var onFrame: ((Double) -> Void)?
    private var last = CACurrentMediaTime()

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

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0, now - last))
        last = now
        onFrame?(dt)
    }

    private func startLegacy() {
        var link: CVDisplayLink?
        guard CVDisplayLinkCreateWithActiveCGDisplays(&link) == kCVReturnSuccess, let link else { return }
        let opaque = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(link, { _, _, _, _, _, user in
            guard let user else { return kCVReturnSuccess }
            let clock = Unmanaged<FrameClock>.fromOpaque(user).takeUnretainedValue()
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

    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, user in
            guard let user else { return noErr }
            Unmanaged<RingHotKey>.fromOpaque(user).takeUnretainedValue().onPress?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let identity = EventHotKeyID(signature: OSType(0x50415431), id: 1)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_P),
            UInt32(controlKey | optionKey),
            identity,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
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
