#if os(macOS)
import AppKit
import Darwin
import PATCore
import SwiftUI

enum Clay {
    static func porcelain(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 237 / 255, green: 230 / 255, blue: 222 / 255)
            : Color(red: 244 / 255, green: 239 / 255, blue: 234 / 255)
    }

    static func shade(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 207 / 255, green: 197 / 255, blue: 186 / 255)
            : Color(red: 227 / 255, green: 218 / 255, blue: 209 / 255)
    }

    static func blush(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 240 / 255, green: 168 / 255, blue: 143 / 255)
            : Color(red: 242 / 255, green: 184 / 255, blue: 162 / 255)
    }

    static let ink = Color(red: 43 / 255, green: 37 / 255, blue: 34 / 255)

    static func seed(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 255 / 255, green: 138 / 255, blue: 82 / 255)
            : Color(red: 255 / 255, green: 122 / 255, blue: 61 / 255)
    }

    static func sky(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 141 / 255, green: 179 / 255, blue: 255 / 255)
            : Color(red: 111 / 255, green: 155 / 255, blue: 239 / 255)
    }

    static func leaf(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 99 / 255, green: 201 / 255, blue: 154 / 255)
            : Color(red: 79 / 255, green: 178 / 255, blue: 134 / 255)
    }

    static func ash(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 168 / 255, green: 160 / 255, blue: 154 / 255)
            : Color(red: 156 / 255, green: 148 / 255, blue: 141 / 255)
    }

    static func lilac(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 164 / 255, green: 139 / 255, blue: 255 / 255)
            : Color(red: 139 / 255, green: 108 / 255, blue: 240 / 255)
    }
}

/// Placeholder Pebble. The character sheet is the real design; this view
/// only has to make each state readable.
struct PebbleView: View {
    var state: PebbleState
    var isCapturing: Bool
    var updatePending: Bool = false
    var look: CGSize = .zero
    var ringCue: Bool = false
    var signatureLocked: Bool = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bodySize: CGSize {
        CGSize(
            width: PetLayout.pebble.width - PetLayout.bodyInset.left - PetLayout.bodyInset.right,
            height: PetLayout.pebble.height - PetLayout.bodyInset.top - PetLayout.bodyInset.bottom
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !needsClock)) { context in
            ZStack {
                contactShadow
                if state == .listening { listeningRing }
                if state == .working { workingArc }
                if isCapturing { halo }
                blob(at: context.date)
                if state == .paused { pauseBars }
                if state == .done { leafSpark }
                seed(at: context.date)
                if isCapturing { captureDot }
            }
            .scaleEffect(
                x: (ringCue ? 0.94 : 1) * scale(at: context.date).x,
                y: (ringCue ? 0.9 : 1) * scale(at: context.date).y,
                anchor: .bottom
            )
            .rotationEffect(.degrees(tilt))
            .opacity(state == .sleep ? 0.9 : 1)
        }
        .frame(width: PetLayout.pebble.width, height: PetLayout.pebble.height)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : nil, value: state)
        .accessibilityLabel(Text(label))
    }

    private var needsClock: Bool {
        guard !signatureLocked, !reduceMotion else { return false }
        switch state {
        case .idle, .sleep, .thinking: return true
        default: return updatePending
        }
    }

    private var label: String {
        var text = "Pebble, \(state.menuTitle)"
        if isCapturing { text += ", can see the screen" }
        return text
    }

    private var tilt: Double {
        switch state {
        case .error: return 4
        case .listening: return -6
        default: return 0
        }
    }

    private func scale(at date: Date) -> (x: CGFloat, y: CGFloat) {
        let base = restingScale
        guard needsClock, state == .idle || state == .sleep else { return base }
        let period: Double = state == .sleep ? 6.0 : 4.0
        let amount: Double = state == .sleep ? 0.012 : 0.02
        let seconds = date.timeIntervalSinceReferenceDate
        let wave = Darwin.sin((seconds / period) * (2.0 * Double.pi))
        let breath = CGFloat(1.0 + (amount * wave))
        return (base.x / breath.squareRoot(), base.y * breath)
    }

    private var restingScale: (x: CGFloat, y: CGFloat) {
        switch state {
        case .listening: return (0.97, 1.06)
        case .working: return (1.03, 0.95)
        case .error: return (1.02, 0.90)
        case .sleep: return (1.05, 0.90)
        case .needsApproval: return (0.98, 1.05)
        default: return (1, 1)
        }
    }

    private var contactShadow: some View {
        Ellipse()
            .fill(Color.black.opacity(scheme == .dark ? 0.30 : 0.12))
            .frame(width: bodySize.width * 0.86, height: 14)
            .offset(y: bodySize.height * 0.42)
    }

    private var listeningRing: some View {
        Ellipse()
            .stroke(Clay.sky(scheme), lineWidth: 3)
            .frame(width: bodySize.width * 0.92, height: 22)
            .offset(y: bodySize.height * 0.46)
    }

    private var workingArc: some View {
        Ellipse()
            .trim(from: 0.18, to: 0.42)
            .stroke(Clay.sky(scheme), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: bodySize.width * 0.7, height: 36)
            .rotationEffect(.degrees(180))
            .offset(y: bodySize.height * 0.40)
    }

    private var halo: some View {
        Ellipse()
            .stroke(Clay.lilac(scheme), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .frame(width: bodySize.width + 14, height: bodySize.height + 12)
    }

    private var captureDot: some View {
        Circle()
            .fill(Clay.lilac(scheme))
            .frame(width: 10, height: 10)
            .offset(x: bodySize.width * 0.42, y: -bodySize.height * 0.28)
    }

    private func blob(at date: Date) -> some View {
        ZStack {
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [Clay.porcelain(scheme), Clay.shade(scheme)],
                        center: UnitPoint(x: 0.38, y: 0.32),
                        startRadius: 4,
                        endRadius: bodySize.width * 0.7
                    )
                )
                .overlay {
                    if state == .error {
                        Ellipse().fill(Clay.ash(scheme).opacity(0.38))
                    }
                }
                .overlay {
                    if scheme == .dark {
                        Ellipse().stroke(Color.white.opacity(0.24), lineWidth: 1)
                    }
                }
            blush
            eyes(closed: blinked(at: date))
        }
        .frame(width: bodySize.width, height: bodySize.height)
    }

    private var blush: some View {
        ZStack {
            Ellipse().fill(Clay.blush(scheme).opacity(0.4)).frame(width: 26, height: 12).offset(x: -28, y: 10)
            Ellipse().fill(Clay.blush(scheme).opacity(0.4)).frame(width: 26, height: 12).offset(x: 28, y: 10)
        }
    }

    private func eyes(closed: Bool) -> some View {
        let face = expression(forceClosed: closed)
        return HStack(spacing: face.gap) {
            eye(scale: face.leftScale, kind: face.kind, tilt: face.leftTilt)
            eye(scale: face.rightScale, kind: face.kind, tilt: face.rightTilt)
        }
        .offset(x: look.width * 5, y: face.y + look.height * 4)
    }

    private func eye(scale: CGFloat, kind: EyeKind, tilt: Double) -> some View {
        Group {
            switch kind {
            case .open:
                ZStack {
                    Circle().fill(Clay.ink)
                    Circle().fill(Color.white.opacity(0.9)).frame(width: 2.6, height: 2.6).offset(x: -1.4, y: -1.8)
                }
                .frame(width: 9 * scale, height: 10 * scale)
            case .closed:
                Capsule().fill(Clay.ink).frame(width: 12 * scale, height: 2.6)
            case .happy, .sorry:
                Capsule().fill(Clay.ink).frame(width: 12 * scale, height: 3.2).rotationEffect(.degrees(tilt))
            }
        }
    }

    private func blinked(at date: Date) -> Bool {
        if signatureLocked { return false }
        if ringCue { return true }
        guard state == .idle, needsClock else { return false }
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6.4)
        return phase > 6.15
    }

    private func expression(forceClosed: Bool) -> Expression {
        switch state {
        case .listening:
            return Expression(leftScale: 1.2, rightScale: 1, gap: 18, y: -14, kind: .open)
        case .thinking:
            return Expression(gap: 15, y: -18, kind: .open)
        case .working:
            return Expression(leftScale: 0.86, rightScale: 0.86, gap: 12, y: -2, kind: .open)
        case .needsApproval:
            return Expression(leftScale: 1.32, rightScale: 1.32, gap: 20, y: -12, kind: .open)
        case .done:
            return Expression(y: -6, kind: .happy, leftTilt: -28, rightTilt: 28)
        case .error:
            return Expression(y: 2, kind: .sorry, leftTilt: 22, rightTilt: -22)
        case .sleep:
            return Expression(y: 2, kind: .closed)
        case .paused, .idle, .hidden:
            return Expression(kind: forceClosed ? .closed : .open)
        }
    }

    private func seed(at date: Date) -> some View {
        if signatureLocked {
            return Circle()
                .fill(Clay.ash(scheme))
                .frame(width: 14, height: 14)
                .shadow(color: .clear, radius: 0)
                .offset(seedOffset(at: date))
        }
        let approval = state == .needsApproval
        let pulse: Double
        if updatePending && !reduceMotion {
            pulse = 0.35 + 0.25 * (0.5 + 0.5 * Darwin.sin(date.timeIntervalSinceReferenceDate * 2.2))
        } else if updatePending {
            pulse = 0.55
        } else {
            pulse = 0
        }
        return Circle()
            .fill(Clay.seed(scheme))
            .frame(width: 14, height: 14)
            .shadow(
                color: approval || updatePending
                    ? Clay.seed(scheme).opacity(approval ? 0.9 : pulse)
                    : .clear,
                radius: approval || updatePending ? 8 : 0
            )
            .offset(seedOffset(at: date))
    }

    private func seedOffset(at date: Date) -> CGSize {
        switch state {
        case .thinking:
            let angle = date.timeIntervalSinceReferenceDate * (2.0 * Double.pi / 1.6)
            let x = Darwin.cos(angle) * 34.0
            let y = Darwin.sin(angle) * 12.0 - 48.0
            return CGSize(width: x, height: y)
        case .needsApproval:
            return CGSize(width: 8, height: -52)
        default:
            return CGSize(width: 48, height: -16)
        }
    }

    private var pauseBars: some View {
        HStack(spacing: 3) {
            Capsule().frame(width: 3, height: 12)
            Capsule().frame(width: 3, height: 12)
        }
        .foregroundStyle(Clay.ash(scheme))
        .offset(x: 52, y: -58)
    }

    private var leafSpark: some View {
        Circle()
            .fill(Clay.leaf(scheme))
            .frame(width: 8, height: 8)
            .offset(x: -40, y: -46)
    }
}

private enum EyeKind {
    case open
    case closed
    case happy
    case sorry
}

private struct Expression {
    var leftScale: CGFloat = 1
    var rightScale: CGFloat = 1
    var gap: CGFloat = 16
    var y: CGFloat = -8
    var kind: EyeKind = .open
    var leftTilt: Double = 0
    var rightTilt: Double = 0
}

struct PebbleSliverView: View {
    var isCapturing: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ZStack(alignment: .trailing) {
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [Clay.porcelain(scheme), Clay.shade(scheme)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 74, height: 68)
                .offset(x: 40)
            Circle()
                .fill(Clay.ink)
                .frame(width: 7, height: 8)
                .offset(x: -4, y: -8)
            if isCapturing {
                Rectangle()
                    .fill(Clay.lilac(scheme))
                    .frame(width: 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(x: shown || reduceMotion ? 0 : 18)
        .opacity(shown || reduceMotion ? 1 : 0)
        .onAppear {
            if reduceMotion {
                shown = true
            } else {
                withAnimation(.easeOut(duration: 0.22)) { shown = true }
            }
        }
        .clipped()
        .accessibilityLabel(Text(isCapturing ? "Pebble is hidden and can see the screen" : "Pebble is hidden"))
    }
}
#endif
