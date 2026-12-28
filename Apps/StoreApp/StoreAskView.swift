import AppKit
import RightHereCore
import RightHereKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a person types what an agent should do with the selected items. The agent opens with it filled in, and they send it there.
struct StoreAskView: View {
    @Bindable var model: StoreModel
    let agent: StoreAgent
    @FocusState private var isTyping: Bool
    private var l10n: Localizer { model.l10n }
    private var isEmpty: Bool { model.request.allSatisfy(\.isWhitespace) }

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.small) {
            VStack(alignment: .leading, spacing: WindowSpacing.group) {
                TextField(l10n.string(.panelRequest), text: $model.request, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .focused($isTyping)
                    .onSubmit { if !isEmpty { model.ask() } }
                HStack(spacing: WindowSpacing.related) {
                    if model.shownAgents.count > 1 { agents }
                    Spacer(minLength: WindowSpacing.related)
                    Button(action: model.ask) {
                        Label { Text(verbatim: l10n.render(.panelAskAgent(agent.name))) } icon: { Image(systemName: "arrow.up.forward.app") }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(isEmpty || model.isBusy)
                }
            }
            .padding(WindowSpacing.group)
            .background(Color(nsColor: .textBackgroundColor), in: shape)
            .overlay { shape.strokeBorder(isTyping ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: WindowSpacing.hairline) }
            Text(verbatim: model.requestProblem ?? l10n.string(.storeAskNote))
                .font(.callout)
                .foregroundStyle(model.requestProblem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(WindowPalette.danger))
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: model.wantsRequestField, initial: true) { _, wanted in
            guard wanted else { return }
            isTyping = true
            model.wantsRequestField = false
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: WindowRadius.selection) }

    private var agents: some View {
        Picker(l10n.string(.appPresetAgent), selection: Binding(get: { agent.id }, set: { id in model.change { $0.agent = id } })) {
            ForEach(model.shownAgents) { choice in
                Label { Text(verbatim: choice.name) } icon: { StoreIcon(url: choice.application, size: WindowSpacing.content, icon: choice.icon) }.tag(choice.id)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .help(agent.title(l10n))
    }
}

/// The icon Finder shows for an app or a file.
struct StoreIcon: View {
    let url: URL
    let size: CGFloat
    /// What the Finder menu shows for an app. It is a symbol for one that has no icon.
    var icon: Icon?

    var body: some View {
        Group {
            if let icon, icon.kind == .symbol {
                Image(systemName: icon.value).frame(width: size, height: size)
            } else {
                Image(nsImage: Self.image(url, size: size))
            }
        }
        .accessibilityHidden(true)
    }

    /// A menu draws an image at its own size, whatever frame the view has.
    private static func image(_ url: URL, size: CGFloat) -> NSImage {
        // An item that is gone by now keeps the icon of its kind.
        let icon = FileManager.default.fileExists(atPath: url.path) ? NSWorkspace.shared.icon(forFile: url.path)
            : NSWorkspace.shared.icon(for: url.hasDirectoryPath ? .folder : UTType(filenameExtension: url.pathExtension) ?? .data)
        icon.size = NSSize(width: size, height: size)
        return icon
    }
}
