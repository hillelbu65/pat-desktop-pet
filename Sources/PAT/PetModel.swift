#if os(macOS)
import Combine
import CoreGraphics
import Foundation
import PATCore

struct RingButtonModel: Identifiable, Equatable {
    var id: String
    var title: String
    var symbol: String
    /// Window coordinates, origin at the bottom left.
    var center: CGPoint
}

final class PetModel: ObservableObject {
    @Published var state: PebbleState = .idle
    @Published var isCapturing = false
    @Published var approval: ApprovalRequest?
    @Published var approvalNote: String?
    @Published var hideWhileScreenSharing = true
    @Published var share = ShareVerdict(concealPebble: false, collapseCards: false, badge: false, explanation: nil)
    @Published var fullscreen = false
    @Published var presenting = false
    @Published var showDespiteShare = false
    @Published var databaseAvailable = true
    @Published var ringOpen = false
    @Published var ringButtons: [RingButtonModel] = []
    @Published var ringSelection = 0
    @Published var ringShowsLabels = true
    @Published var ringCue = false
    @Published var cardArming = CardArming()
    @Published var limitedCardOpen = false
    @Published var detailsRevealed = false
    @Published var isDragging = false
    @Published var dragLook = CGSize.zero
    @Published var askOpen = false
    @Published var askText = ""
    @Published var welcomeText: String?
    @Published var updatedNotice: String?
    @Published var updateOffer: UpdateOffer?
    @Published var updateSnoozed = false
    @Published var updateUserInitiated = false
    @Published var automaticUpdateChecks = true
    @Published var updateStatus: String?
    /// False when a signed bundle does not match the pinned certificate leaf.
    @Published var bundleSealed = true
    @Published var showPermissionNotice = false
    @Published var reduceMotion = false

    var isConcealed: Bool { gate.pebbleConcealed }

    var cardsCollapsed: Bool { gate.cardsCollapsed }

    var shareConceals: Bool { share.concealPebble }

    var updatePending: Bool { updateOffer != nil }

    var knownShareLocksCards: Bool { gate.knownShareLocksCards }

    var detectionLimited: Bool {
        share.detectionLimited && !knownShareLocksCards
    }

    var showsApprovalCard: Bool {
        guard state == .needsApproval, approval != nil, !isDragging, !ringOpen else { return false }
        if gate.knownShareLocksCards { return false }
        if cardsCollapsed { return limitedCardOpen && detectionLimited }
        return true
    }

    var showsLimitedBadge: Bool {
        detectionLimited && approval != nil && state == .needsApproval && !limitedCardOpen && !isDragging
    }

    var showsSignatureCard: Bool { !bundleSealed && !isDragging }

    var showsUpdateCard: Bool {
        guard updateOffer != nil else { return false }
        return UpdatePolicy.shouldPresentUpdateCard(
            idle: state == .idle,
            cardsCollapsed: cardsCollapsed,
            dragging: isDragging,
            ringOpen: ringOpen,
            snoozed: updateSnoozed,
            userInitiated: updateUserInitiated
        )
    }

    private var gate: PrivacyGate {
        PrivacyGate(
            hideWhileScreenSharing: hideWhileScreenSharing,
            verdict: share,
            fullscreen: fullscreen,
            presenting: presenting,
            showPebbleDespiteShare: showDespiteShare
        )
    }
}
#endif
