import AppKit
import FinderSync
import RightHereCore
import RightHereKit
import SwiftUI
import UniformTypeIdentifiers

/// A selection belongs to the open window. Its granted access ends when replaced or when the window closes.
struct StoreWorkspace: View {
    @Bindable var model: StoreModel
    @State private var dropHighlighted = false
    @State private var activePanel: NSSavePanel?
    @State private var workspaceWindow = StoreWindow.Reference()
    private var l10n: Localizer { model.l10n }
    /// The key of the service in the app's Info.plist. A person can change it in System Settings.
    private static let serviceKey = "⇧⌘J"

    var body: some View {
        VStack(spacing: WindowSpacing.none) {
            Group {
                if model.urls.isEmpty {
                    emptySelection
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    StorePathPreview(text: model.pathText, refusal: model.pathRefusal, format: $model.format, copied: model.copied == .path,
                                     localizer: l10n, copy: model.copyPaths) {
                        selectionHeader
                        if !model.available.isEmpty { apps }
                        if let agent = model.agent { StoreAskView(model: model, agent: agent) }
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay {
                if dropHighlighted {
                    RoundedRectangle(cornerRadius: WindowRadius.card)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .padding(WindowSpacing.group)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .dropDestination(for: URL.self, action: { items, _ in
                model.select(items, holding: items.filter { $0.startAccessingSecurityScopedResource() })
            }, isTargeted: { entered in
                dropHighlighted = entered && !model.isBusy
            })
            Divider()
            StoreFinderBar(model: model)
        }
        .frame(minWidth: 500, minHeight: 430)
        .background {
            StoreWindow { window in
                workspaceWindow.value = window
                showPendingPanel()
            }
        }
        .toolbar { toolbar }
        .onAppear(perform: model.refresh)
        .onOpenURL { url in
            model.open(url)
            workspaceWindow.value?.makeKeyAndOrderFront(nil)
        }
        .onChange(of: model.pendingNewFile) { showPendingPanel() }
        .onChange(of: model.neededAccess) { showPendingPanel() }
        .onChange(of: model.isBusy) { showPendingPanel() }
        .onDisappear(perform: model.clear)
        .alert(StoreApp.displayName, isPresented: Binding(
            get: { model.failure != nil },
            set: { if !$0 { model.failure = nil } }
        )) {
            Button(l10n.string(.alertOk)) { model.failure = nil }
        } message: {
            Text(verbatim: model.failure ?? "")
        }
    }

    // MARK: Parts

    private var emptySelection: some View {
        VStack(spacing: WindowSpacing.none) {
            Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)
                .accessibilityHidden(true)
            Text(l10n.string(.storeDropItems))
                .font(.system(.title, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.top, WindowSpacing.row)
                .accessibilityAddTraits(.isHeader)
            Text(l10n.string(.storeIntro))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, WindowSpacing.compact)
            Group {
                if model.isExtensionEnabled {
                    chooseButton.buttonStyle(.borderedProminent)
                } else {
                    chooseButton.buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .padding(.top, WindowSpacing.panel)
            Text(verbatim: l10n.render(.storeServiceHint(Self.serviceKey), isolatingValues: true))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, WindowSpacing.panel)
        }
        .padding(WindowSpacing.section)
    }

    private var chooseButton: some View {
        Button(l10n.string(.storeChooseItems), systemImage: "folder", action: choose)
            .keyboardShortcut("o", modifiers: .command)
            .disabled(model.isBusy)
    }

    private var selectionHeader: some View {
        HStack(spacing: WindowSpacing.group) {
            if let first = model.urls.first { StoreIcon(url: first, size: 42) }
            VStack(alignment: .leading, spacing: WindowSpacing.tight) {
                HStack(spacing: WindowSpacing.small) {
                    Text(verbatim: model.urls.count == 1 ? (model.urls.first?.lastPathComponent.withControlCharactersEscaped ?? "") : l10n.string(.storeSelection))
                    if model.urls.count > 1 { Text(verbatim: l10n.number(model.urls.count)).foregroundStyle(.secondary) }
                }
                .font(.title2.weight(.semibold))
                .lineLimit(2)
                .truncationMode(.middle)
                .accessibilityAddTraits(.isHeader)
                if let first = model.urls.first {
                    Text(verbatim: model.urls.count == 1 ? shownFolder(of: first) : l10n.list(model.urls.prefix(3).map(\.lastPathComponent.withControlCharactersEscaped)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: WindowSpacing.none)
        }
    }

    private func shownFolder(of url: URL) -> String {
        PathDisplay.abbreviatingHome(url.deletingLastPathComponent().path, home: model.around.facts.homeDirectory.path).withControlCharactersEscaped
    }

    private var apps: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: WindowSpacing.related, alignment: .leading)], alignment: .leading, spacing: WindowSpacing.related) {
            ForEach(model.available) { app in
                Button { model.open(in: app) } label: {
                    HStack(spacing: WindowSpacing.small) {
                        StoreIcon(url: app.application, size: WindowSpacing.editor, icon: app.icon)
                        Text(verbatim: app.name).lineLimit(1)
                        Spacer(minLength: WindowSpacing.none)
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .help(l10n.render(.menuOpenIn(app.title)))
            }
        }
        .disabled(model.isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l10n.string(.groupOpenWith))
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if !model.urls.isEmpty {
                chooseButton.help(l10n.string(.storeChooseItems))
                Menu {
                    Button(l10n.string(.actionCopyRepositoryLink)) { model.makeLink(.copyRepositoryLink) }
                    Button(l10n.string(.actionOpenRepositoryPage)) { model.makeLink(.openRepositoryPage) }
                        .disabled(model.urls.count > 1)
                } label: {
                    Label(l10n.string(model.copied == .link ? .intentCopied : .actionCopyRepositoryLink), systemImage: model.copied == .link ? "checkmark" : "link")
                }
                .help(l10n.string(.actionCopyRepositoryLink))
                .disabled(!model.canMakeLink)
            }
            Menu {
                ForEach(NewFileTemplate.builtIn) { template in
                    Button(template.localizedTitle(l10n)) { startNewFile(template.id) }
                }
                if !model.settings.templates.isEmpty { Divider() }
                ForEach(model.settings.templates) { template in
                    Button { startNewFile(template.id) } label: { Text(verbatim: template.title) }
                }
            } label: {
                Label(l10n.string(.groupNewFile), systemImage: "document.badge.plus")
            }
            .help(l10n.string(.groupNewFile))
            .disabled(model.isBusy)
        }
    }

    // MARK: macOS's own panels

    /// One panel at a time: what Finder or a link asks for meanwhile waits for it.
    private func showPendingPanel() {
        guard !model.isBusy, activePanel == nil, let window = workspaceWindow.value else { return }
        if let request = model.pendingNewFile {
            model.pendingNewFile = nil
            window.makeKeyAndOrderFront(nil)
            newFile(request.templateID, in: request.directory)
        } else if let access = model.neededAccess {
            model.neededAccess = nil
            askForAccess(access)
        }
    }

    private func present(_ panel: NSSavePanel, completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        guard activePanel == nil, let window = workspaceWindow.value else { return }
        activePanel = panel
        panel.beginSheetModal(for: window) { response in
            completion(response)
            activePanel = nil
            Task { @MainActor in showPendingPanel() }
        }
    }

    private func startNewFile(_ id: String) {
        newFile(id, in: model.urls.first.map(StoreNewFileRequest.directory(near:)))
    }

    private func newFile(_ id: String, in directory: URL?) {
        do {
            guard let document = try model.document(id) else { return }
            let panel = try document.savePanel(in: directory)
            present(panel) { result in
                guard result == .OK, let url = panel.url else { return }
                do {
                    try document.create(at: url)
                    model.select([url], holding: [url])
                } catch {
                    url.stopAccessingSecurityScopedResource()
                    model.failure = l10n.describe(error)
                }
            }
        } catch {
            model.failure = l10n.describe(error)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = l10n.string(.appChooseFolderPrompt)
        present(panel) { result in
            guard result == .OK, !panel.urls.isEmpty else { return }
            // AppKit starts one scope for each URL chosen in either system panel.
            model.select(panel.urls, holding: panel.urls)
        }
    }

    /// The panel starts in the folder that is meant, so that its button chooses it at once.
    private func askForAccess(_ access: StoreModel.FolderAccess) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = access.start
        if case .link = access.purpose, let folder = access.folder {
            panel.message = l10n.render(.storeRepositoryAccess(folder.lastPathComponent), isolatingValues: true)
        } else {
            panel.message = l10n.string(.storeFolderAccess)
        }
        panel.prompt = l10n.string(.appChooseFolderPrompt)
        present(panel) { result in
            guard result == .OK, let folder = panel.url else { return }
            defer { folder.stopAccessingSecurityScopedResource() }
            model.grant(folder, for: access)
        }
    }
}

/// Whether Finder shows the menu and what it may open, and what to do for it.
struct StoreFinderBar: View {
    let model: StoreModel
    private var localizer: Localizer { model.l10n }

    @Environment(\.openSettings) private var openSettings
    private enum Stage { case off, noFolder, ready }
    private var stage: Stage { !model.isExtensionEnabled ? .off : model.needsFolder ? .noFolder : .ready }

    var body: some View {
        if stage == .ready {
            HStack(spacing: WindowSpacing.group) {
                Label(localizer.string(.appMenuTitle), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .help(localizer.string(.appAllSetHint))
                    .accessibilityHint(localizer.string(.appAllSetHint))
                Spacer(minLength: WindowSpacing.related)
                Button(localizer.string(.storeFoldersTitle), systemImage: "folder") {
                    model.settingsPane = .folders
                    openSettings()
                }
                Button(localizer.string(.appExtensionSettings), systemImage: "slider.horizontal.3") {
                    FIFinderSyncController.showExtensionManagementInterface()
                }
                .labelStyle(.iconOnly)
                .help(localizer.string(.appExtensionSettings))
            }
            .controlSize(.small)
            .font(.callout)
            .padding(.horizontal, WindowSpacing.section)
            .padding(.vertical, WindowSpacing.row)
            .background(.bar)
        } else {
            setup
        }
    }

    private var setup: some View {
        // In a narrow window a long name of the button goes below the text.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: WindowSpacing.group) {
                explanation
                button
            }
            VStack(alignment: .leading, spacing: WindowSpacing.related) {
                explanation
                button
            }
        }
        .padding(.horizontal, WindowSpacing.section)
        .padding(.vertical, WindowSpacing.card)
        .background(.bar)
    }

    private var button: some View {
        Group {
            if stage == .noFolder {
                Button(localizer.string(.appWorktreesChoose), action: model.chooseFolder).disabled(model.isBusy)
            } else {
                Button(localizer.string(.appExtensionSettings)) { FIFinderSyncController.showExtensionManagementInterface() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .fixedSize()
    }

    private var words: (symbol: String, title: LocalizationKey, text: LocalizedMessage) {
        switch stage {
        case .off: ("cursorarrow.click.2", .appStepTwoTitle, .appStepTwoBody(StoreApp.displayName))
        case .noFolder: ("folder.badge.plus", .storeFoldersTitle, .storeFoldersHint)
        case .ready: ("checkmark.circle", .appMenuTitle, .appAllSetHint)
        }
    }

    private var explanation: some View {
        HStack(spacing: WindowSpacing.group) {
            Image(systemName: words.symbol)
                .font(.title2)
                .foregroundStyle(stage == .off ? .secondary : Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: WindowSpacing.tight) {
                Text(localizer.string(words.title)).font(.headline).accessibilityAddTraits(.isHeader)
                Text(localizer.render(words.text, isolatingValues: true))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minWidth: 0, idealWidth: 220, maxWidth: .infinity, alignment: .leading)
        }
    }
}
