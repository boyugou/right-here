import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The menu Finder shows for the selected example, built by the code the extension runs: the lines it would show, with the submenus that open
/// in place. With Edit, the lines become rows that can be dragged, removed and added to (`MenuEditorView`).
struct MenuPage: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    private var previewingMenuEdit: Bool {
        !model.isEditingMenu && model.configEdit?.tab == .menu && model.configEdit?.key == MenuEditorState.key
    }

    var body: some View {
        if case .template(let open)? = model.openDetailPage {
            TemplatePage(model: model, id: open)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.section) {
            HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.group) {
                VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                    if previewingMenuEdit {
                        Text(l10n.string(.appMenuChangeInFinder))
                    } else {
                        Text(l10n.string(model.isEditingMenu ? .appMenuEditCaption : .appMenuCaption))
                        if !model.isEditingMenu, model.menuEditor != nil { Text(l10n.string(.appMenuEditHint)) }
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: .zero)
                if model.menuEditor != nil {
                    // The preview above looks like a picture of a menu; the button that makes it rows to change has to read as one.
                    Button {
                        model.setEditingMenu(!model.isEditingMenu)
                    } label: {
                        Label(l10n.string(model.isEditingMenu ? .appMenuEditDone : .appMenuEdit), systemImage: model.isEditingMenu ? "checkmark" : "slider.horizontal.3")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isWorking)
                }
            }

            VStack(alignment: .leading, spacing: WindowSpacing.related) {
                if !model.isEditingMenu {
                    ConfigEditBanner(model: model, tab: .menu, concerning: { $0 == MenuEditorState.key })
                }
                if model.canPreviewMenuSamples { MenuSamplePicker(model: model) }
                menuContent
            }
            if let state = model.newFile { NewFilePanel(model: model, state: state) }
            if let state = model.copyPath { CopyPathPanel(model: model, state: state) }
            if let state = model.quickActions { QuickActionsPanel(model: model, state: state) }
        }
    }

    @ViewBuilder private var menuContent: some View {
        if model.snapshot == nil {
            ProgressRow(message: .appChecking)
        } else if model.isEditingMenu, let editor = model.menuEditor {
            MenuEditorView(model: model, editor: editor)
        } else if model.menuRows.isEmpty {
            emptyMenu
        } else {
            // A picture of the menu as Finder shows it, as wide as its lines, so that it does not read as one more list of settings. A line
            // longer than the page (a title of the person's own) cuts it at the page's width instead of widening the page.
            let menu = VStack(spacing: .zero) {
                ForEach(model.menuRows) { row in
                    MenuLine(row: row, image: model.image(for: row.icon)) {
                        model.toggleSubmenu(row.id)
                    }
                }
            }
            .padding(.vertical, WindowSpacing.small)
            .frame(minWidth: 280)
            // On a stage of the group's colour across the page, the menu in its middle: a menu on the bare page, at its leading edge, floated
            // there with the right half of the page empty (a design review of 0.3.21).
            ViewThatFits(in: .horizontal) {
                menu.fixedSize(horizontal: true, vertical: false)
                menu
            }
            .background(MenuCard())
            .padding(WindowSpacing.section)
            .frame(maxWidth: .infinity)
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

/// The ground of the menu's picture: a menu's light sheet with a hairline edge and a soft shadow, as macOS draws a context menu.
struct MenuCard: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WindowRadius.menu, style: .continuous)
        shape
            .fill(scheme == .dark ? WindowPalette.darkMenu : WindowPalette.lightMenu)
            .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.16 : 0.1), lineWidth: 0.5))
            .shadow(color: WindowPalette.shadow.opacity(scheme == .dark ? 0.45 : 0.14), radius: 12, y: 5)
    }
}

/// One line of the Finder menu preview: what Finder's menu line looks like, and nothing that acts. A submenu opens and closes in
/// place; an entry does nothing when it is clicked.
struct MenuLine: View {
    let row: MenuPreviewRow
    let image: NSImage?
    let toggle: () -> Void
    @Environment(\.localizer) private var l10n
    @State private var hovering = false

    var body: some View {
        switch row.kind {
        case .separator:
            Divider()
                .padding(.horizontal, WindowSpacing.group)
                .padding(.vertical, WindowSpacing.small)
                .accessibilityHidden(true)
        case .submenu where row.hasChildren:
            Button(action: toggle) { line }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: WindowRadius.hover).fill(Color.primary.opacity(hovering ? 0.07 : 0)))
                .onHover { hovering = $0 }
                .accessibilityValue(l10n.string(row.isExpanded ? .appMenuSubmenuExpanded : .appMenuSubmenuCollapsed))
        case .action, .submenu:
            line.accessibilityElement(children: .combine)
        }
    }

    private var line: some View {
        HStack(spacing: WindowSpacing.related) {
            icon
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(row.title)
                .font(.body)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: WindowSpacing.section)
            if row.hasChildren {
                // Not a rotated chevron: the forward one is drawn mirrored in a right-to-left language, the down one is not.
                Image(systemName: row.isExpanded ? "chevron.down" : "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, WindowSpacing.group + CGFloat(row.level) * WindowSpacing.panel)
        .padding(.trailing, WindowSpacing.group)
        .frame(height: 24)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var icon: some View {
        if let image {
            Image(nsImage: image)
                .renderingMode(image.isTemplate ? .template : .original)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.primary)
        }
    }
}
