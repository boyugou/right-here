import RightHereCore
import RightHereKit
import RightHereUpdates
import SwiftUI

/// On the Overview while there is something to say about a newer version: that it is there, how far its installation is, or why there is none.
struct UpdateCard: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    private var updates: UpdateModel { model.updates }

    var body: some View {
        switch updates.state {
        case .idle:
            EmptyView()
        case .checking:
            ProgressRow(message: .updateChecking)
        case .newest:
            line("checkmark.circle.fill", WindowPalette.success, l10n.render(.updateNewest(updates.running), isolatingValues: true))
        case .updated:
            line("checkmark.circle.fill", WindowPalette.success, l10n.render(.updateDone(updates.running), isolatingValues: true))
        case .available(let release):
            card(release) { offer(release) }
        case .downloading(let release, let part):
            card(release) { progress(.updateDownloading, part) }
        case .installing(let release):
            card(release) { progress(.updateInstalling, nil) }
        case .failed(let error, let release?):
            card(release) {
                line("exclamationmark.triangle.fill", WindowPalette.warning, error.text(in: l10n))
                HStack(spacing: WindowSpacing.related) {
                    if updates.canTryAgain(after: error) { installButton }
                    // A file that somebody else signed is not one to fetch by hand either.
                    if error != .untrusted { pageButton(release) }
                }
            }
        case .failed(let error, nil):
            line("exclamationmark.triangle.fill", WindowPalette.warning, error.text(in: l10n))
        }
    }

    private func card(_ release: AppRelease, @ViewBuilder foot: () -> some View) -> some View {
        HStack(alignment: .top, spacing: WindowSpacing.content) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title)
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WindowSpacing.content) {
                VStack(alignment: .leading, spacing: WindowSpacing.tight) {
                    Text(l10n.render(.updateAvailable(release.version), isolatingValues: true))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(l10n.render(.updateInstalled(updates.running), isolatingValues: true))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                let changes = ReleaseNotes.lines(release.notes)
                if !changes.isEmpty { ReleaseNotes(lines: changes, page: release.pageURL) }
                foot()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(WindowSpacing.editor)
        .callout(.accentColor)
    }

    private func offer(_ release: AppRelease) -> some View {
        HStack(spacing: WindowSpacing.related) {
            if updates.canInstall { installButton } else { pageButton(release) }
            Button(l10n.string(.updateSkip)) { updates.skip() }
                .buttonStyle(.bordered)
        }
    }

    private var installButton: some View {
        Button(l10n.string(.updateInstall)) { Task { await model.installUpdate() } }
            .buttonStyle(.borderedProminent)
            .disabled(model.isWorking)
    }

    private func pageButton(_ release: AppRelease) -> some View {
        Link(l10n.string(.appViewLatestRelease), destination: release.pageURL)
            .buttonStyle(.bordered)
    }

    private func progress(_ message: LocalizationKey, _ part: Double?) -> some View {
        VStack(alignment: .leading, spacing: WindowSpacing.small) {
            Text(l10n.string(message))
                .font(.callout)
                .foregroundStyle(.secondary)
            ProgressBar(part: part)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func line(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// How far a download is; without a part, that something goes on.
private struct ProgressBar: View {
    let part: Double?

    var body: some View {
        #if PREVIEW
        // The off-screen renderer does not draw AppKit's bar.
        Capsule()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { space in Capsule().fill(Color.accentColor).frame(width: space.size.width * (part ?? 1)) }
            }
        #else
        if let part { ProgressView(value: part) } else { ProgressView().progressViewStyle(.linear) }
        #endif
    }
}

/// The changes of a release, one line each. GitHub's text is Markdown: its bold words stay, and nothing else of it is drawn.
struct ReleaseNotes: View {
    let lines: [AttributedString]
    /// Where the rest is, when there are more lines than the card shows.
    let page: URL
    @Environment(\.localizer) private var l10n

    private static let mostLines = 8

    /// The items of the list in the notes, or their paragraphs when there is no list.
    static func lines(_ notes: String) -> [AttributedString] {
        let written = notes.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix(">") }
        let items = written.filter { $0.hasPrefix("- ") || $0.hasPrefix("* ") }.map { String($0.dropFirst(2)) }
        return (items.isEmpty ? written : items).map { text in
            let shown = text.withControlCharactersEscaped
            var styled = (try? AttributedString(markdown: shown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(shown)
            // Relative links lead nowhere here, and the page of the release has them all.
            for run in styled.runs where run.link != nil { styled[run.range].link = nil }
            return styled
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.small) {
            Text(l10n.string(.updateNotes))
                .font(.callout.weight(.medium))
            VStack(alignment: .leading, spacing: WindowSpacing.small) {
                ForEach(Array(lines.prefix(Self.mostLines).enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.small) {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(line)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The notes are written in English.
            .environment(\.layoutDirection, .leftToRight)
            if lines.count > Self.mostLines {
                Link(l10n.string(.appViewLatestRelease), destination: page)
                    .font(.callout)
            }
        }
    }
}

/// Asks once whether Right Here may look for updates: until the person answers, it makes no connection.
struct UpdateQuestion: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.content) {
            VStack(alignment: .leading, spacing: WindowSpacing.small) {
                Text(l10n.string(.updateAskTitle))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(l10n.string(.updateSettingCaption))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: WindowSpacing.related) {
                Button(l10n.string(.updateAskYes)) { Task { await model.setChecksForUpdates(true) } }
                Button(l10n.string(.updateAskNo)) { Task { await model.setChecksForUpdates(false) } }
            }
            .buttonStyle(.bordered)
            .disabled(model.isWorking)
        }
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

/// The answer as a setting, once there is one.
struct UpdateRow: View {
    let model: SetupModel
    let isOn: Bool
    @Environment(\.localizer) private var l10n

    var body: some View {
        SettingRow(symbol: "arrow.down.circle", title: l10n.string(.updateSettingTitle)) {
            SwitchControl(isOn: isOn, label: l10n.string(.updateSettingTitle)) { on in Task { await model.setChecksForUpdates(on) } }
                .disabled(model.isWorking)
        } notes: {
            Text(l10n.string(.updateSettingCaption))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
