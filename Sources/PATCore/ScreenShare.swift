import Foundation

public struct ShareWindow: Equatable, Sendable {
    public var bundleID: String?
    public var title: String

    public init(bundleID: String?, title: String) {
        self.bundleID = bundleID
        self.title = title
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

    public init(concealPebble: Bool, collapseCards: Bool, badge: Bool, explanation: String?) {
        self.concealPebble = concealPebble
        self.collapseCards = collapseCards
        self.badge = badge
        self.explanation = explanation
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
            return ShareVerdict(
                concealPebble: false,
                collapseCards: true,
                badge: true,
                explanation: "\(name) is using the microphone"
            )
        }

        if let recorder = snapshot.windows.first(where: { bundle in
            guard let id = bundle.bundleID else { return false }
            return recorderBundleIDs.contains(id)
        }) {
            let name = displayName(for: recorder.bundleID) ?? "A recorder"
            return ShareVerdict(
                concealPebble: false,
                collapseCards: false,
                badge: true,
                explanation: "\(name) is open"
            )
        }

        return ShareVerdict(concealPebble: false, collapseCards: false, badge: false, explanation: nil)
    }

    public static func isShareOrRecordingWindow(_ window: ShareWindow) -> Bool {
        let title = window.title.lowercased()
        let shareMarks = [
            "zoom share",
            "share toolbar",
            "you're sharing",
            "you are sharing",
            "sharing your screen",
            "screen share",
        ]
        if shareMarks.contains(where: { title.contains($0) }) { return true }
        guard let id = window.bundleID, recorderBundleIDs.contains(id) else { return false }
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
}
