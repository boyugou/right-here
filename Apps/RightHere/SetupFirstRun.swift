import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

// The first run of the setup window: the choice of terminal, editor and agents before any config file exists, and the list of what
// setup did. The words are catalog entries (`Localizer`); a name of an app or an agent is `Text(verbatim:)`.

/// Lays its children out in rows that wrap, starting at the leading edge: from the right in a right-to-left language.
struct FlowLayout: Layout {
    var spacing: CGFloat = WindowSpacing.related

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            // SwiftUI mirrors layout coordinates; doing it here too puts RTL choices on the opposite side of their heading.
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// The app runs from a disk image, another volume or the temporary copy macOS makes of a download. Said before anything is tried, with what to do: the
/// buttons that would set up are off until the app is somewhere that stays.
struct LocationCard: View {
    @Environment(\.localizer) private var l10n

    var body: some View {
        HStack(alignment: .top, spacing: WindowSpacing.group) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(WindowPalette.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                Text(l10n.string(.appLocationTitle))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(l10n.string(.appLocationBody))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: .zero)
        }
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .callout(WindowPalette.warning)
        .accessibilityElement(children: .combine)
    }
}

/// The card of a first run: the terminals and editors installed on this Mac, the agents Right Here knows (the ones found are checked),
/// and the button that sets everything up with what is chosen. It is shown only while there is no config file: the choice is written
/// because the file does not exist yet, and nothing here ever changes a file that is there.
struct FirstRunChooser: View {
    @Bindable var model: SetupModel
    @State private var showMoreAgents = false
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.editor) {
            VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                Text(l10n.string(.appSetupTitle))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(l10n.string(.appSetupBody))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let offer = model.offer {
                choice(.appCheckTerminal) {
                    applicationPicker(.appCheckTerminal, options: offer.terminals, selection: $model.selectedTerminal)
                }
                choice(.appCheckEditor) {
                    applicationPicker(.appCheckEditor, options: offer.editors, selection: $model.selectedEditor)
                }
                choice(.appSetupAgents, hint: offer.loginShellAnswered ? .appSetupAgentsHint : nil) {
                    VStack(alignment: .leading, spacing: WindowSpacing.row) {
                        let found = offer.agents.filter(\.available)
                        let missing = offer.agents.filter { !$0.available }
                        if !offer.loginShellAnswered {
                            Text(l10n.string(.appSetupShellSilent))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if model.isRefreshing {
                                ProgressRow(message: .appChecking)
                            } else {
                                Button(l10n.string(.appTryAgain)) { Task { await model.refresh() } }
                                    .buttonStyle(.bordered)
                            }
                        }
                        if !offer.loginShellAnswered || found.isEmpty {
                            agentChoices(offer.agents)
                        } else {
                            agentChoices(found)
                            let selectedMissing = missing.filter { model.selectedAgents.contains($0.id) }
                            if !showMoreAgents && !selectedMissing.isEmpty {
                                agentChoices(selectedMissing)
                            }
                            if !missing.isEmpty {
                                DisclosureGroup(isExpanded: $showMoreAgents) {
                                    VStack(alignment: .leading, spacing: WindowSpacing.related) {
                                        Text(l10n.string(.appSetupNotFound))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        agentChoices(missing, quiet: true)
                                    }
                                    .padding(.top, WindowSpacing.related)
                                } label: {
                                    Text(l10n.string(.appMoreAgents)).font(.callout)
                                }
                            }
                        }
                    }
                }
            } else {
                ProgressRow(message: .appChecking)
            }

            // The default button at the trailing edge, as a sheet of macOS has it; what it is doing stands before it.
            HStack(spacing: WindowSpacing.group) {
                if model.isSettingUp {
                    ProgressRow(message: model.setupPhase?.messageKey ?? .appSettingUp)
                }
                Spacer(minLength: .zero)
                Button(l10n.string(.appSetupButton)) { Task { await model.setUp() } }
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .modifier(DefaultButton(enabled: model.canSubmitFirstRun))
            }
        }
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    @ViewBuilder private func applicationPicker(_ title: LocalizationKey, options: [SetupOffer.Option], selection: Binding<String?>) -> some View {
        if !options.isEmpty {
            Picker(l10n.string(title), selection: Binding(get: { selection.wrappedValue ?? "" }, set: { selection.wrappedValue = $0 })) {
                ForEach(options) { option in
                    Group {
                        if let icon = model.image(for: option.icon) {
                            Label { Text(verbatim: option.name) } icon: { Image(nsImage: icon) }
                        } else {
                            Text(verbatim: option.name)
                        }
                    }
                    .tag(option.id)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(l10n.string(title))
            .padding(.vertical, WindowSpacing.small)
        } else {
            Text(l10n.string(.appNoneFound))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func agentChoices(_ agents: [SetupOffer.Option], quiet: Bool = false) -> some View {
        FlowLayout(spacing: WindowSpacing.group) {
            ForEach(agents) { agent in
                Toggle(isOn: Binding(
                    get: { model.selectedAgents.contains(agent.id) },
                    set: { model.chooseAgent(agent.id, selected: $0) })) {
                    Text(verbatim: agent.name)
                        .font(.callout)
                        .foregroundStyle(quiet && !model.selectedAgents.contains(agent.id) ? Color.secondary : Color.primary)
                }
                .toggleStyle(.checkbox)
                .fixedSize()
                .frame(minHeight: 28)
            }
        }
    }

    private func choice<Content: View>(_ title: LocalizationKey, hint: LocalizationKey? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            Text(l10n.string(title))
                .font(.callout.weight(.medium))
            content()
            if let hint {
                Text(l10n.string(hint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l10n.string(title))
        .disabled(model.isWorking)
    }
}

/// What the first setup did: each thing it put in place, with a mark. The way it came out is said only when it is not simply "created",
/// and the reason when a step was skipped or failed, so that a setup that went well is one calm line. What the person chose that could
/// not be applied (the config was there, and a config is never rewritten) is said with the edits that would apply it, and every warning of
/// the report is said: both are English as the command line says them, since they are the report's own sentences.
struct SetupDonePanel: View {
    let report: SetupReport
    let home: String
    /// Whether the Finder extension is switched on now. Registering it is what setup does; the switch in System Settings is the person's, and the
    /// mark of the extension says so while it is off, directly above the step of the card that tells them where.
    let extensionIsOn: Bool
    var showTitle = true
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.row) {
            if showTitle {
                Text(l10n.string(.appSetupDoneTitle))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            FlowLayout(spacing: WindowSpacing.content) {
                ForEach(Array(report.steps.enumerated()), id: \.offset) { _, step in
                    SetupStepMark(step: step, home: home, extensionIsOn: extensionIsOn)
                }
            }
            ForEach(Array(report.steps.enumerated()), id: \.offset) { _, step in
                if let reason = SetupStepMark.reason(step) {
                    HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.small) {
                        Text(DoctorText.styled(l10n.string(step.piece.titleKey), home: home))
                            .font(.callout.weight(.medium))
                        Text(DoctorText.styled(l10n.render(reason, isolatingValues: true), home: home))
                            .font(.callout)
                            .foregroundStyle(step.outcome == .failed ? .primary : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            if !report.configEdits.isEmpty {
                VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                    note(SetupReport.editsHeading, symbol: "pencil.line", color: .accentColor)
                    ForEach(Array(report.configEdits.enumerated()), id: \.offset) { _, edit in
                        Text(DoctorText.styled(l10n.render(.doctorVerbatim(Fence.withoutMarks(edit.instruction)), isolatingValues: true), home: home))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .padding(.leading, WindowSpacing.nested)
                    }
                }
            }
            ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                note(warning, symbol: "exclamationmark.triangle.fill", color: WindowPalette.warning)
            }
        }
        // The inset of the cards it stands above (the steps of a first run, the chooser), so their text lines up.
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

extension SetupDonePanel {
    /// A sentence of the report beside a mark, as it is: the report's own words, not the catalog's.
    private func note(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(DoctorText.styled(l10n.render(.doctorVerbatim(Fence.withoutMarks(text)), isolatingValues: true), home: home))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

/// One thing setup put in place: a mark, its name, and how it came out when that is worth saying.
struct SetupStepMark: View {
    let step: SetupStep
    let home: String
    let extensionIsOn: Bool
    @Environment(\.localizer) private var l10n

    var body: some View {
        HStack(spacing: WindowSpacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(DoctorText.styled(l10n.string(step.piece.titleKey), home: home))
                .font(.callout)
            if let remark {
                Text(remark)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        // One stop for VoiceOver: the name, then how it came out.
        .accessibilityElement(children: .combine)
    }

    /// How it came out, when "created" does not say it: updated, already in place, skipped, failed, or how many Quick Actions.
    private var remark: String? {
        // The doctor's sentences start in lower case (they follow a title and a colon); beside the outcome words here they start as those do.
        func sentence(_ text: String) -> String { text.prefix(1).uppercased(with: Locale(identifier: l10n.resolvedLanguage)) + text.dropFirst() }
        if step.piece == .finderExtension, !extensionIsOn, step.outcome == .created || step.outcome == .updated || step.outcome == .unchanged {
            return sentence(l10n.render(.doctorExtensionDisabled))
        }
        switch step.outcome {
        case .created:
            guard step.piece == .services, let detail = step.detail else { return nil }
            return sentence(l10n.render(detail))
        case .updated: return l10n.string(.appSetupUpdated)
        case .unchanged: return l10n.string(.appSetupUnchanged)
        case .skipped: return l10n.string(.appSetupSkipped)
        case .failed: return l10n.string(.appSetupFailed)
        }
    }

    /// Why a step was skipped or failed, in its own words; nothing for a step that worked.
    static func reason(_ step: SetupStep) -> LocalizedMessage? {
        step.outcome == .skipped || step.outcome == .failed ? step.detail : nil
    }


    /// The extension is put in place and still switched off: in place, and not done, so not the green mark of the others.
    private var waitsForTheSwitch: Bool {
        step.piece == .finderExtension && !extensionIsOn && [.created, .updated, .unchanged].contains(step.outcome)
    }

    private var symbol: String {
        if waitsForTheSwitch { return "exclamationmark.circle.fill" }
        return switch step.outcome {
        case .created, .updated, .unchanged: "checkmark.circle.fill"
        case .skipped: "minus.circle.fill"
        case .failed: "xmark.octagon.fill"
        }
    }

    private var color: Color {
        if waitsForTheSwitch { return WindowPalette.warning }
        return switch step.outcome {
        case .created, .updated, .unchanged: WindowPalette.success
        case .skipped: .secondary
        case .failed: WindowPalette.danger
        }
    }
}
