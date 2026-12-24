import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The Finder menu as it is, line by line, made by the code the extension runs. Every line can be dragged, taken out and put back here; a line that is a submenu with settings of
/// its own opens them as a page, the way the submenu opens in Finder (`MenuSubpage`).
struct MenuPage: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        switch model.openDetailPage {
        case .template(let id)?: TemplatePage(model: model, id: id)
        case .app(let id)?: AppPage(model: model, id: id)
        case .menu(let page)?: subpage(page)
        default: list
        }
    }

    @ViewBuilder private func subpage(_ page: MenuSubpage) -> some View {
        switch page {
        case .openWith:
            if let state = model.openWith { OpenWithPanel(model: model, state: state) }
        case .newFile:
            if let state = model.newFile { NewFilePanel(model: model, state: state) }
        case .copyPath:
            if let state = model.copyPath { CopyPathPanel(model: model, state: state) }
        case .quickActions:
            if let state = model.quickActions { QuickActionsPanel(model: model, state: state) }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.section) {
            VStack(alignment: .leading, spacing: WindowSpacing.group) {
                if model.menuEditor != nil {
                    Text(l10n.string(.appMenuEditCaption))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.canPreviewMenuSamples { MenuSamplePicker(model: model) }
                menuContent
            }
            if model.configIsThere, let key = model.panelKey { ActionPanelRow(key: key, asks: model.panelAsks) }
            if let actions = model.quickActions {
                QuickActionsRow(model: model, state: actions)
            }
        }
    }

    @ViewBuilder private var menuContent: some View {
        if model.snapshot == nil {
            ProgressRow(message: .appChecking)
        } else if let editor = model.menuEditor {
            MenuEditorView(model: model, editor: editor)
        } else if model.menuNodes.isEmpty {
            emptyMenu
        } else {
            // A config that cannot be edited here still makes a menu: its lines, with nothing to change them by.
            VStack(spacing: .zero) {
                ForEach(Array(model.menuNodes.enumerated()), id: \.offset) { _, node in
                    if node.kind == .separator {
                        MenuSeparatorLine().frame(height: editorLineHeight)
                    } else {
                        MenuNodeLine(model: model, node: node)
                    }
                }
            }
            .padding(.horizontal, WindowSpacing.card)
            .panel()
        }
    }

    @ViewBuilder private var emptyMenu: some View {
        if !model.configIsThere || model.snapshot?.configHasErrors == true {
            VStack(alignment: .leading, spacing: WindowSpacing.row) {
                Text(l10n.string(emptyMenuMessage))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                if model.snapshot?.configHasErrors == true {
                    Button(l10n.string(SetupTab.config.titleKey)) { Task { await model.showConfigProblem() } }
                        .buttonStyle(.bordered)
                } else if !model.configIsThere {
                    Button(l10n.string(SetupTab.overview.titleKey)) { model.select(.overview) }
                        .buttonStyle(.bordered)
                }
            }
        } else {
            EmptyList { Text(l10n.string(.appMenuEmpty)) }
        }
    }

    private var emptyMenuMessage: LocalizationKey {
        if model.snapshot?.configHasErrors == true && !model.canPreviewMenuSamples { return .appMenuConfigError }
        return model.configIsThere ? .appMenuEmpty : .appMenuNeedsSetup
    }
}

/// The key that opens the action panel (ADR 0045), which finds the same actions by name. macOS keeps the key, so it is changed in System Settings.
private struct ActionPanelRow: View {
    let key: String
    /// Whether an agent can be asked in it.
    let asks: Bool
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(spacing: WindowSpacing.row) {
                SectionSymbol(symbol: "magnifyingglass", size: 18)
                Text(l10n.string(.appCheckPanel))
                    .font(.body)
                Spacer(minLength: WindowSpacing.related)
                Text(key)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, WindowSpacing.card)
            .frame(minHeight: 40)
            .panel()
            .accessibilityElement(children: .combine)
            Text(l10n.render(.appPanelCaption(key)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if asks {
                Text(l10n.string(.appPanelAskCaption))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The way to the Quick Actions, which are the same actions in a menu of Finder's own.
private struct QuickActionsRow: View {
    let model: SetupModel
    let state: QuickActionsState
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            PlainButton(action: { model.openMenuPage(.quickActions) }) {
                HStack(spacing: WindowSpacing.row) {
                    SectionSymbol(symbol: "bolt", size: 18)
                    Text(l10n.string(.appQuickActionsHeading))
                        .font(.body)
                    Spacer(minLength: WindowSpacing.related)
                    SubmenuIcons(model: model, icons: state.rows.compactMap(\.icon))
                    OpenChevron()
                }
                .padding(.horizontal, WindowSpacing.card)
                .frame(minHeight: 40)
            }
            .panel()
            .accessibilityLabel(l10n.string(.appQuickActionsHeading))
            Text(l10n.string(.appQuickActionsCaption))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The button at the end of a line whose other parts do something else (the line is dragged, and a click selects it). It takes the click over the height of the line and
/// up to the line's edge: with the 24 points of the chevron alone, a click right beside it only selected the line.
struct RowEndButton<Label: View>: View {
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        PlainButton(action: action) {
            label()
                .frame(height: height)
                .padding(.trailing, WindowSpacing.card)
        }
        // The line has this distance at its end already; the button lies over it, so the chevron stays where it is.
        .padding(.trailing, -WindowSpacing.card)
    }
}

/// The chevron at the end of a line that opens a page.
struct OpenChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.callout.weight(.semibold))
            .foregroundStyle(.tertiary)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

/// What a closed submenu holds, as its first few different icons.
struct SubmenuIcons: View {
    let model: SetupModel
    let icons: [Icon]

    private static let most = 5

    private var shown: [Icon] {
        var seen: [Icon] = []
        for icon in icons where !seen.contains(icon) { seen.append(icon) }
        return Array(seen.prefix(Self.most))
    }

    var body: some View {
        HStack(spacing: WindowSpacing.small) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, icon in
                RowIcon(image: model.listImage(for: icon))
                    .frame(width: 16, height: 16)
            }
        }
        .opacity(0.8)
        .accessibilityHidden(true)
    }
}

private struct MenuSamplePicker: View {
    @Bindable var model: SetupModel
    @Environment(\.localizer) private var l10n
    @Environment(\.colorScheme) private var scheme

    private func title(_ sample: MenuPreviewSample) -> String {
        switch sample {
        case .folder: l10n.string(.appMenuSampleFolder)
        case .oneFile: l10n.string(.appMenuSampleOneFile)
        case .twoFiles: l10n.string(.appMenuSampleTwoFiles)
        }
    }

    private var picker: some View {
        Picker(l10n.string(.appMenuSampleLabel), selection: $model.menuSample) {
            ForEach(MenuPreviewSample.allCases, id: \.self) { sample in Text(verbatim: title(sample)).tag(sample) }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: WindowSpacing.group) {
                Text(l10n.string(.appMenuSampleLabel))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                #if STANDINS
                picturedSegments
                #else
                picker.pickerStyle(.segmented).labelsHidden()
                #endif
            }
            .fixedSize()
            #if STANDINS
            LabeledContent(l10n.string(.appMenuSampleLabel)) {
                ChoiceMenu(shown: title(model.menuSample), font: .body, accessibilityLabel: l10n.string(.appMenuSampleLabel)) { EmptyView() }
            }
            #else
            picker.pickerStyle(.menu)
            #endif
        }
    }

    #if STANDINS
    // ImageRenderer cannot draw the native segmented picker. Its three segments are as wide as the longest label.
    private var picturedSegments: some View {
        HStack(spacing: .zero) {
            ForEach(MenuPreviewSample.allCases, id: \.self) { sample in
                ZStack {
                    ForEach(MenuPreviewSample.allCases, id: \.self) { item in Text(verbatim: title(item)).hidden() }
                    Text(verbatim: title(sample))
                }
                .font(.body)
                .padding(.horizontal, WindowSpacing.group)
                .frame(height: 23)
                .background {
                    if model.menuSample == sample {
                        Capsule().fill(scheme == .dark ? WindowPalette.darkSelection : WindowPalette.lightSelection)
                            .shadow(color: WindowPalette.shadow.opacity(0.15), radius: 1.5, y: 0.5)
                    }
                }
            }
        }
        .padding(WindowSpacing.segmentEdge)
        .background(Color.primary.opacity(0.08), in: Capsule())
    }
    #endif
}
