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
                    updatePending: model.updatePending && model.bundleSealed,
                    look: model.dragLook,
                    ringCue: model.ringCue,
                    signatureLocked: !model.bundleSealed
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
    var onFocusCard: () -> Void
    var onCloseCard: () -> Void
    var onOpenLimited: () -> Void
    var onShowDetails: () -> Void
    var onOpenSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if model.showsSignatureCard {
                SignatureLockCard()
                    .frame(width: PetLayout.card.width, height: PetLayout.card.height)
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + PetLayout.gap)
            }
            if model.showPermissionNotice && model.bundleSealed {
                NewSignatureCard(onOpenSettings: onOpenSettings)
                    .frame(width: PetLayout.card.width, height: PetLayout.card.height)
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + PetLayout.gap)
            }
            if model.showsApprovalCard, let approval = model.approval {
                ApprovalCardView(
                    request: approval,
                    note: model.approvalNote,
                    armed: model.cardArming.armed,
                    focused: model.cardArming.focused,
                    progress: model.cardArming.progress(now: Date()),
                    reduceMotion: reduceMotion,
                    detailsHidden: model.detectionLimited && !model.detailsRevealed,
                    titleStaysGeneric: model.detectionLimited,
                    onAllow: onAllow,
                    onDeny: onDeny,
                    onClose: onCloseCard,
                    onFocus: onFocusCard,
                    onShowDetails: onShowDetails
                )
                .frame(width: PetLayout.card.width, height: PetLayout.card.height)
                .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + PetLayout.gap)
            }
            if model.showsUpdateCard, let offer = model.updateOffer {
                UpdateCardView(
                    offer: offer,
                    armed: model.cardArming.armed,
                    focused: model.cardArming.focused,
                    progress: model.cardArming.progress(now: Date()),
                    reduceMotion: reduceMotion,
                    onInstall: onInstall,
                    onLater: onLater,
                    onSkip: onSkip,
                    onClose: onCloseCard,
                    onFocus: onFocusCard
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
            if model.showsLimitedBadge {
                Button(action: onOpenLimited) {
                    Circle()
                        .fill(Clay.lilac(scheme))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .padding(.bottom, PetLayout.margin + PetLayout.pebble.height - 8)
                .accessibilityLabel(Text(hebrew ? "כרטיס מכווץ" : "Collapsed card"))
            }
            if model.askOpen {
                askField
                    .padding(.bottom, PetLayout.margin + PetLayout.pebble.height + 8)
            }
            if !model.ringButtons.isEmpty {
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
                let pebble = PetLayout.pebbleFrame(
                    window: CGSize(width: proxy.size.width, height: height),
                    ring: true
                )
                let home = CGPoint(x: pebble.midX, y: height - pebble.midY)
                ForEach(Array(model.ringButtons.enumerated()), id: \.element.id) { index, button in
                    ringButton(button, index: index, height: height, home: home)
                }
            }
        }
        .allowsHitTesting(model.ringOpen)
    }

    private func ringButton(_ button: RingButtonModel, index: Int, height: CGFloat, home: CGPoint) -> some View {
        let landed = CGPoint(x: button.center.x, y: height - button.center.y)
        return RingButton(button: button, showsLabel: model.ringShowsLabels, selected: model.ringSelection == index) {
            onRing(button.id)
        }
        .position(model.ringOpen ? landed : home)
        .scaleEffect(reduceMotion ? 1 : (model.ringOpen ? 1 : 0.6))
        .opacity(model.ringOpen ? 1 : 0)
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.15)
                : (model.ringOpen
                    ? .spring(response: 0.38, dampingFraction: 0.72).delay(Double(index) * 0.03)
                    : .easeIn(duration: 0.12)),
            value: model.ringOpen
        )
    }

    private var askField: some View {
        TextField(hebrew ? "שאל את PAT" : "Ask PAT", text: $model.askText)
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
    @Environment(\.colorScheme) private var scheme

    private var asksFirst: Bool { button.id == "look" }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(asksFirst ? Clay.lilac(scheme).opacity(0.28) : Color.white.opacity(0.01))
                    .background(.ultraThinMaterial, in: Circle())
                    .frame(width: PetLayout.ringVisual, height: PetLayout.ringVisual)
                Circle()
                    .strokeBorder(
                        asksFirst ? Clay.lilac(scheme) : Color.primary.opacity(selected ? 0.45 : 0.12),
                        lineWidth: selected ? 2 : 1
                    )
                    .frame(width: PetLayout.ringVisual, height: PetLayout.ringVisual)
                Image(systemName: button.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(asksFirst ? Clay.lilac(scheme) : Color.primary)
            }
            .frame(width: PetLayout.ringHit, height: PetLayout.ringHit)
            .overlay(alignment: .top) {
                VStack(spacing: 2) {
                    if showsLabel || hovering {
                        Text(button.title)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.ultraThinMaterial, in: Capsule())
                            .fixedSize()
                    }
                    if asksFirst {
                        Text(Locale.preferredLanguages.first?.hasPrefix("he") == true ? "שואל קודם" : "asks first")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Clay.lilac(scheme))
                            .fixedSize()
                    }
                }
                .offset(y: -22)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(button.title)
        .accessibilityLabel(Text(button.title))
    }
}

struct CardKeyHints: View {
    var focused: Bool
    var armed: Bool

    var body: some View {
        HStack(spacing: 6) {
            keycap("esc")
            if armed { keycap("↩") }
        }
        .opacity(focused ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: focused)
        .animation(.easeOut(duration: 0.2), value: armed)
        .accessibilityHidden(!focused)
    }

    private func keycap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct ArmedPrimaryButton: View {
    var title: String
    var armed: Bool
    var progress: Double
    var reduceMotion: Bool
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(title) {
            if armed { action() }
        }
        .buttonStyle(.borderedProminent)
        .tint(Clay.seed(scheme))
        .disabled(!armed)
        .overlay {
            if !reduceMotion && !armed {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(Color.white.opacity(0.38))
                        .frame(width: proxy.size.width * progress)
                }
                .allowsHitTesting(false)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }
}

struct UpdateCardView: View {
    var offer: UpdateOffer
    var armed: Bool
    var focused: Bool
    var progress: Double
    var reduceMotion: Bool
    var onInstall: () -> Void
    var onLater: () -> Void
    var onSkip: () -> Void
    var onClose: () -> Void
    var onFocus: () -> Void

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
            if reduceMotion && !armed {
                Text(hebrew ? "מוכן בעוד שנייה" : "Ready in 1 s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            CardKeyHints(focused: focused, armed: armed)
            HStack(spacing: 8) {
                Button(hebrew ? "אחר כך" : "Later", action: onLater)
                    .buttonStyle(.bordered)
                Button(hebrew ? "דלג על גרסה זו" : "Skip this version", action: onSkip)
                    .buttonStyle(.bordered)
                Spacer(minLength: 4)
                ArmedPrimaryButton(
                    title: hebrew ? "התקן" : "Install",
                    armed: armed,
                    progress: progress,
                    reduceMotion: reduceMotion,
                    action: onInstall
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel(Text(hebrew ? "סגור" : "Close"))
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onFocus)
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
                .strokeBorder(focused ? Clay.seed(scheme) : Color.primary.opacity(0.08), lineWidth: focused ? 2 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
        .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(hebrew ? "עדכון \(offer.version)" : "Update \(offer.version)"))
    }
}

struct SignatureLockCard: View {
    @Environment(\.colorScheme) private var scheme

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(hebrew
                ? "הקבצים של PAT לא תואמים לחתימה, ולכן עדכונים ופעולות כבויים. יש להתקין מחדש את PAT מהגרסה הרשמית."
                : "PAT's files don't match its signature, so updates and actions are off. Reinstall PAT from the official release.")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button(hebrew ? "הצג פרטים" : "Show details") {}
                .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(scheme == .dark ? 0.06 : 0.55))
        }
    }
}

struct NewSignatureCard: View {
    var onOpenSettings: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hebrew ? "ל-PAT יש עכשיו חתימה חדשה." : "PAT has a new signature.")
                .font(.system(size: 15, weight: .semibold))
            Text(hebrew
                ? "אחרי ההתקנה, macOS יבקש פעם אחת שוב הרשאה לנגישות ולהקלטת מסך."
                : "After install, macOS will ask once more for Accessibility and Screen Recording.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Text(hebrew
                ? "אם PAT כבר מופיע ברשימה: לבחור בו, ללחוץ על −, ואז להוסיף מחדש ולהפעיל."
                : "If PAT is already in the list: select it, click −, then add it again and turn it on.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button(hebrew ? "פתיחת ההגדרות" : "Open Settings", action: onOpenSettings)
                .buttonStyle(.borderedProminent)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(scheme == .dark ? 0.06 : 0.55))
        }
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
