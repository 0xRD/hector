import HectorCore
import SwiftUI

/// The verdict at the bottom of the sidebar: is this Mac protected, or only observed?
/// Clicking it opens Blocklists, or the helper's settings when the helper is what needs a look.
struct ProtectionStatusFooter: View {
    @Environment(BlockingController.self) private var blocking
    @Environment(WindowState.self) private var state
    @Binding var selection: SidebarItem?

    var body: some View {
        let verdict = self.verdict
        Button {
            if opensHelper { state.openSettings(.helper) } else { selection = .blocklists }
        } label: {
            HStack(spacing: 10) {
                if verdict.kind == .ok {
                    // Hector with his shield up while something is blocked.
                    HectorShield(tint: verdict.kind.color).frame(width: 30, height: 30)
                } else {
                    SymbolTile(verdict.symbol, tint: verdict.kind.color, size: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verdict.title)
                        .font(.callout.weight(.semibold))
                    Text(verdict.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .contentShape(Rectangle())
            .cardSurface(cornerRadius: Radius.md)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.xs)
        .padding(.bottom, Spacing.md)
        .help(opensHelper ? "Open the helper's settings" : "Open Blocklists")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Protection: \(verdict.title). \(verdict.detail)")
        .accessibilityHint(opensHelper ? "Opens the helper's settings" : "Opens Blocklists")
        .accessibilityAddTraits(.isButton)
    }

    private var opensHelper: Bool { blocking.helper == .notInstalled || blocking.helperNeedsAttention }

    private struct Verdict {
        let title: String
        let detail: String
        let symbol: String
        let kind: StatusKind
    }

    private var verdict: Verdict {
        switch blocking.helper {
        case .checking:
            return Verdict(title: "Checking protection…", detail: "Asking the helper…", symbol: "shield", kind: .neutral)
        case .notInstalled:
            return Verdict(title: "Observe only", detail: "Install the helper to block", symbol: "eye", kind: .neutral)
        case .unreachable:
            return Verdict(title: "Helper not answering", detail: "Open its settings to retry", symbol: "exclamationmark.shield", kind: .danger)
        case .ready(let status):
            // Easy to miss otherwise: after an upgrade of the app the old helper keeps running,
            // and only Blocklists said so.
            if blocking.helperNeedsUpdate {
                return Verdict(title: "Update the helper", detail: "Helper \(status.version) · app \(HectorVersion.current)",
                               symbol: "arrow.triangle.2.circlepath", kind: .warning)
            }
            guard status.pfEnabled && status.anchorLoaded else {
                return Verdict(title: "Helper ready", detail: "Nothing is blocked yet", symbol: "shield", kind: .info)
            }
            guard let summary = blocking.enforcedSummary else {
                return Verdict(title: "Helper ready", detail: "Nothing is blocked yet", symbol: "shield", kind: .info)
            }
            return Verdict(title: "Blocking on", detail: blocking.enforcedVolume ?? summary, symbol: "checkmark.shield.fill", kind: .ok)
        }
    }
}
