import Foundation

/// A small detector for "someone is sharing or recording the screen".
/// It is a hint. The Presenting switch is the sure way to hide Pebble.
public enum ScreenShareHeuristic {
    /// Apps that are open because a share or a recording is underway.
    /// Everyday browsers and chat apps are left out: they run all day.
    public static let sharingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.cisco.webexmeetingsapp",
        "com.webex.meetingmanager",
        "com.apple.ScreenSharing",
        "com.obsproject.obs-studio",
        "com.loom.desktop",
        "org.jitsi.jitsi-meet",
    ]

    public static func isSharing<Bundles: Sequence>(
        displayCaptured: Bool,
        runningBundleIDs: Bundles
    ) -> Bool where Bundles.Element == String {
        if displayCaptured { return true }
        return !Set(runningBundleIDs).isDisjoint(with: sharingBundleIDs)
    }
}

/// When Pebble, cards, and drafts must leave the screen.
public struct PrivacyGate: Equatable, Sendable {
    public var hideWhileScreenSharing: Bool
    public var screenSharing: Bool
    public var fullscreen: Bool
    public var presenting: Bool

    public init(
        hideWhileScreenSharing: Bool,
        screenSharing: Bool,
        fullscreen: Bool,
        presenting: Bool
    ) {
        self.hideWhileScreenSharing = hideWhileScreenSharing
        self.screenSharing = screenSharing
        self.fullscreen = fullscreen
        self.presenting = presenting
    }

    public var shouldConceal: Bool {
        if presenting || fullscreen { return true }
        return hideWhileScreenSharing && screenSharing
    }
}
