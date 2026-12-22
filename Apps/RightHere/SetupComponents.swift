import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

// The sections of the setup window. Each is written from the model's answers; the words are catalog entries (`Localizer`), and what
// is only a name, a path or a command is `Text(verbatim:)`, so that a literal that a translation would miss does not get in.

extension View {
    /// A panel of the window: a group of rows a shade off the window's ground, as the grouped settings of macOS 26 draw theirs.
    func panel(cornerRadius: CGFloat = WindowRadius.card) -> some View {
        modifier(Card(fill: Color.primary.opacity(0.035), edge: Color.primary, cornerRadius: cornerRadius))
    }

    /// A card that asks for something: the first steps, a change waiting for a yes, a copy of the app to leave. Its colour says which.
    func callout(_ tint: Color) -> some View {
        modifier(Card(fill: tint.opacity(0.09), edge: tint, cornerRadius: WindowRadius.card))
    }
}

/// The ground of a panel or a callout. It has no edge of its own, as the groups of macOS 26 have none, unless the person asked for more contrast.
private struct Card: ViewModifier {
    let fill: Color
    let edge: Color
    let cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay {
                if contrast == .increased { shape.strokeBorder(edge.opacity(0.45), lineWidth: 1) }
            }
    }
}

extension String {
    /// A command-line flag as a sentence shows it: a hyphen is a place to break a line, which left `--` at the end of one line and the rest of the flag on the next.
    var keptWhole: String { replacingOccurrences(of: "-", with: "\u{2011}") }
}

extension View {
    /// At the trailing edge of the page, as the buttons under a group of macOS 26's settings stand (Add…, New…, Remove…).
    func atTrailingEdge() -> some View {
        HStack(spacing: .zero) {
            Spacer(minLength: .zero)
            self
        }
    }
}

/// A list that has nothing in it yet: the group it would fill, with what would be there said in its middle, so that the page keeps the shape it
/// has once there is something.
struct EmptyList<Message: View>: View {
    @ViewBuilder let message: Message

    var body: some View {
        message
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, WindowSpacing.panel)
            .padding(.vertical, WindowSpacing.content)
            .panel()
    }
}

/// The button that takes a thing of the config away, under its page at the trailing edge: a button with a frame and its words in red, as macOS
/// draws one that deletes (a red word alone is how a phone lists it).
struct RemoveButton: View {
    let title: String
    /// Red for what deletes; the accent colour for what puts a built-in thing back.
    var tint: Color = WindowPalette.danger
    let action: () async -> Void

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            Text(verbatim: title)
                .foregroundStyle(tint)
        }
        .buttonStyle(.bordered)
        .atTrailingEdge()
    }
}

/// Rows in one group with a hairline between two, as the grouped lists of macOS 26 have them (a row is not a card of its own).
struct RowGroup<Content: View>: View {
    /// Where the line between two rows starts: under the rows' text, past an icon or a tile.
    var inset: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: .zero) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        GroupLine()
                            .padding(.leading, inset)
                            .padding(.trailing, WindowSpacing.card)
                    }
                    row
                }
            }
        }
        .panel()
    }
}

/// A word about a row (Built in, Customized, Main working copy): small and grey in a capsule, the same on every page.
struct Tag: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, WindowSpacing.small)
            .padding(.vertical, WindowSpacing.badgeInset)
            .background(Color.primary.opacity(0.08), in: Capsule())
    }
}

/// Rows in one group with a hairline between two, drawn over the foot of a row: the rows keep the heights that a drag counts places with.
struct LinedRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: .zero) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    row.overlay(alignment: .bottom) {
                        if index < rows.count - 1 {
                            GroupLine()
                                .padding(.horizontal, WindowSpacing.card)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .panel()
    }
}

/// The sentence that says how the setup stands.
func statusTitle(_ state: SetupSummary.State) -> LocalizationKey { state.titleKey }

/// The language the window is written in: the config's `general.language`, or the system's (`SetupModel.localizer`). The window sets it at its root.
private struct LocalizerKey: EnvironmentKey {
    static let defaultValue = Localizer.system
}

extension EnvironmentValues {
    var localizer: Localizer {
        get { self[LocalizerKey.self] }
        set { self[LocalizerKey.self] = newValue }
    }
}

/// What the doctor says, written for the window: a command between backticks is code, and a path starts from `~`.
enum DoctorText {
    static func styled(_ text: String, home: String) -> AttributedString {
        var result = AttributedString()
        for (index, part) in PathDisplay.abbreviatingHome(text, home: home).split(separator: "`", omittingEmptySubsequences: false).enumerated() {
            var piece = AttributedString(String(part))
            // A point smaller than the sentence: a monospaced word of the same size looks larger and wider than the words around it.
            if index % 2 == 1 { piece.font = WindowType.command }
            result += piece
        }
        return result
    }
}

/// A sentence of the catalog that may name a command between backticks: the command is written as code, as the doctor's are.
struct Prose: View {
    let key: LocalizationKey
    let home: String
    @Environment(\.localizer) private var l10n

    var body: some View {
        Text(DoctorText.styled(l10n.string(key), home: home))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The small spinner of something under way. The preview draws one of its own: ImageRenderer draws a `ProgressView` as a "prohibited"
/// sign, which the pictures of the window (the website's among them) would show. The stand-in has the small spinner's measures on macOS 27.2
/// (`preview_setup.sh --real-controls`): 16 points across, twelve thin spokes.
struct Spinner: View {
    var body: some View {
        #if STANDINS
        ZStack {
            ForEach(0..<12) { index in
                Capsule()
                    .fill(Color.secondary.opacity(0.2 + 0.8 * Double(index) / 11))
                    .frame(width: 1.4, height: 4)
                    .offset(y: -5.5)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
        }
        .frame(width: 16, height: 16)
        #else
        ProgressView()
            .controlSize(.small)
        #endif
    }
}

/// A line that says what is happening, with a spinner.
struct ProgressRow: View {
    let message: LocalizationKey
    @Environment(\.localizer) private var l10n

    var body: some View {
        HStack(spacing: WindowSpacing.related) {
            Spinner()
            Text(l10n.string(message))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// What the last action said: a confirmation, or why it did not work (with the symbol that says which).
struct NoticeLine: View {
    let notice: SetupNotice
    var font: Font = .caption2
    @Environment(\.localizer) private var l10n

    var body: some View {
        HStack(alignment: .top, spacing: WindowSpacing.small) {
            Image(systemName: notice.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.isProblem ? WindowPalette.warning : WindowPalette.success)
                .accessibilityHidden(true)
            Text(notice.text(in: l10n))
                .font(font)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

struct RowIconButton: View {
    let symbol: String
    let help: String
    var accessibilityLabel: String? = nil
    let action: () -> Void

    var body: some View {
        PlainButton(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(accessibilityLabel ?? help)
    }
}

/// A small button that shows a folder in Finder.
struct RevealButton: View {
    let path: String
    @Environment(\.localizer) private var l10n

    var body: some View {
        RowIconButton(symbol: "magnifyingglass", help: l10n.string(.actionReveal)) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }
}

/// A block of text that a person can copy: a JSON snippet or the commands of a plugin.
struct CodeBlock: View {
    let code: String

    var body: some View {
        Text(verbatim: code)
            .font(WindowType.command)
            .multilineTextAlignment(.leading)
            .padding(WindowSpacing.group)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
            .textSelection(.enabled)
            // JSON and commands are written left to right in every language; a right-to-left window put their indentation at the wrong end.
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// A path, as one left-to-right run: a folder named in Arabic or Hebrew made the line right to left, with `~` at its far end. It is in the
/// window's own font, as Finder and System Settings write paths: a monospaced one joined no Arabic letters, and stood beside the same path
/// in the proportional font elsewhere on a page.
struct PathText: View {
    let path: String
    var font: Font = .callout

    var body: some View {
        Text(verbatim: "\u{2066}" + path + "\u{2069}")
            .font(font)
    }
}

/// A switch. In the preview, which draws nothing for a control that AppKit draws, a capsule and a knob stand for it, with the switch's own measures: on
/// macOS 27.2 the track is 54 by 24 points and the knob a pill of 32 by 20, 2 points in (`preview_setup.sh --real-controls`, measured in pixels).
struct SwitchControl: View {
    let isOn: Bool
    let label: String
    let set: (Bool) -> Void

    var body: some View {
        #if STANDINS
        Capsule()
            .fill(isOn ? Color.accentColor : Color.primary.opacity(0.13))
            .frame(width: 54, height: 24)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(WindowPalette.lightSelection)
                    .shadow(color: WindowPalette.shadow.opacity(0.18), radius: 1.5, y: 1)
                    .frame(width: 32, height: 20)
                    .padding(WindowSpacing.tight)
            }
            .accessibilityLabel(label)
        #else
        Toggle(isOn: Binding(get: { isOn }, set: set)) { EmptyView() }
            .toggleStyle(.switch)
            .labelsHidden()
            .accessibilityLabel(label)
        #endif
    }
}
