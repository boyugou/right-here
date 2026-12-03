import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// What to give an AI assistant: the prompt that sets Right Here up, the MCP server it can connect to, the Claude Code plugin.
struct AIPage: View {
    let model: SetupModel
    @Environment(\.localizer) private var l10n

    var body: some View {
        VStack(alignment: .leading, spacing: WindowSpacing.section) {
            section(.appAiPromptTitle) {
                Button(l10n.string(.appCopySetupPrompt)) { model.copySetupPrompt() }
                    .buttonStyle(.borderedProminent)
            } content: {
                Prose(key: .appAiPromptBody, home: model.homePath)
                copied(.promptCopied)
            }

            section(.appAiMCPTitle) {
                Button(l10n.string(.appCopyMCPConfig)) { model.copyMCPConfiguration() }
                    .buttonStyle(.bordered)
            } content: {
                Prose(key: .appAiMCPBody, home: model.homePath)
                CodeBlock(code: SetupSnippets.mcpConfiguration(command: model.mcpCommand))
                copied(.mcpConfigurationCopied)
            }

            section(.appAiPluginTitle) {
                Button(l10n.string(.appCopyPluginCommands)) { model.copyPluginCommands() }
                    .buttonStyle(.bordered)
            } content: {
                Prose(key: .appAiPluginBody, home: model.homePath)
                CodeBlock(code: SetupSnippets.pluginCommands)
                copied(.pluginCommandsCopied)
            }
        }
    }

    /// That the button above copied, said under it, where the person looks, and not only in the sidebar.
    @ViewBuilder private func copied(_ notice: SetupNotice) -> some View {
        if model.notice == notice { NoticeLine(notice: notice, font: .callout) }
    }

    /// A section with its button on the line of its heading, as Folders has "Pin a Folder…": the button is what the section is for.
    private func section<Action: View, Content: View>(_ title: LocalizationKey, @ViewBuilder action: () -> Action, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: WindowSpacing.related) {
            HStack(alignment: .center, spacing: WindowSpacing.group) {
                Text(l10n.string(title))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: WindowSpacing.related)
                action()
            }
            content()
        }
    }
}
