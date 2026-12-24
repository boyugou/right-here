import RightHereCore
import RightHereKit
import SwiftUI

enum PanelLayout {
    static let width: CGFloat = 520
    static let cornerRadius: CGFloat = 16
    static let searchHeight: CGFloat = 52
    static let footerHeight: CGFloat = 36
    static let rowHeight: CGFloat = 32
    static let iconSide: CGFloat = 18
    /// What is seen without scrolling. A menu with fewer actions makes a lower panel; the panel keeps its height while somebody types.
    static let visibleRows = 9
    static let fewestRows = 4
    /// Room for an agent and the reason of a refusal below a request of `searchLines` lines.
    static let fewestRowsToAsk = 5
    /// The field grows with a request, so that it is read before it is sent. The list gives the room.
    static let searchLines = 4
}

/// The panel: what is typed, the actions that fit, and what they are for.
struct PanelView: View {
    @Bindable var model: PanelModel
    let icon: (Icon?) -> NSImage?
    let localizer: Localizer
    /// The picture of a file or a folder.
    var fileIcon: (URL) -> NSImage = { NSWorkspace.shared.icon(forFile: $0.path) }
    var home = FileManager.default.homeDirectoryForCurrentUser.path
    var openSettings: () -> Void = {}
    /// Finder answers at once, except when macOS asks the person first: only then is there something to say about the wait.
    @State var isSlow = false

    var body: some View {
        VStack(spacing: 0) {
            if hasList {
                searchField
                Divider()
                // With a refusal the list ends after its last row, and the reason follows. Where a long request leaves too little room, the list gives way.
                content
                    .frame(maxHeight: model.refusal == nil ? .infinity : CGFloat(model.rows.count) * PanelLayout.rowHeight + 2 * WindowSpacing.small)
                    .layoutPriority(1)
                if let refusal = model.refusal {
                    refusalNote(refusal)
                    Spacer(minLength: 0)
                }
                Divider()
                footer
            } else {
                content
            }
        }
        .frame(width: PanelLayout.width, height: PanelLayout.searchHeight + contentHeight + PanelLayout.footerHeight + 2 * WindowSpacing.hairline)
        .environment(\.layoutDirection, localizer.isRightToLeft ? .rightToLeft : .leftToRight)
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            isSlow = true
        }
    }

    /// Where there is no list, there is nothing to search and nothing that it is for.
    private var hasList: Bool {
        switch model.target {
        case .asking, .here: true
        case .nothing, .notAllowed, .failed: false
        }
    }

    private var contentHeight: CGFloat {
        CGFloat(min(max(model.longestList, model.onlyAsks ? PanelLayout.fewestRowsToAsk : PanelLayout.fewestRows), PanelLayout.visibleRows)) * PanelLayout.rowHeight + 2 * WindowSpacing.small
    }

    // MARK: What is typed

    private var searchField: some View {
        HStack(alignment: .firstTextBaseline, spacing: WindowSpacing.row) {
            Image(systemName: model.onlyAsks ? "ellipsis.bubble" : "magnifyingglass")
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            #if STANDINS
            Text(model.query.isEmpty ? placeholder : model.query)
                .foregroundStyle(model.query.isEmpty ? .tertiary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            #else
            TextField(placeholder, text: $model.query, axis: .vertical)
                .textFieldStyle(.plain)
            #endif
        }
        .font(.title2)
        .lineLimit(1...PanelLayout.searchLines)
        .padding(.horizontal, WindowSpacing.content)
        .padding(.vertical, WindowSpacing.card)
        .frame(minHeight: PanelLayout.searchHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Names the first agent, since nothing else says that a sentence can be typed here.
    private var placeholder: String {
        if model.onlyAsks { return localizer.string(.panelRequest) }
        return model.agents.first.map { localizer.render(.panelSearchOrAsk($0.name), isolatingValues: true) } ?? localizer.string(.panelSearch)
    }

    // MARK: The actions

    @ViewBuilder private var content: some View {
        switch model.target {
        case .notAllowed:
            message(symbol: "lock", title: localizer.string(.alertPermissionTitle), text: localizer.render(.alertPermissionMessage(AppIdentity.productName, Self.finderName))) {
                Button(localizer.string(.alertOpenSettings), action: openSettings)
                    .buttonStyle(.borderedProminent)
            }
        case .nothing:
            message(symbol: "folder", title: localizer.string(.panelNoFolder), text: localizer.string(.panelNoFolderFix))
        case .failed(let reason):
            message(symbol: "exclamationmark.triangle", title: localizer.string(.panelNoAnswer), text: reason)
        case .asking, .here:
            if model.rows.isEmpty {
                message(symbol: "magnifyingglass", title: localizer.string(.panelNoMatch))
            } else {
                list
            }
        }
    }

    /// Below the agents: what happens on Return.
    private var requestNote: some View {
        Text(localizer.string(.panelAskNote))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, WindowSpacing.row)
            .padding(.top, WindowSpacing.small)
    }

    /// Why Return did not ask the agent. Below the list and not in it: a request of some lines leaves the list so little room that this was out of sight.
    private func refusalNote(_ refusal: String) -> some View {
        Label {
            Text(refusal)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, WindowSpacing.content)
        .padding(.vertical, WindowSpacing.small)
        .onChange(of: refusal, initial: true) { _, refusal in
            AccessibilityNotification.Announcement(refusal).post()
        }
    }

    @ViewBuilder private var list: some View {
        #if PREVIEW
        // It gives way to a long request, as the scroll view does.
        rows(Array(model.rows.prefix(PanelLayout.visibleRows)))
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
        #else
        ScrollViewReader { scroll in
            ScrollView { rows(model.rows) }
                .onChange(of: model.selected) { _, selected in
                    guard let selected else { return }
                    scroll.scrollTo(selected)
                    if let row = model.rows.first(where: { $0.id == selected }) { AccessibilityNotification.Announcement(row.title).post() }
                }
        }
        #endif
    }

    private func rows(_ rows: [ActionSearch.Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                PanelRow(row: row, icon: icon(row.icon), isSelected: row.id == model.selected) { model.choose(row.id) }
                    .id(row.id)
            }
            if model.isRequest, model.refusal == nil { requestNote }
        }
        .padding(WindowSpacing.small)
    }

    private func message(symbol: String, title: String, text: String? = nil, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        VStack(spacing: WindowSpacing.related) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            if let text {
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            action()
                .padding(.top, WindowSpacing.compact)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, WindowSpacing.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: What it is for

    private var footer: some View {
        HStack(spacing: WindowSpacing.small) {
            if case .here(let context) = model.target, let first = context.pathTargets.first, let name = model.targetName {
                Image(nsImage: fileIcon(first))
                    .resizable()
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
                Text(name)
                    .fontWeight(.medium)
                    .layoutPriority(1)
                Text(PathDisplay.folder(first.deletingLastPathComponent().path, home: home))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
            } else if model.target == .asking, isSlow {
                Spinner()
                Text(localizer.string(.panelAsking))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, WindowSpacing.content)
        .frame(height: PanelLayout.footerHeight)
        .accessibilityElement(children: .combine)
    }

    /// Finder as this Mac calls it.
    private static var finderName: String { FileManager.default.displayName(atPath: "/System/Library/CoreServices/Finder.app") }
}

private struct PanelRow: View {
    let row: ActionSearch.Row
    let icon: NSImage?
    let isSelected: Bool
    let choose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: WindowSpacing.row) {
                Group {
                    if let icon { Image(nsImage: icon) } else { Color.clear }
                }
                .frame(width: PanelLayout.iconSide, height: PanelLayout.iconSide)
                Text(row.title)
                    .layoutPriority(1)
                Spacer(minLength: WindowSpacing.group)
                Text(row.path.joined(separator: " › "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Image(systemName: "return")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .padding(.horizontal, WindowSpacing.row)
            .frame(height: PanelLayout.rowHeight)
            .background(fill, in: RoundedRectangle(cornerRadius: WindowRadius.selection))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(([row.title] + row.path).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        // Not the accent color: a person can choose one (yellow) on which neither white nor the colors of an icon can be made out.
        Color.primary.opacity(isSelected ? 0.11 : isHovered ? 0.05 : 0)
    }
}
