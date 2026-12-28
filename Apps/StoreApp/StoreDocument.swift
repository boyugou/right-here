import AppKit
import RightHereCore
import RightHereKit
import UniformTypeIdentifiers

/// A file that is about to be saved: a built-in document, or a copy of a template of the person's.
struct StoreDocument {
    let title: String
    let name: String
    let fileExtension: String
    let contents: Data

    init(_ template: NewFileTemplate, localizer: Localizer) {
        title = template.localizedNewTitle(localizer)
        name = template.localizedBaseName(localizer)
        fileExtension = template.fileExtension
        contents = Data(CreateFileStep(path: "", contents: template.contents, format: template.format).bytes)
    }

    init(_ template: StoreSettings.Template, in library: StoreLibrary) throws {
        title = template.title
        name = template.title
        fileExtension = template.fileExtension
        contents = try library.contents(of: template)
    }

    /// The built-in document or the template of the person's with this id.
    init?(id: String, settings: StoreSettings, library: StoreLibrary, localizer: Localizer) throws {
        if let template = NewFileTemplate.builtIn.first(where: { $0.id == id }) {
            self.init(template, localizer: localizer)
        } else if let template = settings.templates.first(where: { $0.id == id }) {
            try self.init(template, in: library)
        } else {
            return nil
        }
    }

    @MainActor func savePanel(in directory: URL?) throws -> NSSavePanel {
        guard let type = UTType(filenameExtension: fileExtension) else { throw CocoaError(.fileWriteUnknown) }
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = name + "." + fileExtension
        panel.allowedContentTypes = [type]
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false
        if let directory { panel.directoryURL = directory }
        return panel
    }

    func create(at url: URL) throws {
        guard url.isLocalStoreItem, url.pathExtension.lowercased() == fileExtension.lowercased() else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try contents.write(to: url, options: .withoutOverwriting)
    }
}
