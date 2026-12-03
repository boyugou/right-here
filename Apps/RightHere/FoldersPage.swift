import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The folders Right Here remembers: the pinned ones and the recent ones, kept on this Mac and readable only by its user.
struct FoldersPage: View {
    @Bindable var model: SetupModel
    @FocusState private var searchFocused: Bool
    @State private var searchSelection: TextSelection?
    @Environment(\.localizer) private var l10n

    private var query: FolderSearch { FolderSearch(model.folderQuery, locale: l10n.locale) }
    private var pins: [String] { query.filter(model.folders.pins, home: model.homePath) }
    private var recents: [String] { query.filter(model.folders.recents, home: model.homePath) }

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.section) {
            Text(l10n.string(.appFoldersNote))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.snapshot == nil {
                ProgressRow(message: .appChecking)
            } else if let problem = model.folders.problem {
                VStack(alignment: .leading, spacing: WindowSpacing.group) {
                    Label(l10n.string(.appFoldersLoadFailed), systemImage: "exclamationmark.triangle")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text(l10n.render(problem, isolatingValues: true))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    HStack {
                        Button(l10n.string(.actionReveal)) { Task { await model.revealSavedFolders() } }
                        Button(l10n.string(.appRefresh)) { Task { await model.retryFolders() } }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isWorking || model.isRefreshing)
                }
                .padding(WindowSpacing.editor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel()
            } else {
                if model.showsFolderSearch {
                    HStack(spacing: WindowSpacing.group) {
                        searchField
                        pinButton
                    }
                }
                if !query.isEmpty && pins.isEmpty && recents.isEmpty {
                    VStack(alignment: .leading, spacing: WindowSpacing.related) {
                        Text(l10n.string(.appNoMatchingFolders))
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text(l10n.string(.appFindFoldersHint))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button(l10n.string(.appClearSearch), action: clearSearch)
                            .buttonStyle(.bordered)
                    }
                    .padding(WindowSpacing.editor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel()
                } else {
                    if query.isEmpty || !pins.isEmpty { pinned }
                    if query.isEmpty || !recents.isEmpty { recent }
                }
            }
        }
    }

    @ViewBuilder private var searchField: some View {
        #if STANDINS
        HStack(spacing: WindowSpacing.small) {
            Image(systemName: "magnifyingglass")
            Text(verbatim: model.folderQuery.isEmpty ? l10n.string(.appFindFolders) : model.folderQuery)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        .padding(.horizontal, WindowSpacing.related)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: WindowRadius.control))
        #else
        TextField(l10n.string(.appFindFolders), text: $model.folderQuery, selection: $searchSelection)
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .help(l10n.string(.appFindFoldersHint))
            .onExitCommand {
                if model.folderQuery.isEmpty { searchFocused = false }
                else { clearSearch() }
            }
            .task(id: model.folderSearchRequest) {
                guard model.folderSearchRequest > 0 else { return }
                await Task.yield()
                guard !Task.isCancelled, model.canFindFolders else { return }
                searchFocused = true
                searchSelection = TextSelection(range: model.folderQuery.startIndex..<model.folderQuery.endIndex)
            }
        #endif
    }

    private func clearSearch() {
        searchSelection = nil
        model.folderQuery = ""
        searchFocused = true
    }

    private var pinButton: some View {
        Button(l10n.string(.appPinChoose)) { Task { await model.choosePinnedFolder() } }
            .buttonStyle(.bordered)
            .fixedSize()
            .disabled(model.isWorking || model.isRefreshing)
    }

    private var pinned: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(alignment: .center, spacing: WindowSpacing.group) {
                Text(l10n.string(.appPinnedFolders))
                    .font(.headline)
                Spacer(minLength: WindowSpacing.related)
                if !model.showsFolderSearch { pinButton }
            }
            if pins.isEmpty {
                EmptyList { Prose(key: .appNoPinned, home: model.homePath) }
            } else {
                RowGroup {
                    ForEach(pins, id: \.self) { path in
                        folderLine(path, icon: "pin.fill") {
                            RowIconButton(symbol: "pin.slash", help: l10n.string(.appUnpin),
                                          accessibilityLabel: l10n.render(.appUnpinFolder(PathDisplay.folder(path, home: model.homePath)), isolatingValues: true)) {
                                Task { await model.unpin(path) }
                            }
                            .disabled(model.isWorking || model.isRefreshing)
                        }
                    }
                }
            }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(alignment: .center, spacing: WindowSpacing.group) {
                Text(l10n.string(.appRecentFolders))
                    .font(.headline)
                Spacer(minLength: WindowSpacing.related)
                if !model.folders.recents.isEmpty && query.isEmpty {
                    Button(l10n.string(.appClearRecents)) { Task { await model.clearRecents() } }
                        .buttonStyle(.bordered)
                        .disabled(model.isWorking || model.isRefreshing)
                }
            }
            if recents.isEmpty {
                EmptyList { Text(l10n.string(.appNoRecents)) }
            } else {
                RowGroup {
                    ForEach(recents, id: \.self) { path in
                        folderLine(path, icon: "clock") {
                            if !model.folders.pins.contains(path) {
                                RowIconButton(symbol: "pin", help: l10n.string(.appPin),
                                              accessibilityLabel: l10n.render(.appPinFolder(PathDisplay.folder(path, home: model.homePath)), isolatingValues: true)) {
                                    Task { await model.pin(path) }
                                }
                                .disabled(model.isWorking || model.isRefreshing)
                            }
                        }
                    }
                }
            }
        }
    }

    private func folderLine<Trailing: View>(_ path: String, icon: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: WindowSpacing.row) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                Text(verbatim: (path as NSString).lastPathComponent.withControlCharactersEscaped)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                PathText(path: PathDisplay.folder(path.withControlCharactersEscaped, home: model.homePath.withControlCharactersEscaped))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .accessibilityElement(children: .combine)
            .help(PathDisplay.abbreviatingHome(path.withControlCharactersEscaped, home: model.homePath.withControlCharactersEscaped))
            Spacer(minLength: WindowSpacing.related)
            trailing()
            // Last, so that it stands in one column whatever the button before it says (Pin, Unpin, Remove…).
            RevealButton(path: path)
        }
        .padding(.horizontal, WindowSpacing.group)
        .padding(.vertical, WindowSpacing.related)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
