import SwiftUI

// The frame every screen shares: a headline that states the verdict at the top, and one footer
// with the changes waiting to be applied and the equivalent `hector` command. See docs/DESIGN.md,
// "Screen recipe".

/// The top of a screen: what Hector found, in one sentence, then a quiet line of context.
///
/// The screen's name is already in the sidebar and the toolbar, so the headline never repeats it.
/// `trailing` holds the screen's controls, visible and labeled: filters, then actions, Refresh last.
///
///     ScreenHeadline("2 items are worth a look", subtitle: "9 items start by themselves")
struct ScreenHeadline<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        // Side by side while the sentence keeps to one line; otherwise the controls go under it.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: Spacing.lg) {
                sentence
                Spacer(minLength: 0)
                ControlRow { trailing }.fixedSize()
            }
            VStack(alignment: .leading, spacing: Spacing.sm) {
                sentence
                ControlRow { trailing }
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.lg)
        .padding(.bottom, Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sentence: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.displayTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Controls side by side, continued on the next line when the window is too narrow for all of them.
private struct ControlRow: Layout {
    private let spacing = Spacing.sm

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = self.lines(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: lines.map(\.width).max() ?? 0,
                      height: lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(lines.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(of: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(of subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            // Half a point of tolerance: the width comes back rounded to the pixel grid.
            if let last = lines.last, last.width + spacing + size.width <= width + 0.5 {
                lines[lines.count - 1].indices.append(index)
                lines[lines.count - 1].width += spacing + size.width
                lines[lines.count - 1].height = max(last.height, size.height)
            } else {
                lines.append(Line(indices: [index], width: size.width, height: size.height))
            }
        }
        return lines
    }
}

extension ScreenHeadline where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}

extension View {
    /// Paints a section header of an inset `List` in the canvas color. AppKit draws a white band
    /// behind the pinned header, wider and taller than the header itself, so the color spills over
    /// the row's margins. `bottom` stops just short of the separator, which stays visible.
    func canvasSectionHeader(bottom: CGFloat) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Color.surfaceCanvas
                    .padding(.horizontal, -40)
                    .padding(.top, -12)
                    .padding(.bottom, -bottom)
            }
    }
}

/// A short technical fact at the end of the footer: "scanned at 6:10 AM", "GeoIP 618,402 ranges".
struct FooterFact: Identifiable {
    let text: String
    var systemImage: String?
    /// Only for a fact that needs a look; the others stay gray.
    var kind: StatusKind?
    var help: String?

    var id: String { text }

    init(_ text: String, systemImage: String? = nil, kind: StatusKind? = nil, help: String? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.kind = kind
        self.help = help
    }
}

/// The bottom of every screen: the changes waiting to be applied, if any, then the `hector`
/// command that shows the same thing in a terminal, and a few technical facts.
///
/// Put it last in the `VStack` of the screen, inside its `.inspector`:
///
///     VStack(spacing: 0) { content; ScreenFooter(command: "hector persistence", facts: […]) }
struct ScreenFooter: View {
    /// `nil` where the command-line tool has no equivalent.
    let command: String?
    var facts: [FooterFact] = []

    var body: some View {
        VStack(spacing: 0) {
            PendingChangesBar()
            Divider()
            HStack(spacing: Spacing.lg) {
                if let command { FooterCommand(command: command) }
                Spacer(minLength: Spacing.sm)
                // In a narrow window, fewer whole facts rather than several cut ones: the first
                // ones matter most.
                ViewThatFits(in: .horizontal) {
                    factRow(facts.count)
                    factRow(2)
                    factRow(1)
                    factRow(0)
                }
            }
            .font(.dataMonoCaption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, Spacing.xl)
            .frame(height: 28)
        }
        .background(Color.surfaceInset)
    }

    private func factRow(_ count: Int) -> some View {
        HStack(spacing: Spacing.lg) {
            ForEach(facts.prefix(count)) { FooterFactLabel(fact: $0) }
        }
    }
}

/// "$ hector processes": copied with one click.
private struct FooterCommand: View {
    let command: String

    var body: some View {
        let id = AnyHashable("command:" + command)
        let copied = CopyFeedback.shared.copiedID == id
        Button {
            CopyFeedback.shared.copy(command, id: id)
        } label: {
            HStack(spacing: 6) {
                Text("$").foregroundStyle(Color.hectorOK)
                Text(command).foregroundStyle(Color.primary)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied ? Color.hectorOK : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(copied ? "Copied" : "Copy this command: it shows the same thing in a terminal")
        .accessibilityLabel("Copy the command \(command)")
    }
}

private struct FooterFactLabel: View {
    let fact: FooterFact

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = fact.systemImage ?? fact.kind?.symbol {
                Image(systemName: symbol).imageScale(.small)
            }
            Text(fact.text).truncationMode(.tail)
        }
        .foregroundStyle(fact.kind?.color ?? Color.secondary)
        .help(fact.help ?? fact.text)
        .accessibilityElement(children: .combine)
    }
}

/// The one place that says changes wait to be applied, whatever screen they were made on.
/// Takes no room when there are none.
struct PendingChangesBar: View {
    @Environment(BlockingController.self) private var blocking

    var body: some View {
        let count = blocking.pendingChanges
        if count > 0 {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: Spacing.md) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.title3)
                        .foregroundStyle(Color.hectorWarning)
                        .accessibilityHidden(true)
                    Text(count == 1 ? "1 change waiting" : "\(count) changes waiting")
                        .fontWeight(.semibold)
                        .fixedSize()
                    if let error = blocking.lastError {
                        Text(error).foregroundStyle(Color.hectorDanger).lineLimit(1).help(error)
                    } else {
                        // Whole or not at all: a cut sentence says nothing.
                        ViewThatFits(in: .horizontal) {
                            Text("\(blocking.changesSummary). Nothing changes until you apply.")
                            Text("\(blocking.changesSummary).")
                            Text("")
                        }
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("\(blocking.changesSummary). Applying reloads pf (the macOS firewall) and rewrites Hector's part of /etc/hosts.")
                    }
                    Spacer(minLength: Spacing.sm)
                    if blocking.isWorking { ProgressView().controlSize(.small) }
                    if blocking.isHelperReady {
                        Button("Discard") { blocking.discard() }
                            .fixedSize()
                            .disabled(blocking.isWorking)
                        Button("Apply…") { Task { await blocking.apply() } }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()
                            .disabled(blocking.isWorking)
                    } else {
                        Button("Install Helper…") { Task { await blocking.installHelper() } }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()
                            .disabled(blocking.isWorking)
                    }
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.vertical, Spacing.sm)
            }
            .background(Color.hectorWarningWash)
            .accessibilityElement(children: .contain)
        }
    }
}
