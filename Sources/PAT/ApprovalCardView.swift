#if os(macOS)
import PATCore
import SwiftUI

/// A small card for one action that needs a person. Clicks only:
/// the card does not listen for Return or Escape, so a stray key cannot allow it.
struct ApprovalCardView: View {
    var request: ApprovalRequest
    var note: String?
    var armed: Bool = false
    var progress: Double = 0
    var reduceMotion: Bool = false
    var onAllow: () -> Void
    var onDeny: () -> Void
    var onClose: () -> Void = {}
    var onFocus: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    private var hebrew: Bool {
        Locale.preferredLanguages.first?.hasPrefix("he") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(prompt)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = request.detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Clay.ash(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if reduceMotion && !armed {
                Text(hebrew ? "מוכן בעוד שנייה" : "Ready in 1 s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(hebrew ? "דחה" : "Deny", action: onDeny)
                    .buttonStyle(.bordered)
                Spacer(minLength: 8)
                ArmedPrimaryButton(
                    title: hebrew ? "אשר" : "Allow",
                    armed: armed,
                    progress: progress,
                    reduceMotion: reduceMotion,
                    action: onAllow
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
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(prompt))
    }

    private var prompt: String {
        let lead = hebrew ? "PAT רוצה:" : "PAT wants to:"
        return "\(lead) \(request.action)"
    }
}
#endif
