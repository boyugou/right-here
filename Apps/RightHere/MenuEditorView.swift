import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

// The lines of the Finder menu as they are (ADR 0026), which can be dragged to another place, taken out and added to with a menu of what the menu lacks. Each change is written to
// the config file at once, in the smallest way, and can be undone.

struct MenuEditorView: View {
    let model: SetupModel
    let editor: MenuEditorState
    /// The place (from 0, in the list as it is) a dragged row would go to, while one is over the list.
    @State private var dropTarget: Int?
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.section) {
            lines
            VStack(alignment: .leading, spacing: WindowSpacing.group) {
                outOfMenu
                AddToMenuButton(model: model, editor: editor)
                    .disabled(!editor.isExact)
                    .atTrailingEdge()
            }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.group) {
            if model.menuIsMachineOwn { note(.appMenuMachineNote) }
            if !editor.isExact { note(.appMenuInexactNote) }
            VStack(spacing: .zero) {
                ForEach(Array(editor.rows.enumerated()), id: \.element.id) { index, row in
                    MenuEditorRowView(model: model, row: row, index: index, count: editor.rows.count, dropTarget: $dropTarget)
                }
            }
            .panel()
            .disabled(model.isWorking || !editor.isExact)
        }
    }

    /// What the menu could have and does not: a check puts it in, as a check on a line above takes it out.
    @ViewBuilder private var outOfMenu: some View {
        let hidden = editor.choices.filter { $0.section == .group || $0.section == .reveal }
        if !hidden.isEmpty {
            Text(l10n.string(.appMenuHiddenHeading))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: .zero) {
                ForEach(hidden) { choice in
                    HiddenChoiceRow(model: model, choice: choice)
                }
            }
            .panel()
            .disabled(model.isWorking || !editor.isExact)
        }
    }

    private func note(_ key: LocalizationKey) -> some View {
        Text(l10n.string(key))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One line of the editor: a grip, what the item makes in the menu, and the minus button. Dragging it moves the item; a right click, and VoiceOver's actions, move it up and down.
private struct MenuEditorRowView: View {
    let model: SetupModel
    let row: MenuEditorRow
    let index: Int
    let count: Int
    @Binding var dropTarget: Int?
    @Environment(\.localizer) private var l10n

    private var shown: [MenuNode] { row.nodes.filter { $0.kind != .separator } }
    private var height: CGFloat { editorLineHeight * CGFloat(max(1, shown.count)) }
    private var name: String { shown.map(\.title).joined(separator: ", ") }
    private var label: String { row.isSeparator ? l10n.string(.appMenuSeparator) : (shown.isEmpty ? row.fallbackTitle : name) }

    var body: some View {
        // An item that makes several lines (the agents) has its grip, its check and its link on its first line, where a person looks for them; centred,
        // they stood on its middle line and the lines above and below it looked like items that could not be checked.
        HStack(alignment: .top, spacing: WindowSpacing.row) {
            RowGrip()
                .frame(height: editorLineHeight)
            if !row.isSeparator {
                RowCheck(isOn: true, label: removeText) { Task { await model.removeMenuRow(row.position) } }
                    .frame(height: editorLineHeight)
            }
            content
            Spacer(minLength: WindowSpacing.related)
            if let destination = MenuLineDestination(row: row, model: model) {
                PlainButton(action: { destination.open(model) }) {
                    HStack(spacing: WindowSpacing.small) {
                        SubmenuSummary(model: model, row: row)
                        OpenChevron()
                    }
                }
                .help(destination.title(l10n))
                .frame(height: editorLineHeight)
            }
            if row.isSeparator {
                Button {
                    Task { await model.removeMenuRow(row.position) }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(removeText)
                .accessibilityLabel(removeText)
                .frame(height: editorLineHeight)
            }
        }
        .padding(.horizontal, WindowSpacing.card)
        .frame(height: height)
        .overlay(alignment: .top) { if dropTarget == index { DropLine() } }
        .overlay(alignment: .bottom) { if dropTarget == index + 1, index == count - 1 { DropLine() } }
        .contentShape(Rectangle())
        .reorderable(model: model, token: row.id, scope: "menu", row: row.position, index: index, height: height, dropTarget: $dropTarget,
                     move: { from, destination in await model.moveMenuRows(from: IndexSet(integer: from - 1), to: destination) },
                     moveBy: { offset in await model.moveMenuRow(row.position, by: offset) })
        .contextMenu {
            Button(l10n.string(.appMenuMoveUp)) { Task { await model.moveMenuRow(row.position, by: -1) } }.disabled(index == 0)
            Button(l10n.string(.appMenuMoveDown)) { Task { await model.moveMenuRow(row.position, by: 1) } }.disabled(index == count - 1)
            Divider()
            Button(removeText) { Task { await model.removeMenuRow(row.position) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAction(named: Text(l10n.string(.appMenuMoveUp))) { Task { await model.moveMenuRow(row.position, by: -1) } }
        .accessibilityAction(named: Text(l10n.string(.appMenuMoveDown))) { Task { await model.moveMenuRow(row.position, by: 1) } }
        .accessibilityAction(named: Text(removeText)) { Task { await model.removeMenuRow(row.position) } }
        .modifier(OpenAction(model: model, destination: MenuLineDestination(row: row, model: model)))
    }

    private var removeText: String { l10n.render(.appMenuRemoveItem(label)) }

    @ViewBuilder private var content: some View {
        if row.isSeparator {
            MenuSeparatorLine()
                .frame(height: editorLineHeight)
        } else if shown.isEmpty {
            VStack(alignment: .leading, spacing: WindowSpacing.hairline) {
                Text(verbatim: row.fallbackTitle)
                    .font(.system(.body, design: .monospaced))
                Text(l10n.string(.appMenuNothingHere))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: .zero) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, node in
                    MenuNodeLine(model: model, node: node)
                }
            }
            // The lines of one item on one ground, so that they read as the one item the check and the grip move.
            .padding(.horizontal, shown.count > 1 ? WindowSpacing.related : .zero)
            .background {
                if shown.count > 1 { RoundedRectangle(cornerRadius: WindowRadius.control, style: .continuous).fill(Color.primary.opacity(0.045)) }
            }
            .padding(.leading, shown.count > 1 ? -WindowSpacing.related : .zero)
        }
    }
}

/// A group the menu does not have, as a line with an empty check: checking it puts it at the end of the menu.
private struct HiddenChoiceRow: View {
    let model: SetupModel
    let choice: MenuEditorChoice

    var body: some View {
        HStack(spacing: WindowSpacing.row) {
            // The grip's place, so that the checks and the icons of these lines stand under those of the lines above.
            RowGripSpace()
            AddToListToggle(add: { Task { await model.addMenuItem(choice.entry) } }) {
                HStack(spacing: WindowSpacing.row) {
                    RowIcon(image: model.listImage(for: choice.icon))
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    Text(verbatim: choice.title)
                        .font(.body)
                }
            }
            .accessibilityLabel(choice.title)
        }
        .padding(.horizontal, WindowSpacing.card)
        .frame(height: editorLineHeight)
    }
}

/// The menu of what can be added: the groups of the menu itself, then a submenu for each kind of action, then a separator.
private struct AddToMenuButton: View {
    let model: SetupModel
    let editor: MenuEditorState
    @Environment(\.localizer) private var l10n

    private func choices(_ section: MenuEditorChoice.Section) -> [MenuEditorChoice] { editor.choices.filter { $0.section == section } }

    private func title(of section: MenuEditorChoice.Section) -> String {
        switch section {
        case .copyPath: l10n.string(.groupCopyPath)
        case .presets: l10n.string(.groupPresets)
        case .newFile: l10n.string(.groupNewFile)
        case .openApp: l10n.string(.groupOpenWith)
        case .agents: l10n.string(.groupMoreAgents)
        case .group, .reveal: ""
        }
    }

    var body: some View {
        Menu {
            ForEach(choices(.group) + choices(.reveal)) { choice in entry(choice) }
            Divider()
            Button(l10n.string(.appMenuSeparator)) { Task { await model.addMenuItem("-") } }
            ForEach([MenuEditorChoice.Section.copyPath, .newFile, .presets, .agents, .openApp], id: \.self) { section in
                let items = choices(section)
                if !items.isEmpty {
                    Menu(title(of: section)) {
                        ForEach(items) { choice in entry(choice) }
                    }
                }
            }
        } label: {
            Label(l10n.string(.appMenuAdd), systemImage: "plus")
        }
        .menuStyle(.button)
        .fixedSize()
        .disabled(model.isWorking)
    }

    private func entry(_ choice: MenuEditorChoice) -> some View {
        Button {
            Task { await model.addMenuItem(choice.entry) }
        } label: {
            if let image = model.listImage(for: choice.icon).map(Self.small) {
                Label { Text(choice.title) } icon: { Image(nsImage: image) }
            } else {
                Text(choice.title)
            }
        }
    }

    /// A menu draws an image at its own size, and an app's icon is large.
    private static func small(_ image: NSImage) -> NSImage {
        let drawn = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
        drawn.isTemplate = image.isTemplate
        return drawn
    }
}

/// One entry of the menu: its icon and its title, as Finder writes them.
struct MenuNodeLine: View {
    let model: SetupModel
    let node: MenuNode

    var body: some View {
        HStack(spacing: WindowSpacing.row) {
            RowIcon(image: model.image(for: node.icon))
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text(node.title)
                .font(.body)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: .zero)
        }
        .frame(height: editorLineHeight, alignment: .leading)
    }
}

/// A separator of the menu. Not `Divider`: in a row of a stack it is drawn upright.
struct MenuSeparatorLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.18))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// Where the chevron of a line leads: the page of the submenu's own settings, or the Agents page, which arranges every line that starts an agent.
private enum MenuLineDestination {
    case subpage(MenuSubpage)
    case agents

    @MainActor
    init?(row: MenuEditorRow, model: SetupModel) {
        if let page = MenuSubpage(entry: row.entry), model.hasPage(page) {
            self = .subpage(page)
        } else if ["agents", "agents-more", "presets"].contains(row.entry) {
            self = .agents
        } else {
            return nil
        }
    }

    @MainActor
    func open(_ model: SetupModel) {
        switch self {
        case .subpage(let page): model.openMenuPage(page)
        case .agents: model.select(.agents)
        }
    }

    func title(_ l10n: Localizer) -> String {
        switch self {
        case .subpage(let page): l10n.string(page.titleKey)
        case .agents: l10n.string(.appTabAgents)
        }
    }
}

/// What a submenu holds, said beside its chevron without opening it: the apps of Open With as their icons, the kinds of New File as their extensions.
private struct SubmenuSummary: View {
    let model: SetupModel
    let row: MenuEditorRow

    var body: some View {
        switch row.entry {
        case "open-with":
            SubmenuIcons(model: model, icons: row.nodes.flatMap(\.children).compactMap(\.icon))
        case "new-file":
            if let state = model.newFile {
                Text(verbatim: state.rows.filter(\.shown).map { ".\($0.fileExtension)" }.joined(separator: "  "))
                    .font(WindowType.command)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
            }
        default:
            EmptyView()
        }
    }
}

/// VoiceOver reads a line as one element, so what its chevron opens is an action of it.
private struct OpenAction: ViewModifier {
    let model: SetupModel
    let destination: MenuLineDestination?
    @Environment(\.localizer) private var l10n

    func body(content: Content) -> some View {
        if let destination { content.accessibilityAction(named: Text(destination.title(l10n))) { destination.open(model) } } else { content }
    }
}
