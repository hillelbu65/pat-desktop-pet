#if os(macOS)
import AppKit
import PATCore
import SwiftUI

struct PetOverlayView: View {
    @ObservedObject var model: PetModel
    var onAllow: () -> Void
    var onDeny: () -> Void
    var onDragChanged: (CGSize) -> Void
    var onDragEnded: () -> Void
    var onSliverClick: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if model.state == PebbleState.hidden && !model.isConcealed {
                PebbleSliverView(isCapturing: model.isCapturing)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onSliverClick)
            } else if !model.isConcealed {
                VStack(spacing: PetLayout.gap) {
                    if model.showsApprovalCard, let approval = model.approval {
                        ApprovalCardView(
                            request: approval,
                            note: model.approvalNote,
                            onAllow: onAllow,
                            onDeny: onDeny
                        )
                        .frame(width: PetLayout.card.width, height: PetLayout.card.height)
                    }
                    PebbleView(state: model.state, isCapturing: model.isCapturing)
                        .contentShape(Ellipse())
                        .onHover { hovering in
                            if hovering {
                                NSCursor.openHand.set()
                            } else {
                                NSCursor.arrow.set()
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in onDragChanged(value.translation) }
                                .onEnded { _ in onDragEnded() }
                        )
                }
                .padding(PetLayout.margin)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

final class ClearHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { false }
}
#endif
