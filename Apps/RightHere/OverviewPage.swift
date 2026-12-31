import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// How the setup stands, and the first steps while the Finder extension is off.
struct OverviewPage: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    private static let resultID = "setup-result"
    private static let nextActionID = "setup-next"

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: WindowSpacing.section) {
                if model.locationProblem != nil {
                    LocationCard()
                }
                if model.updates.state != .idle {
                    UpdateCard(model: model)
                }
                if model.needsFirstRunChoice {
                    // A Set Up that did not come out leaves no config, so the chooser stays: what went wrong is said above it, where the person is
                    // looking, and not only in the footnote of the sidebar. A refusal that started nothing has no report, only the notice.
                    if let report = model.setupReport {
                        SetupDonePanel(report: report, home: model.homePath, extensionIsOn: !model.summary.extensionNeedsSetup)
                            .id(Self.resultID)
                    } else if let notice = model.notice, notice.isProblem {
                        NoticeLine(notice: notice, font: .callout)
                            .id(Self.resultID)
                    }
                    // No config file yet: what is installed, to choose from, before anything is written.
                    FirstRunChooser(model: model)
                } else {
                    if model.proposalsWaiting > 0 {
                        ProposalsNotice(model: model)
                    }
                    if let report = model.setupReport, !report.ok {
                        SetupDonePanel(report: report, home: model.homePath, extensionIsOn: !model.summary.extensionNeedsSetup)
                            .id(Self.resultID)
                    }

                    if model.summary.extensionNeedsSetup {
                        FirstRunCard(model: model)
                            .id(Self.nextActionID)
                    } else {
                        StatusCard(model: model)
                            .id(Self.nextActionID)
                    }

                    if let report = model.setupReport, report.ok {
                        SetupReportDisclosure(report: report, home: model.homePath, extensionIsOn: !model.summary.extensionNeedsSetup)
                            .id(Self.resultID)
                    }

                    // The lines between the rows start where their names do, past the tiles.
                    RowGroup(inset: 14 + SettingRow<EmptyView, EmptyView>.tileSize + 12) {
                        DefaultAppRow(model: model, role: .terminal)
                        if let general = model.general, general.placements.count > 1 {
                            PlacementRow(model: model, general: general)
                        }
                        DefaultAppRow(model: model, role: .editor)
                        if model.general != nil { LanguageRow(model: model) }
                        if model.general != nil, let checks = model.snapshot?.checksForUpdates { UpdateRow(model: model, isOn: checks) }
                    }
                    if model.asksAboutUpdates { UpdateQuestion(model: model) }
                }
            }
            // The button that was pressed may be far down the page; the answer is at the top.
            .onChange(of: model.setupAttempt) {
                proxy.scrollTo(model.setupReport?.ok == true ? Self.nextActionID : Self.resultID, anchor: .top)
            }
        }
    }
}

/// The status once the Finder extension is on: a line that says whether anything needs the person, and which checks.
struct StatusCard: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        let state = model.summary.state
        HStack(alignment: .top, spacing: WindowSpacing.content) {
            symbol(state)
            VStack(alignment: .leading, spacing: WindowSpacing.small) {
                Text(l10n.string(statusTitle(state)))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if state == .allSet {
                    ForEach(model.firstFinderHints, id: \.key) { hint in
                        Text(l10n.render(hint, isolatingValues: true))
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    if model.menuEditor?.isExact == true {
                        Button(l10n.string(.appMenuEdit)) { model.select(.menu) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .padding(.top, WindowSpacing.compact)
                    }
                } else if state == .needsAttention {
                    Text(l10n.list(model.summary.openTitles(in: l10n)))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(l10n.string(.appOpenChecksHint))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: WindowSpacing.related) {
                        if model.repairIsWanted {
                            Button(l10n.string(.appInstallOrRepair)) { Task { await model.repair() } }
                                .buttonStyle(.borderedProminent)
                                .keyboardShortcut(.defaultAction)
                                .disabled(model.isWorking || !model.canSetUp)
                        }
                        Button(l10n.string(.appShowChecks)) { model.select(.checks) }
                            .buttonStyle(.bordered)
                    }
                    .controlSize(.small)
                    .padding(.top, WindowSpacing.compact)
                }
            }
            Spacer(minLength: .zero)
        }
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    @ViewBuilder private func symbol(_ state: SetupSummary.State) -> some View {
        switch state {
        case .checking:
            Spinner()
                .frame(width: 40, height: 40)
        case .allSet:
            Image(systemName: "checkmark.seal.fill")
                .font(.title)
                .foregroundStyle(WindowPalette.success)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        case .needsAttention:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title)
                .foregroundStyle(WindowPalette.warning)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        }
    }
}

private struct SetupReportDisclosure: View {
    let report: SetupReport
    let home: String
    let extensionIsOn: Bool
    @State private var expanded: Bool
    @Environment(\.localizer) private var l10n

    init(report: SetupReport, home: String, extensionIsOn: Bool) {
        self.report = report
        self.home = home
        self.extensionIsOn = extensionIsOn
        _expanded = State(initialValue: report.hasNews)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            SetupDonePanel(report: report, home: home, extensionIsOn: extensionIsOn, showTitle: false)
        } label: {
            Text(l10n.string(.appSetupDoneTitle))
                .font(.callout.weight(.medium))
        }
        .onChange(of: report) { expanded = report.hasNews }
    }
}

/// The remaining Finder step, with one action that addresses the extension's actual check.
struct FirstRunCard: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.content) {
            let check = model.check(.finderExtension)
            let action = check?.fix.flatMap { SetupFixAction(fix: $0, firstRun: false) }
            Text(l10n.string(action == .extensionSettings ? .appStepTwoTitle : .appCheckExtension))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if action == .extensionSettings {
                Text(l10n.render(.appStepTwoBody(AppIdentity.productName), isolatingValues: true))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let detail = check?.detail {
                Text(DoctorText.styled(l10n.render(detail, isolatingValues: true), home: model.homePath))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if action == .extensionSettings {
                Button(l10n.string(.appExtensionSettings)) { model.showExtensionSettings() }
                    .buttonStyle(.borderedProminent)
            } else if action == .repair {
                Button(l10n.string(.appInstallOrRepair)) { Task { await model.repair() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking || !model.canSetUp)
            } else {
                Button(l10n.string(.appShowChecks)) { model.select(.checks) }
                    .buttonStyle(.borderedProminent)
            }
            Divider()
            VStack(alignment: .leading, spacing: WindowSpacing.small) {
                Text(l10n.string(.appStepThreeTitle)).font(.callout.weight(.medium))
                Text(l10n.string(.appStepThreeBody))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if action == .extensionSettings || action == .repair {
                    Button(l10n.string(.appShowChecks)) { model.select(.checks) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            DisclosureGroup {
                Text(l10n.string(.appQuickActionsBody))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, WindowSpacing.small)
            } label: {
                Text(l10n.string(.appQuickActionsTitle))
                    .font(.callout.weight(.medium))
            }
        }
        .padding(WindowSpacing.editor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .callout(.accentColor)
    }
}
