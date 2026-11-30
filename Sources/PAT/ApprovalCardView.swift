#if os(macOS)
import PATCore
import SwiftUI

/// A small card for one action that needs a person. Clicks only:
/// the card does not listen for Return or Escape, so a stray key cannot allow it.
struct ApprovalCardView: View {
    var request: ApprovalRequest
    var note: String?
    var armed: Bool = false
    var focused: Bool = false
    var progress: Double = 0
    var reduceMotion: Bool = false
    var detailsHidden: Bool = false
    var titleStaysGeneric: Bool = false
    var onAllow: () -> Void
    var onDeny: () -> Void
    var onClose: () -> Void = {}
    var onFocus: () -> Void = {}
    var onShowDetails: () -> Void = {}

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
            if titleStaysGeneric {
                Text(hebrew ? "ייתכן שאתה משתף את המסך" : "You might be sharing your screen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !detailsHidden, let detail = request.detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !detailsHidden, let recipient = request.recipient, !recipient.isEmpty {
                Text(recipient)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !detailsHidden, let amount = request.amount, !amount.isEmpty {
                Text(amount)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !detailsHidden, let note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Clay.ash(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !detailsHidden, reduceMotion && !armed {
                Text(hebrew ? "מוכן בעוד שנייה" : "Ready in 1 s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if detailsHidden {
                Button(hebrew ? "הצג פרטים" : "Show details", action: onShowDetails)
                    .buttonStyle(.bordered)
            } else {
                HStack(spacing: 8) {
                    Button(hebrew ? "לא עכשיו" : "Not now", action: onDeny)
                        .buttonStyle(.bordered)
                    Button(hebrew ? "ערוך" : "Edit") {}
                        .buttonStyle(.bordered)
                        .disabled(true)
                    Spacer(minLength: 4)
                    ArmedPrimaryButton(
                        title: hebrew ? "אשר" : "Approve",
                        armed: armed,
                        progress: progress,
                        reduceMotion: reduceMotion,
                        action: onAllow
                    )
                }
            }
            CardKeyHints(
                focused: focused,
                armed: CardKeys.showsReturnHint(armed: armed, detailsHidden: detailsHidden)
            )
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
        .environment(\.layoutDirection, hebrew ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(prompt))
    }

    private var prompt: String {
        let phrase = ApprovalHeadline.phrase(
            action: request.action,
            genericAction: request.genericAction,
            detailsHidden: titleStaysGeneric
        )
        let lead = hebrew ? "PAT רוצה:" : "PAT wants to:"
        if hebrew && titleStaysGeneric {
            return "\(lead) \(hebrewPhrase(phrase))"
        }
        return "\(lead) \(phrase)"
    }

    private func hebrewPhrase(_ phrase: String) -> String {
        switch phrase {
        case "send an email": return "לשלוח דוא״ל"
        case "look at the screen": return "להסתכל על המסך"
        case "continue": return "להמשיך"
        default: return phrase
        }
    }
}
#endif
