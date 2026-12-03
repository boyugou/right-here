import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The git worktrees Right Here made for agents, in one repository. Only those can be removed here, never forced.
struct WorktreesPage: View {
    let model: SetupModel
    @State private var pending: WorktreeRemovalRequest?
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            Prose(key: .appWorktreesIntro, home: model.homePath)

            repositoryBar

            listing
        }
        .confirmationDialog(l10n.string(.appRemoveWorktreeTitle), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button(l10n.string(.appRemoveWorktreeConfirm), role: .destructive) {
                if let request = pending { Task { await model.remove(request) } }
                pending = nil
            }
            Button(l10n.string(.appCancel), role: .cancel) {
                pending = nil
            }
        } message: {
            if let request = pending {
                Text(verbatim: request.row.removalMessage(in: l10n, home: model.homePath))
            }
        }
        // Files git ignores would go with the folder: a second question names them, and its yes is held to exactly those.
        .confirmationDialog(l10n.string(.appRemoveIgnoredTitle), isPresented: Binding(get: { model.pendingIgnoredRemoval != nil }, set: { if !$0 { model.cancelIgnoredRemoval() } }),
                            titleVisibility: .visible, presenting: model.pendingIgnoredRemoval) { held in
            Button(l10n.string(.appRemoveIgnoredConfirm), role: .destructive) { Task { await model.confirmIgnoredRemoval(held) } }
            Button(l10n.string(.appCancel), role: .cancel) { model.cancelIgnoredRemoval() }
        } message: { held in
            Text(verbatim: held.request.row.identity(in: l10n, home: model.homePath) + "\n\n" + l10n.render(.appRemoveIgnoredMessage(WorktreeError.shown(held.files)), isolatingValues: true))
        }
    }

    private var repositoryBar: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(spacing: WindowSpacing.row) {
                Text(l10n.string(.appWorktreesRepository))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: WindowSpacing.related)
                Button {
                    Task { await model.chooseRepository() }
                } label: {
                    Label(l10n.string(.appWorktreesChoose), systemImage: "folder.badge.plus")
                }
                .disabled(model.isWorking || model.pendingIgnoredRemoval != nil)
                if model.repository != nil {
                    Button {
                        Task { await model.refreshWorktrees() }
                    } label: {
                        Label(l10n.string(.appRefresh), systemImage: "arrow.clockwise")
                    }
                    .labelStyle(.iconOnly)
                    .help(l10n.string(.appRefresh))
                    .disabled(model.isWorking || model.pendingIgnoredRemoval != nil || model.isLoadingWorktrees)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if let repository = model.repository {
                HStack {
                    if model.repositories.count > 1 {
                        Menu {
                            ForEach(model.repositories, id: \.path) { root in
                                Button { model.selectRepository(root) } label: {
                                    if root.path == repository.path {
                                        Label(displayPath(root), systemImage: "checkmark")
                                    } else {
                                        Text(verbatim: displayPath(root))
                                    }
                                }
                            }
                        } label: {
                            repositoryName(repository)
                        }
                        .menuStyle(.borderlessButton)
                        .disabled(model.isWorking || model.pendingIgnoredRemoval != nil)
                        .accessibilityLabel(l10n.string(.appWorktreesRepository))
                        .accessibilityValue(displayPath(repository))
                    } else {
                        repositoryName(repository)
                    }
                    Spacer(minLength: WindowSpacing.related)
                }
                PathText(path: displayPath(repository), font: .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(displayPath(repository))
            }
        }
        .padding(.bottom, WindowSpacing.group)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func repositoryName(_ root: URL) -> some View {
        Text(verbatim: root.lastPathComponent.withControlCharactersEscaped)
            .font(.body.weight(.medium))
            .lineLimit(1)
            .truncationMode(.middle)
            .help(displayPath(root))
    }

    private func displayPath(_ root: URL) -> String {
        PathDisplay.folder(root.path.withControlCharactersEscaped, home: model.homePath)
    }

    @ViewBuilder private var listing: some View {
        switch model.worktrees {
        case .idle:
            EmptyList { Text(l10n.string(.appWorktreesNoRepository)) }
        case .loading:
            ProgressRow(message: .appLoading)
        case .failed(let sentences):
            RowGroup {
                VStack(alignment: .leading, spacing: WindowSpacing.row) {
                    Label(l10n.string(.appWorktreesLoadFailed), systemImage: "exclamationmark.triangle")
                        .font(.body.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(l10n.render(sentences: sentences, isolatingValues: true))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Button(l10n.string(.appTryAgain)) { Task { await model.refreshWorktrees() } }
                        .buttonStyle(.bordered)
                        .disabled(model.isWorking || model.pendingIgnoredRemoval != nil)
                }
                .padding(WindowSpacing.group)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .loaded(let rows) where rows.isEmpty:
            EmptyList { Text(l10n.string(.appWorktreesEmpty)) }
        case .loaded(let rows):
            RowGroup {
                ForEach(rows) { row in
                    WorktreeLine(row: row, home: model.homePath, disabled: model.isWorking || model.pendingIgnoredRemoval != nil) {
                        pending = model.removalRequest(for: row)
                    }
                }
            }
        }
    }
}

/// One worktree of the list: its branch, where it is, and the one action the window offers for it.
struct WorktreeLine: View {
    let row: WorktreeRow
    let home: String
    let disabled: Bool
    let onRemove: () -> Void
    @Environment(\.localizer) private var l10n

    var body: some View {
        HStack(alignment: .center, spacing: WindowSpacing.group) {
            // In the secondary colour, as the leading symbols of the other lists: the accent colour says a thing can be clicked.
            Image(systemName: row.isMainWorkingCopy ? "house" : "arrow.triangle.branch")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: WindowSpacing.compact) {
                HStack(spacing: WindowSpacing.small) {
                    Text(verbatim: row.branchTitle ?? l10n.string(.appWorktreeDetached))
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if row.isMainWorkingCopy {
                        tag(.appWorktreeMain)
                    } else if row.canBeRemoved {
                        tag(.appWorktreeMadeHere)
                    }
                }
                PathText(path: PathDisplay.folder(row.entry.path.withControlCharactersEscaped, home: home), font: .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .help(row.identity(in: l10n, home: home))

            Spacer(minLength: WindowSpacing.related)

            if row.canBeRemoved {
                Button(l10n.string(.appRemoveWorktree), action: onRemove)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(disabled)
                    .accessibilityLabel(l10n.render(.appRemoveWorktreeNamed(row.branchTitle ?? l10n.string(.appWorktreeDetached))))
                    .accessibilityHint(row.identity(in: l10n, home: home))
            }
            RevealButton(path: row.entry.path)
        }
        .padding(WindowSpacing.group)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tag(_ key: LocalizationKey) -> some View {
        Tag(text: l10n.string(key))
    }
}
