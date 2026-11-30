import Foundation
import RightHereCore
import UniformTypeIdentifiers

extension StoreNewFileRequest {
    /// Called after a click. Some Finder locations supply a directory hint but do not allow a metadata read.
    public static func directory(near item: URL) -> URL {
        let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        let package = values?.isPackage ?? (UTType(filenameExtension: item.pathExtension)?.conforms(to: .package) == true)
        if !package && (values?.isDirectory ?? item.hasDirectoryPath) { return item }
        return item.deletingLastPathComponent()
    }
}
