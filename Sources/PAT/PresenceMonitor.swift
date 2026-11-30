#if os(macOS)
import AppKit
import CoreAudio
import CoreGraphics
import Darwin
import PATCore

/// Polls real share signals. An app that is merely open, including Zoom, is not one of them.
final class PresenceMonitor: NSObject {
    var onChange: ((ShareVerdict, Bool) -> Void)?
    private var timer: Timer?
    private var lastVerdict = ShareVerdict(concealPebble: false, collapseCards: false, badge: false, explanation: nil)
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
        let verdict = ScreenShareHeuristic.assess(snapshot())
        let fullscreen = FullscreenProbe.frontmostIsFullscreen()
        guard verdict != lastVerdict || fullscreen != lastFullscreen else { return }
        lastVerdict = verdict
        lastFullscreen = fullscreen
        onChange?(verdict, fullscreen)
    }

    private func snapshot() -> ShareSnapshot {
        let apps = NSWorkspace.shared.runningApplications
        var bundles: [Int32: String] = [:]
        for app in apps {
            if let id = app.bundleIdentifier {
                bundles[app.processIdentifier] = id
            }
        }
        let windows = WindowList.shareWindows(bundles: bundles)
        return ShareSnapshot(
            windows: windows,
            frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            screenWatcherPresent: ScreenWatcher.present,
            microphoneInUse: MicrophoneProbe.inUse
        )
    }
}

enum ScreenWatcher {
    /// `nil` when the private call is not there. A running Zoom process is never a substitute.
    static var present: Bool? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsScreenWatcherPresent") else {
            return nil
        }
        typealias Probe = @convention(c) () -> Bool
        return unsafeBitCast(symbol, to: Probe.self)()
    }
}

enum WindowList {
    static func shareWindows(bundles: [Int32: String]) -> [ShareWindow] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return info.compactMap { window in
            let title = (window[kCGWindowName as String] as? String) ?? ""
            let pid = Int32(number(window[kCGWindowOwnerPID as String]))
            let bundle = bundles[pid]
            let layer = Int(number(window[kCGWindowLayer as String]))
            let bounds = window[kCGWindowBounds as String] as? [String: Any]
            let width = number(bounds?["Width"])
            let height = number(bounds?["Height"])
            if title.isEmpty && bundle == nil { return nil }
            return ShareWindow(bundleID: bundle, title: title, layer: layer, width: width, height: height)
        }
    }

    static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return 0
    }
}

enum MicrophoneProbe {
    static var inUse: Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else {
            return false
        }
        guard device != kAudioObjectUnknown else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(device, &runningAddress, 0, nil, &size, &running) == noErr else {
            return false
        }
        return running != 0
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
            let owner = Int32(WindowList.number(window[kCGWindowOwnerPID as String]))
            guard owner == pid else { continue }
            let layer = Int(WindowList.number(window[kCGWindowLayer as String]))
            guard layer == 0 else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any] else { continue }
            let width = WindowList.number(bounds["Width"])
            let height = WindowList.number(bounds["Height"])
            for screen in NSScreen.screens where width >= screen.frame.width - 8 && height >= screen.frame.height - 8 {
                return true
            }
        }
        return false
    }
}
#endif
