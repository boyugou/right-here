import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// Every check of the doctor, with what it found and what to do. The launch test is here, where its answer goes.
struct ChecksPage: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(alignment: .center, spacing: WindowSpacing.group) {
                Text(l10n.string(statusTitle(model.summary.state)))
                    .font(.body.weight(.medium))
                Spacer(minLength: WindowSpacing.group)
                Button {
                    Task { await model.testLaunch() }
                } label: {
                    Label(l10n.string(.appTestLaunch), systemImage: "play.circle")
                }
                .buttonStyle(.bordered)
                // The test goes through the extension: with it off it would wait its 75 seconds and say the extension did not answer.
                .disabled(model.isWorking || model.isRefreshing || model.summary.extensionNeedsSetup)
            }

            if model.isTestingLaunch {
                ProgressRow(message: .appTesting)
            }

            if model.checks.isEmpty {
                ProgressRow(message: .appChecking)
            } else {
                VStack(spacing: .zero) {
                    ForEach(Array(model.checks.enumerated()), id: \.element.id) { index, check in
                        CheckRow(check: check, home: model.homePath, firstRun: model.needsFirstRunChoice, busy: model.isWorking || !model.canSetUp) { action in
                            switch action {
                            case .repair: Task { await model.repair() }
                            case .extensionSettings: model.showExtensionSettings()
                            case .page(let tab): model.select(tab)
                            case .diagnosedConfig: Task { await model.showConfigProblem() }
                            case .revealOtherCopies: NSWorkspace.shared.activateFileViewerSelecting(model.otherCopies.map { URL(fileURLWithPath: $0.path) })
                            }
                        }
                        if index < model.checks.count - 1 {
                            // From where the check's text starts, past its symbol.
                            GroupLine()
                                .padding(.leading, WindowSpacing.optionIndent)
                                .padding(.trailing, WindowSpacing.card)
                        }
                    }
                }
                .panel()
            }
        }
    }
}

/// One check: its title, what was found, its notes and what to do. The status is spoken once, as the value of the row.
struct CheckRow: View {
    let check: DoctorCheck
    let home: String
    /// There is no config file yet: the way in is the Set Up button of the first page, not Install or Repair.
    let firstRun: Bool
    /// Something runs, or this copy cannot set anything up: the buttons are off.
    var busy = false
    var perform: (SetupFixAction) -> Void = { _ in }
    @Environment(\.localizer) private var l10n


    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.group) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                Text(check.title(in: l10n))
                    .font(.body)
                if let detail = check.detail {
                    line(detail, .secondary)
                }
                ForEach(Array(check.notes.enumerated()), id: \.offset) { _, note in
                    line(note, .secondary)
                }
                if let fix = check.fix {
                    let action = SetupFixAction(fix: fix, firstRun: firstRun)
                    let sentence = inTheWindow(fix)
                    // "Press Install or Repair." above an Install or Repair button says twice what the button says.
                    if !(sentence.key == .appFixRepair && action == .repair) {
                        line(sentence, .primary)
                    }
                    if let action {
                        button(action)
                            .padding(.top, WindowSpacing.compact)
                    }
                }
            }
            Spacer(minLength: .zero)
        }
        .padding(.horizontal, WindowSpacing.card)
        .padding(.vertical, WindowSpacing.row)
        // One stop for VoiceOver per check (title, detail and fix read together) instead of three; the fix's button is an action of it.
        .accessibilityElement(children: .combine)
        .accessibilityValue(l10n.string(statusKey))
        .modifier(FixActionForVoiceOver(title: check.fix.flatMap { SetupFixAction(fix: $0, firstRun: firstRun) }.map(title(of:)), act: {
            if let action = check.fix.flatMap({ SetupFixAction(fix: $0, firstRun: firstRun) }) { perform(action) }
        }))
    }

    private func title(of action: SetupFixAction) -> String {
        switch action {
        case .repair: l10n.string(.appInstallOrRepair)
        case .extensionSettings: l10n.string(.appExtensionSettings)
        case .page(let tab): l10n.string(tab.titleKey)
        case .diagnosedConfig: l10n.string(SetupTab.config.titleKey)
        case .revealOtherCopies: l10n.string(.actionReveal)
        }
    }

    private func button(_ action: SetupFixAction) -> some View {
        let title = title(of: action)
        let symbol = switch action {
        case .repair: "wrench.and.screwdriver"
        case .extensionSettings: "gearshape"
        case .page, .diagnosedConfig: "arrow.forward.circle"
        case .revealOtherCopies: "magnifyingglass"
        }
        return Button { perform(action) } label: { Label(title, systemImage: symbol) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(busy && action == .repair)
    }

    /// The fixes of the doctor are written for a terminal ("Run `rh setup`"); in the window the same thing is a button, and the person has no command to run.
    private func inTheWindow(_ fix: LocalizedMessage) -> LocalizedMessage {
        switch fix.key {
        case .doctorFixRunSetup, .doctorFixExtensionInstall: firstRun ? .appFixSetUp : .appFixRepair
        case .doctorFixExtensionClean: firstRun ? .appFixSetUp : .appFixExtensionClean
        case .doctorFixExtensionEnable: .appFixExtensionEnable
        // A setting the window has a control for is changed there, and the button under the sentence goes to it.
        case .doctorFixTerminal: .appFixTerminalWindow
        case .doctorFixEditor: .appFixEditorWindow
        case .doctorFixTerminalFallback, .doctorFixEditorFallback: .appFixFallbackWindow
        case .doctorFixAgentsAdd: .appFixAgentsAddWindow
        case .doctorFixAgentRemove: .appFixAgentRemoveWindow
        case .doctorFixAgentLauncher: .appFixAgentLauncherWindow
        case .doctorFixConfigErrors: .appFixConfigErrorsWindow
        case .doctorFixConfigWarnings: .appFixConfigWarningsWindow
        default: fix
        }
    }

    /// One line of what the doctor says, in the system language, as long as it needs to be. A path or a command in a right-to-left
    /// sentence stays in one piece, and the text stays selectable (a fix is a command a person copies).
    private func line(_ message: LocalizedMessage, _ style: HierarchicalShapeStyle) -> some View {
        Text(DoctorText.styled(l10n.render(message, isolatingValues: true), home: home))
            .font(.callout)
            .foregroundStyle(style)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var statusKey: LocalizationKey {
        switch check.status {
        case .ok: .appStatusOK
        case .warn: .appStatusWarning
        case .fail: .appStatusProblem
        case .needsUser: .appStatusNeedsYou
        }
    }

    private var symbol: String {
        switch check.status {
        case .ok: "checkmark.circle.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .fail: "xmark.octagon.fill"
        case .needsUser: "hand.raised.fill"
        }
    }

    private var color: Color {
        switch check.status {
        case .ok: WindowPalette.success
        case .warn: WindowPalette.warning
        case .fail: WindowPalette.danger
        case .needsUser: WindowPalette.needsAction
        }
    }
}

/// The button under a check's fix, as a named action of the row for VoiceOver.
private struct FixActionForVoiceOver: ViewModifier {
    let title: String?
    let act: () -> Void

    func body(content: Content) -> some View {
        if let title { content.accessibilityAction(named: Text(title), act) } else { content }
    }
}

/// A button of a row that is its symbol alone: what it does is its tooltip, and what VoiceOver calls it.
