import AppKit
import RightHereCore
import RightHereKit
import SwiftUI
import UniformTypeIdentifiers

/// The apps of the menu, the person's own templates, and the folders that may be opened.
struct StoreSettingsView: View {
    @Bindable var model: StoreModel
    private var l10n: Localizer { model.l10n }

    var body: some View {
        VStack(spacing: WindowSpacing.none) {
            Picker(StoreApp.displayName, selection: $model.settingsPane) {
                Text(l10n.string(.groupOpenWith)).tag(StoreModel.SettingsPane.apps)
                Text(l10n.string(.groupNewFile)).tag(StoreModel.SettingsPane.templates)
                Text(l10n.string(.storeFoldersTitle)).tag(StoreModel.SettingsPane.folders)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, WindowSpacing.section)
            .padding(.vertical, WindowSpacing.group)
            Divider()
            Form {
                switch model.settingsPane {
                case .apps: apps
                case .templates: templates
                case .folders: folders
                }
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 500, idealWidth: 500, minHeight: 420, idealHeight: 620)
        .onAppear(perform: model.refresh)
    }

    @ViewBuilder private var apps: some View {
        Section {
            defaultApp(.appCheckTerminal, .terminal, \.terminal, StoreMenu.defaultTerminal(model.settings, model.shownDestinations))
            defaultApp(.appCheckEditor, .editor, \.editor, StoreMenu.defaultEditor(model.settings, model.shownDestinations))
        }
        Section {
            ForEach(model.destinations) { app in
                HStack(spacing: WindowSpacing.related) {
                    Toggle(isOn: Binding(get: { !model.settings.hidden.contains(app.id) }, set: { model.setHidden(!$0, app.id) })) {
                        HStack(spacing: WindowSpacing.related) {
                            StoreIcon(url: app.application, size: WindowSpacing.panel, icon: app.icon)
                            Text(verbatim: app.title)
                        }
                    }
                    .toggleStyle(.checkbox)
                    Spacer(minLength: WindowSpacing.none)
                    if model.settings.apps.contains(where: { $0.id == app.id }) {
                        RemoveButton(name: app.title, localizer: l10n) { model.removeApp(app.id) }
                    }
                }
            }
            Button(l10n.string(.appAppsAdd), systemImage: "plus", action: addApp)
        } header: {
            heading(.groupOpenWith, .appOpenWithCaption)
        }
    }

    private var templates: some View {
        Section {
            ForEach(model.settings.templates) { template in
                HStack(spacing: WindowSpacing.related) {
                    if let type = UTType(filenameExtension: template.fileExtension) {
                        Image(nsImage: NSWorkspace.shared.icon(for: type)).resizable().frame(width: WindowSpacing.panel, height: WindowSpacing.panel).accessibilityHidden(true)
                    }
                    Text(verbatim: template.title)
                    Text(verbatim: "." + template.fileExtension).foregroundStyle(.secondary)
                    Spacer(minLength: WindowSpacing.none)
                    RemoveButton(name: template.title, localizer: l10n) { model.removeTemplate(template) }
                }
            }
            Button(l10n.string(.appNewFileNew), systemImage: "plus", action: addTemplate)
        } header: {
            heading(.groupNewFile, .storeTemplatesCaption)
        }
    }

    private var folders: some View {
        Section {
            ForEach(model.folders, id: \.self) { folder in
                HStack(spacing: WindowSpacing.related) {
                    Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: WindowSpacing.panel, height: WindowSpacing.panel).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: WindowSpacing.tight) {
                        Text(verbatim: folder.lastPathComponent.withControlCharactersEscaped)
                        Text(verbatim: PathDisplay.abbreviatingHome(folder.path, home: model.around.facts.homeDirectory.path).withControlCharactersEscaped)
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder.path.withControlCharactersEscaped)
                    Spacer(minLength: WindowSpacing.none)
                    Button(l10n.string(.storeRemoveAccess)) { model.forget(folder) }
                        .fixedSize()
                        .accessibilityHint(folder.path.withControlCharactersEscaped)
                }
            }
            Button(l10n.string(.appWorktreesChoose), systemImage: "plus", action: addFolder)
        } header: {
            heading(.storeFoldersTitle, .storeFoldersCaption)
        }
    }

    private func heading(_ title: LocalizationKey, _ caption: LocalizationKey) -> some View {
        VStack(alignment: .leading, spacing: WindowSpacing.tight) {
            Text(l10n.string(title)).font(.headline)
            Text(l10n.string(caption)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func defaultApp(_ title: LocalizationKey, _ role: StoreDestination.Role, _ setting: WritableKeyPath<StoreSettings, String?>, _ chosen: StoreDestination?) -> some View {
        let choices = model.shownDestinations.filter { $0.role == role }
        if let chosen {
            Picker(l10n.string(title), selection: Binding(get: { chosen.id }, set: { id in model.change { $0[keyPath: setting] = id } })) {
                ForEach(choices) { app in
                    Label { Text(verbatim: app.title) } icon: { StoreIcon(url: app.application, size: WindowSpacing.content, icon: app.icon) }.tag(app.id)
                }
            }
        }
    }

    private func choose(_ panel: NSOpenPanel, _ chosen: @escaping @MainActor ([URL]) -> Void) {
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { result in
            guard result == .OK else { return }
            let urls = panel.urls
            defer { urls.forEach { $0.stopAccessingSecurityScopedResource() } }
            chosen(urls)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.message = l10n.string(.appAppsChooseMessage)
        panel.prompt = l10n.string(.appAppAddConfirm)
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        choose(panel) { $0.forEach(model.addApp) }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = model.around.facts.homeDirectory
        panel.message = l10n.string(.storeFolderAccess)
        panel.prompt = l10n.string(.appChooseFolderPrompt)
        choose(panel) { $0.forEach { model.grant($0, for: .init(purpose: .later, folder: nil, start: $0)) } }
    }

    private func addTemplate() {
        let panel = NSOpenPanel()
        panel.message = l10n.string(.storeTemplatesCaption)
        panel.prompt = l10n.string(.appNewFileNewAdd)
        panel.allowsMultipleSelection = true
        choose(panel, model.addTemplates)
    }
}

private struct RemoveButton: View {
    let name: String
    let localizer: Localizer
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill").symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(localizer.render(.appAgentRemoveArgument(name)))
        .accessibilityLabel(localizer.render(.appAgentRemoveArgument(name)))
    }
}
