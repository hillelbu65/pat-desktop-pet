#if os(macOS)
import AppKit
import CoreGraphics

/// Polls a couple of public signals. This is a hint, not a promise:
/// the Presenting item in the menu is the switch that always hides Pebble.
final class PresenceMonitor: NSObject {
    var onChange: ((Bool, Bool) -> Void)?
    private var timer: Timer?
    private var lastSharing = false
    private var lastFullscreen = false

    func start() {
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        poll()
    }

    deinit {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func wake() {
        poll()
    }

    private func poll() {
        let sharing = ScreenShareHeuristic.isSharing(
            displayCaptured: DisplayCaptureProbe.anyDisplayCaptured(),
            runningBundleIDs: NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        let fullscreen = FullscreenProbe.frontmostIsFullscreen()
        guard sharing != lastSharing || fullscreen != lastFullscreen else { return }
        lastSharing = sharing
        lastFullscreen = fullscreen
        onChange?(sharing, fullscreen)
    }
}

enum DisplayCaptureProbe {
    static func anyDisplayCaptured() -> Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return false }
        for display in displays.prefix(Int(count)) where legacyCaptured(display) {
            return true
        }
        return false
    }

    /// The old display-capture flag. Modern share tools often skip it,
    /// which is why the bundle list and the Presenting switch exist too.
    private static func legacyCaptured(_ display: CGDirectDisplayID) -> Bool {
        if CGDisplayIsCaptured(display) { return true }
        return false
    }
}

enum FullscreenProbe {
    static func frontmostIsFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if front.bundleIdentifier == Bundle.main.bundleIdentifier { return false }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as NSArray? else {
            return false
        }
        let pid = front.processIdentifier
        for case let window as NSDictionary in windows {
            let owner = (window[kCGWindowOwnerPID] as? NSNumber)?.int32Value ?? -1
            guard owner == pid else { continue }
            let layer = (window[kCGWindowLayer] as? NSNumber)?.intValue ?? 0
            guard layer == 0 else { continue }
            guard let bounds = window[kCGWindowBounds] as? NSDictionary else { continue }
            let width = (bounds["Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (bounds["Height"] as? NSNumber)?.doubleValue ?? 0
            for screen in NSScreen.screens where width >= screen.frame.width - 8 && height >= screen.frame.height - 8 {
                return true
            }
        }
        return false
    }
}
#endif
