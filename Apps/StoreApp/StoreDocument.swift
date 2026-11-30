import AppKit
import RightHereCore
import UniformTypeIdentifiers

enum StoreDocument {
    @MainActor static func savePanel(for template: NewFileTemplate, in directory: URL?, localizer: Localizer) throws -> NSSavePanel {
        guard let type = UTType(filenameExtension: template.fileExtension) else { throw CocoaError(.fileWriteUnknown) }
        let panel = NSSavePanel()
        panel.title = template.localizedNewTitle(localizer)
        panel.nameFieldStringValue = template.localizedBaseName(localizer) + "." + template.fileExtension
        panel.allowedContentTypes = [type]
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false
        if let directory { panel.directoryURL = directory }
        return panel
    }

    static func create(_ template: NewFileTemplate, at url: URL) throws {
        guard url.isLocalStoreItem, url.pathExtension.lowercased() == template.fileExtension else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let document = CreateFileStep(path: url.path, contents: template.contents, format: template.format)
        try Data(document.bytes).write(to: url, options: .withoutOverwriting)
    }
}
