import Foundation

public struct ShareWindow: Equatable, Sendable {
    public var bundleID: String?
    public var title: String
    /// Window level. A share toolbar sits above the normal layer even when its title is hidden.
    public var layer: Int
    public var width: Double
    public var height: Double

    public init(bundleID: String?, title: String, layer: Int = 0, width: Double = 0, height: Double = 0) {
        self.bundleID = bundleID
        self.title = title
        self.layer = layer
        self.width = width
        self.height = height
    }
}

public struct ShareSnapshot: Equatable, Sendable {
    public var windows: [ShareWindow]
    public var frontmostBundleID: String?
    /// `nil` when the system watcher call is not available.
    public var screenWatcherPresent: Bool?
    public var microphoneInUse: Bool

    public init(
        windows: [ShareWindow],
        frontmostBundleID: String?,
        screenWatcherPresent: Bool?,
        microphoneInUse: Bool
    ) {
        self.windows = windows
        self.frontmostBundleID = frontmostBundleID
        self.screenWatcherPresent = screenWatcherPresent
        self.microphoneInUse = microphoneInUse
    }
}

public struct ShareVerdict: Equatable, Sendable {
    public var concealPebble: Bool
    public var collapseCards: Bool
    public var badge: Bool
    public var explanation: String?
    /// The watcher API is missing and nothing else has confirmed a share.
    public var detectionLimited: Bool

    public init(
        concealPebble: Bool,
        collapseCards: Bool,
        badge: Bool,
        explanation: String?,
        detectionLimited: Bool = false
    ) {
        self.concealPebble = concealPebble
        self.collapseCards = collapseCards
        self.badge = badge
        self.explanation = explanation
        self.detectionLimited = detectionLimited
    }
}

/// An app that is merely open is not a share. Zoom stays running all day.
public enum ScreenShareHeuristic {
    public static let meetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.cisco.webexmeetingsapp",
        "com.webex.meetingmanager",
    ]

    public static let recorderBundleIDs: Set<String> = [
        "com.obsproject.obs-studio",
        "com.loom.desktop",
        "com.apple.ScreenSharing",
    ]

    /// The Cmd-Shift-5 capture panel. It only exists while capture UI is up.
    public static let captureUIBundleID = "com.apple.screencaptureui"

    public static func assess(_ snapshot: ShareSnapshot) -> ShareVerdict {
        if snapshot.screenWatcherPresent == true {
            let name = frontmostName(in: snapshot) ?? "the screen"
            return ShareVerdict(
                concealPebble: true,
                collapseCards: true,
                badge: true,
                explanation: "\(name) looks like it is sharing"
            )
        }

        if let window = snapshot.windows.first(where: { isShareOrRecordingWindow($0) }) {
            let name = displayName(for: window.bundleID) ?? "A window"
            return ShareVerdict(
                concealPebble: true,
                collapseCards: true,
                badge: true,
                explanation: "\(name) looks like it is sharing"
            )
        }

        let front = snapshot.frontmostBundleID
        if let front, recorderBundleIDs.contains(front) {
            let name = displayName(for: front) ?? "A recorder"
            return ShareVerdict(
                concealPebble: true,
                collapseCards: true,
                badge: true,
                explanation: "\(name) is in front"
            )
        }

        if snapshot.microphoneInUse, let front, meetingBundleIDs.contains(front) {
            let name = displayName(for: front) ?? "A meeting"
            return uncertain(
                ShareVerdict(
                    concealPebble: false,
                    collapseCards: true,
                    badge: true,
                    explanation: "\(name) is using the microphone"
                ),
                watcher: snapshot.screenWatcherPresent
            )
        }

        if let recorder = snapshot.windows.first(where: { bundle in
            guard let id = bundle.bundleID else { return false }
            return recorderBundleIDs.contains(id)
        }) {
            let name = displayName(for: recorder.bundleID) ?? "A recorder"
            return uncertain(
                ShareVerdict(
                    concealPebble: false,
                    collapseCards: false,
                    badge: true,
                    explanation: "\(name) is open"
                ),
                watcher: snapshot.screenWatcherPresent
            )
        }

        return uncertain(
            ShareVerdict(concealPebble: false, collapseCards: false, badge: false, explanation: nil),
            watcher: snapshot.screenWatcherPresent
        )
    }

    /// A missing watcher is not the same as "nothing is shared". Cards collapse to a badge.
    private static func uncertain(_ verdict: ShareVerdict, watcher: Bool?) -> ShareVerdict {
        guard watcher == nil, !verdict.concealPebble else { return verdict }
        let onlyUnknown = verdict.explanation == nil && !verdict.badge
        return ShareVerdict(
            concealPebble: false,
            collapseCards: true,
            badge: true,
            explanation: verdict.explanation ?? "share detection limited",
            detectionLimited: onlyUnknown
        )
    }

    /// Menu-bar icons sit on layer 25. Menus and popups sit at 24 or at 100 and above.
    public static func isMenuOrPopupLayer(_ layer: Int) -> Bool {
        layer == 24 || layer == 25 || layer >= 100
    }

    /// A share toolbar is a wide, short strip, not a status icon.
    public static func isToolbarSized(width: Double, height: Double) -> Bool {
        width >= 160 && height >= 24 && height <= 90
    }

    public static func isShareOrRecordingWindow(_ window: ShareWindow) -> Bool {
        if window.bundleID == captureUIBundleID { return true }
        let title = window.title.lowercased()
        let shareMarks = [
            "zoom share",
            "share toolbar",
            "you're sharing",
            "you are sharing",
            "sharing your screen",
            "screen share",
        ]
        // A named share toolbar counts even when it sits on a menu or popup layer.
        if shareMarks.contains(where: { title.contains($0) }) { return true }
        if isMenuOrPopupLayer(window.layer) { return false }
        guard let id = window.bundleID else { return false }
        let known = meetingBundleIDs.contains(id) || recorderBundleIDs.contains(id)
        if known && window.layer != 0 && isToolbarSized(width: window.width, height: window.height) {
            return true
        }
        guard recorderBundleIDs.contains(id) else { return false }
        return title.contains("recording") || title.contains("broadcast")
    }

    public static func displayName(for bundleID: String?) -> String? {
        switch bundleID {
        case "us.zoom.xos": return "Zoom"
        case "com.microsoft.teams", "com.microsoft.teams2": return "Teams"
        case "com.cisco.webexmeetingsapp", "com.webex.meetingmanager": return "Webex"
        case "com.obsproject.obs-studio": return "OBS"
        case "com.loom.desktop": return "Loom"
        case "com.apple.ScreenSharing": return "Screen Sharing"
        case captureUIBundleID: return "Screenshot"
        default: return nil
        }
    }

    private static func frontmostName(in snapshot: ShareSnapshot) -> String? {
        displayName(for: snapshot.frontmostBundleID)
    }
}

public struct PrivacyGate: Equatable, Sendable {
    public var hideWhileScreenSharing: Bool
    public var verdict: ShareVerdict
    public var fullscreen: Bool
    public var presenting: Bool
    /// Restores Pebble only. Cards stay collapsed while a share signal is active.
    public var showPebbleDespiteShare: Bool

    public init(
        hideWhileScreenSharing: Bool,
        verdict: ShareVerdict,
        fullscreen: Bool,
        presenting: Bool,
        showPebbleDespiteShare: Bool
    ) {
        self.hideWhileScreenSharing = hideWhileScreenSharing
        self.verdict = verdict
        self.fullscreen = fullscreen
        self.presenting = presenting
        self.showPebbleDespiteShare = showPebbleDespiteShare
    }

    public var pebbleConcealed: Bool {
        if presenting || fullscreen { return true }
        if hideWhileScreenSharing && verdict.concealPebble && !showPebbleDespiteShare { return true }
        return false
    }

    public var cardsCollapsed: Bool {
        if presenting || fullscreen { return true }
        return verdict.concealPebble || verdict.collapseCards
    }

    /// A confirmed share, a meeting signal, fullscreen, or Presenting. The card stays shut.
    public var knownShareLocksCards: Bool {
        if presenting || fullscreen { return true }
        if verdict.concealPebble { return true }
        return verdict.collapseCards && !verdict.detectionLimited
    }
}
