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
    /// `boolean_t` comes into Swift as an integer.
    private static func legacyCaptured(_ display: CGDirectDisplayID) -> Bool {
        CGDisplayIsCaptured(display) != 0
    }
}

enum FullscreenProbe {
    static func frontmostIsFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if front.bundleIdentifier == Bundle.main.bundleIdentifier { return false }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let pid = front.processIdentifier
        for window in windows {
            let owner = Int32(number(window[kCGWindowOwnerPID as String]))
            guard owner == pid else { continue }
            let layer = Int(number(window[kCGWindowLayer as String]))
            guard layer == 0 else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any] else { continue }
            let width = number(bounds["Width"])
            let height = number(bounds["Height"])
            for screen in NSScreen.screens where width >= screen.frame.width - 8 && height >= screen.frame.height - 8 {
                return true
            }
        }
        return false
    }

    private static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return 0
    }
}
#endif
