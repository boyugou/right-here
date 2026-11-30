import AppKit
import RightHereCore
import UniformTypeIdentifiers

enum StoreDocument {
    @MainActor static func savePanel(for template: NewFileTemplate, near selection: URL?, localizer: Localizer) throws -> NSSavePanel {
        guard let type = UTType(filenameExtension: template.fileExtension) else { throw CocoaError(.fileWriteUnknown) }
        let panel = NSSavePanel()
        panel.title = template.localizedNewTitle(localizer)
        panel.nameFieldStringValue = template.localizedBaseName(localizer) + "." + template.fileExtension
        panel.allowedContentTypes = [type]
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false
        if let selection {
            let info = try? selection.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            panel.directoryURL = info?.isDirectory == true && info?.isPackage != true ? selection : selection.deletingLastPathComponent()
        }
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
