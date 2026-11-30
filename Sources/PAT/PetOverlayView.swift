#if os(macOS)
import AppKit
import PATCore
import SwiftUI

struct PebbleChrome: View {
    @ObservedObject var model: PetModel

    var body: some View {
        ZStack {
            if model.state == PebbleState.hidden && !model.isConcealed {
                PebbleSliverView(isCapturing: model.isCapturing)
            } else if !model.isConcealed {
                PebbleView(
                    state: model.state,
                    isCapturing: model.isCapturing,
                    updatePending: model.updatePending,
                    look: model.dragLook
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PetChromeView: View {
    @ObservedObject var model: PetModel
    var onAllow: () -> Void
    var onDeny: () -> Void
    var onInstall: () -> Void
    var onLater: () -> Void
    var onSkip: () -> Void
    var onRing: (String) -> Void
    var onAskSubmit: () -> Void
    var installArmed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if model.showsApprovalCard, let approval = model.approval {
                ApprovalCardView(
                    request: approval,
                    note: model.approvalNote,
                    onAllow: onAllow,
                    onDeny: onDeny
                )
                .frame(width: PetLayout.card.width, height: PetLayout.card.height)
                .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + PetLayout.gap)
            }
            if model.showsUpdateCard, let offer = model.updateOffer {
                UpdateCardView(
                    offer: offer,
                    armed: installArmed,
                    onInstall: onInstall,
                    onLater: onLater,
                    onSkip: onSkip
                )
                .frame(width: PetLayout.updateCard.width, height: PetLayout.updateCard.height)
                .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + PetLayout.gap)
            }
            if let welcome = model.welcomeText {
                bubble(welcome)
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + 8)
            }
            if let updated = model.updatedNotice {
                bubble(updated)
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + 8)
            }
            if model.askOpen {
                askField
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + 8)
            }
            if model.ringOpen {
                ring
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
    }

    private var ring: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack {
                ForEach(Array(model.ringButtons.enumerated()), id: \.element.id) { index, button in
                    ringButton(button, index: index)
                        .position(x: button.center.x, y: height - button.center.y)
                }
            }
        }
        .allowsHitTesting(model.ringOpen)
    }

    private func ringButton(_ button: RingButtonModel, index: Int) -> some View {
        RingButton(button: button, showsLabel: model.ringShowsLabels, selected: model.ringSelection == index) {
            onRing(button.id)
        }
        .scaleEffect(reduceMotion ? 1 : (model.ringOpen ? 1 : 0.6))
        .opacity(model.ringOpen ? 1 : 0)
        .animation(
            reduceMotion
                ? .easeInOut(duration: 0.15)
                : .spring(response: 0.38, dampingFraction: 0.72).delay(Double(index) * 0.03),
            value: model.ringOpen
        )
    }

    private var askField: some View {
        TextField(hebrew ? "שאלו את PAT" : "Ask PAT", text: $model.askText)
            .textFieldStyle(.roundedBorder)
            .frame(width: 220)
            .onSubmit(onAskSubmit)
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func bubble(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}

private struct RingButton: View {
    var button: RingButtonModel
    var showsLabel: Bool
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: PetLayout.ringVisual, height: PetLayout.ringVisual)
                Circle()
                    .strokeBorder(Color.primary.opacity(selected ? 0.45 : 0.12), lineWidth: selected ? 2 : 1)
                    .frame(width: PetLayout.ringVisual, height: PetLayout.ringVisual)
                Image(systemName: button.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .frame(width: PetLayout.ringHit, height: PetLayout.ringHit)
            .overlay(alignment: .top) {
                if showsLabel || hovering {
                    Text(button.title)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.ultraThinMaterial, in: Capsule())
                        .fixedSize()
                        .offset(y: -18)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(button.title)
        .accessibilityLabel(Text(button.title))
    }
}

struct UpdateCardView: View {
    var offer: UpdateOffer
    var armed: Bool
    var onInstall: () -> Void
    var onLater: () -> Void
    var onSkip: () -> Void

    @Environment(\.colorScheme) private var scheme

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(hebrew ? "PAT רוצה:" : "PAT wants to:")
                .font(.system(size: 15, weight: .semibold))
            Text(hebrew ? "להתקין את \(offer.version)" : "install \(offer.version)")
                .font(.system(size: 15, weight: .semibold))
            if !offer.notes.isEmpty {
                Text(offer.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(hebrew ? "אחר כך" : "Later", action: onLater)
                    .buttonStyle(.bordered)
                Button(hebrew ? "דלג על גרסה זו" : "Skip this version", action: onSkip)
                    .buttonStyle(.bordered)
                Spacer(minLength: 4)
                Button(hebrew ? "התקן" : "Install", action: onInstall)
                    .buttonStyle(.borderedProminent)
                    .tint(Clay.seed(scheme))
                    .disabled(!armed)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(scheme == .dark ? 0.06 : 0.55))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(hebrew ? "עדכון \(offer.version)" : "Update \(offer.version)"))
    }
}

final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    var accepts: ((NSPoint) -> Bool)?

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard accepts?(point) == true else { return nil }
        return super.hitTest(point)
    }
}

/// Catches the drag on Pebble. SwiftUI does not move the window.
final class PebbleCaptureView: NSView {
    var onMouseDown: ((NSEvent) -> Void)?
    var onMouseDragged: ((NSEvent) -> Void)?
    var onMouseUp: ((NSEvent) -> Void)?

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
    override func mouseDragged(with event: NSEvent) { onMouseDragged?(event) }
    override func mouseUp(with event: NSEvent) { onMouseUp?(event) }
}

final class ClickRootView: NSView {
    var onMouseDown: ((NSEvent) -> Void)?
    override var isOpaque: Bool { false }
    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
}
#endif
