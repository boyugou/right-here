import AppKit
import FinderSync
import RightHereCore
import RightHereKit
import SwiftUI
import UniformTypeIdentifiers

/// A selection belongs to the open window. Its granted access ends when replaced or when the window closes.
struct StoreWorkspace: View {
    @Environment(\.scenePhase) private var phase
    @State private var urls: [URL] = []
    @State private var scoped: [URL] = []
    @State private var destinations: [StoreDestination] = []
    @State private var finderEnabled = false
    @AppStorage("copyPathFormat") private var format = StorePathFormat.absolute
    @State private var copied = false
    @State private var failure: String?
    @State private var isOpening = false
    @State private var dropHighlighted = false
    @State private var activePanel: NSSavePanel?
    @State private var pendingNewFile: StoreNewFileRequest?
    private let l10n = Localizer.system.isolatingNames()

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if urls.isEmpty {
                    emptySelection
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            selectionHeader
                            Divider()
                            actions
                            pathPreview
                        }
                        .padding(26)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay {
                if urls.isEmpty || dropHighlighted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(dropHighlighted ? Color.accentColor : Color.secondary.opacity(0.25),
                                      style: StrokeStyle(lineWidth: dropHighlighted ? 2 : 1, dash: dropHighlighted ? [] : [5, 4]))
                        .padding(12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .dropDestination(for: URL.self, action: { items, _ in
                let scopes = items.filter { $0.startAccessingSecurityScopedResource() }
                return replaceSelection(items, holding: scopes)
            }, isTargeted: { entered in
                dropHighlighted = entered && !isOpening
            })
            Divider()
            finderSettings
        }
        .frame(minWidth: 500, minHeight: 410)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(NewFileTemplate.builtIn) { template in
                        Button(template.localizedTitle(l10n)) {
                            newFile(template, in: urls.first.map(StoreNewFileRequest.directory(near:)))
                        }
                    }
                } label: {
                    Label(l10n.string(.groupNewFile), systemImage: "document.badge.plus")
                }
                .help(l10n.string(.groupNewFile))
                .disabled(isOpening)
            }
        }
        .onAppear(perform: refresh)
        .onOpenURL { url in
            guard let request = StoreNewFileRequest(url: url) else { return }
            pendingNewFile = request
            showPendingNewFile()
        }
        .onChange(of: isOpening) { _, opening in
            if !opening { showPendingNewFile() }
        }
        .onChange(of: phase) { _, newValue in
            if newValue == .active { refresh() }
        }
        .onDisappear {
            releaseSelection()
            urls.removeAll()
        }
        .alert(StoreApp.displayName, isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            Button(l10n.string(.alertOk)) { failure = nil }
        } message: {
            Text(verbatim: failure ?? "")
        }
    }

    private var emptySelection: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)
                .accessibilityHidden(true)
            Text(l10n.string(.storeDropItems))
                .font(.system(.title, design: .default, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            Text(l10n.string(.storeIntro))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 5)
            chooseButton
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 20)
        }
        .padding(24)
    }

    private var chooseButton: some View {
        Button(l10n.string(.storeChooseItems), systemImage: "folder", action: choose)
            .keyboardShortcut("o", modifiers: .command)
            .disabled(isOpening)
    }

    private var selectionHeader: some View {
        HStack(spacing: 12) {
            if let first = urls.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: urls.count == 1 ? (urls.first?.lastPathComponent ?? "") : l10n.string(.storeSelection))
                    if urls.count > 1 { Text(verbatim: l10n.number(urls.count)).foregroundStyle(.secondary) }
                }
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                if let first = urls.first {
                    Text(verbatim: urls.count == 1 ? first.deletingLastPathComponent().path : l10n.list(urls.prefix(3).map(\.lastPathComponent)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            chooseButton
        }
    }

    private var actions: some View {
        let available = destinations.filter { $0.accepts(urls) }
        return Group {
            if !available.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    sectionTitle(.groupOpenWith)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            ForEach(available) { destination in
                                destinationButton(destination)
                            }
                        }
                        .fixedSize()
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 8) {
                            ForEach(available) { destination in
                                destinationButton(destination)
                            }
                        }
                    }
                    .disabled(isOpening)
                }
            }
        }
    }

    private func destinationButton(_ destination: StoreDestination) -> some View {
        Button {
            let selection = urls
            let scopes = selection.filter { $0.startAccessingSecurityScopedResource() }
            isOpening = true
            Task { @MainActor in
                defer {
                    for url in scopes { url.stopAccessingSecurityScopedResource() }
                    isOpening = false
                }
                do { try await destination.open(selection) }
                catch { failure = error.localizedDescription }
            }
        } label: {
            Label {
                Text(verbatim: destination.title).lineLimit(2)
            } icon: {
                Image(nsImage: NSWorkspace.shared.icon(forFile: destination.application.path))
                    .resizable().interpolation(.high).frame(width: 18, height: 18)
            }
        }
    }

    private var pathPreview: some View {
        let text = format.text(for: urls)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    guard let text else { return }
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(text, forType: .string)
                    if !copied { NSSound.beep() }
                } label: {
                    Label(l10n.string(copied ? .intentCopied : .groupCopyPath), systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(text == nil)
                .keyboardShortcut("c", modifiers: [.option, .command])
                Spacer()
                Picker(l10n.string(.groupCopyPath), selection: $format) {
                    ForEach(StorePathFormat.allCases, id: \.self) { style in
                        Text(style.title(in: l10n)).tag(style)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .onChange(of: format) { copied = false }
            }
            VStack(alignment: .leading, spacing: 12) {
                if let text {
                    Text(verbatim: text)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let invalid = urls.first(where: { ShellQuoting.containsControlCharacter($0.path) }) {
                    Text(l10n.render(.refusalCopyPathControlCharacter(invalid.lastPathComponent.withControlCharactersEscaped)))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private var finderSettings: some View {
        HStack(spacing: 12) {
            Image(systemName: finderEnabled ? "checkmark.circle" : "cursorarrow.click.2")
                .font(.title2)
                .foregroundStyle(finderEnabled ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                sectionTitle(finderEnabled ? .appMenuTitle : .appStepTwoTitle)
                if finderEnabled {
                    Text(l10n.render(.appFirstFinderAction(l10n.string(.groupCopyPath))))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Button(l10n.string(.appExtensionSettings)) { FIFinderSyncController.showExtensionManagementInterface() }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(.bar)
    }

    private func sectionTitle(_ key: LocalizationKey) -> some View {
        Text(l10n.string(key)).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func refresh() {
        destinations = StoreDestination.installed()
        finderEnabled = FIFinderSyncController.isExtensionEnabled
    }

    private func showPendingNewFile() {
        guard !isOpening, let request = pendingNewFile else { return }
        if let activePanel {
            activePanel.orderFront(nil)
            return
        }
        pendingNewFile = nil
        newFile(request.template, in: request.directory)
    }

    private func present(_ panel: NSSavePanel, completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        activePanel = panel
        let finished: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            completion(response)
            activePanel = nil
            if pendingNewFile != nil { Task { @MainActor in showPendingNewFile() } }
        }
        if let window = NSApp.mainWindow, window.attachedSheet == nil {
            panel.beginSheetModal(for: window, completionHandler: finished)
        } else {
            // A Finder request can arrive before the host's window becomes main.
            panel.begin(completionHandler: finished)
        }
    }

    private func newFile(_ template: NewFileTemplate, in directory: URL?) {
        guard activePanel == nil else { return }
        do {
            let panel = try StoreDocument.savePanel(for: template, in: directory, localizer: l10n)
            present(panel) { result in
                guard result == .OK, let url = panel.url else { return }
                do {
                    try StoreDocument.create(template, at: url)
                    _ = replaceSelection([url], holding: [url])
                } catch {
                    url.stopAccessingSecurityScopedResource()
                    failure = error.localizedDescription
                }
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func choose() {
        guard activePanel == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = l10n.string(.appChooseFolderPrompt)
        present(panel) { result in
            guard result == .OK, !panel.urls.isEmpty else { return }
            // AppKit starts one scope for each URL chosen in either system panel.
            _ = replaceSelection(panel.urls, holding: panel.urls)
        }
    }

    private func replaceSelection(_ items: [URL], holding newScopes: [URL]) -> Bool {
        guard !isOpening, !items.isEmpty, items.allSatisfy(\.isLocalStoreItem) else {
            for url in newScopes { url.stopAccessingSecurityScopedResource() }
            return false
        }
        releaseSelection()
        scoped = newScopes
        urls = items
        copied = false
        return true
    }

    private func releaseSelection() {
        for url in scoped { url.stopAccessingSecurityScopedResource() }
        scoped.removeAll()
    }
}
