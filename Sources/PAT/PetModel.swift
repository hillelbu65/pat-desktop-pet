#if os(macOS)
import Combine
import Foundation
import PATCore

final class PetModel: ObservableObject {
    @Published var state: PebbleState = .idle
    @Published var isCapturing = false
    @Published var approval: ApprovalRequest?
    @Published var approvalNote: String?
    @Published var hideWhileScreenSharing = true
    @Published var screenSharing = false
    @Published var fullscreen = false
    @Published var presenting = false
    @Published var databaseAvailable = true

    var isConcealed: Bool {
        PrivacyGate(
            hideWhileScreenSharing: hideWhileScreenSharing,
            screenSharing: screenSharing,
            fullscreen: fullscreen,
            presenting: presenting
        ).shouldConceal
    }

    var showsApprovalCard: Bool {
        state == .needsApproval && approval != nil && !isConcealed
    }
}
#endif
