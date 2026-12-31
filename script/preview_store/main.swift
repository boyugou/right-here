import AppKit
import RightHereCore
@testable import RightHereKit
import SwiftUI

// Draws the store edition's own views with sample data (script/preview_store.sh). Nothing here is part of an app.

/// Stands in for the app's `main` type, which the window asks for its name.
enum StoreApp {
    static let displayName = "Right Here for Finder"
}

let arguments = CommandLine.arguments
let simplifiedChinese = Locale.preferredLanguages.first?.hasPrefix("zh-Hans") == true
func flag(_ name: String) -> Bool { arguments.contains(name) }
let show = arguments.firstIndex(of: "--show").map { arguments[$0 + 1] } ?? "file"

/// The sample folders, which are on no disk.
struct SampleFacts: SystemFacts {
    static let home = URL(filePath: "/Users/you", directoryHint: .isDirectory)
    /// Where the sample settings are. The list of folders shows it as the home folder, since only a folder that is there can be on it.
    static let suite = "preview-store-" + UUID().uuidString
    static let support: URL = {
        // As a bookmark of it says it: under `/private`.
        let temporary = realpath(NSTemporaryDirectory(), nil).map { path in defer { free(path) }; return String(cString: path) } ?? NSTemporaryDirectory()
        return URL(filePath: temporary, directoryHint: .isDirectory).appending(path: suite, directoryHint: .isDirectory)
    }()
    static let project = home.appending(path: "Projects/Field Guide", directoryHint: .isDirectory)
    /// Of the apps on this Mac the pictures show only these, so that they look the same wherever they are drawn.
    private static let apps = ["com.apple.Terminal", "com.mitchellh.ghostty", "com.apple.dt.Xcode", "com.jetbrains.pycharm", "com.microsoft.VSCode", "com.apple.TextEdit"]
    private let live = LiveSystemFacts()

    var homeDirectory: URL { ["settings", "folders", "templates"].contains(show) ? Self.support : Self.home }
    var currentDirectory: URL { Self.home }
    var loginShell: String { "/bin/zsh" }
    func isDirectory(_ url: URL) -> Bool? { url.hasDirectoryPath }
    func isPackage(_ url: URL) -> Bool { false }
    func fileExists(_ url: URL) -> Bool { true }
    func itemState(_ url: URL) -> ItemState { .present }
    func gitRoot(containing url: URL) -> URL? { Self.project }
    func onDiskPath(_ url: URL) -> String { url.path }
    func applicationURL(bundleID: String) -> URL? { Self.apps.contains(bundleID) ? live.applicationURL(bundleID: bundleID) : nil }
    func runsShellScripts(bundleID: String) -> Bool { false }
    func displayName(bundleID: String) -> String? { live.displayName(bundleID: bundleID) }
    func bundleVersion(bundleID: String) -> String? { nil }
    func isRunning(bundleID: String) -> Bool { false }
    func environment(_ key: String) -> String? { nil }
}

@MainActor
func sampleModel() throws -> StoreModel {
    let library = StoreLibrary(folder: SampleFacts.support)
    try library.save(StoreSettings(hidden: flag("--card") && show == "settings" ? ["xcode", "claude-desktop"] : [], templates: [.init(id: "1", title: "Weekly report", fileExtension: "docx"), .init(id: "2", title: "Meeting notes", fileExtension: "md")]))
    guard let defaults = UserDefaults(suiteName: SampleFacts.suite) else { throw CocoaError(.featureUnsupported) }
    let folders = StoreFolders(defaults: defaults, library: library, sandboxed: false)
    if !flag("--no-folder") {
        let project = SampleFacts.support.appending(path: "Projects/Field Guide", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try folders.add(project)
    }
    let localizer = Localizer.system.isolatingNames()
    let facts = SampleFacts()
    let model = StoreModel(.init(library: library, folders: folders, defaults: defaults, facts: facts, localizer: localizer, destinations: { settings in
        StoreDestination.installed(settings: settings, facts: facts, localizer: localizer, includingHidden: true)
    }, agents: { show == "paths" ? [] : StoreAgent.installed() }, isExtensionEnabled: { !flag("--extension-off") }, copy: { _ in true }, openPage: { _ in true }))
    if show == "folders" { model.settingsPane = .folders }
    if show == "templates" { model.settingsPane = .templates }
    let project = SampleFacts.project
    func file(_ name: String) -> URL { project.appending(path: name, directoryHint: .notDirectory) }
    switch show {
    case "folder": model.select([project], holding: [])
    case "several", "paths": model.select([file("Chapters/Herons.md"), file("Chapters/Egrets.md"), file("Photos/Marsh at dawn.jpg")], holding: [])
    case "empty", "settings", "finder", "folders", "templates": break
    default: model.select([file("Chapters/Herons.md")], holding: [])
    }
    if show == "typed" { model.request = simplifiedChinese ? "请核对这章的内容，标出需要注明出处的地方。" : "Check the facts in this chapter, and list what needs a source." }
    if show == "paths" { model.format = .project }
    if show == "refused" {
        model.select([file("Chapters/Herons\n.md")], holding: [])
        model.format = .mention
    }
    return model
}

/// How many pixels a point has in the picture. The App Store page shows the window larger than it is.
let scale: CGFloat = flag("--card") ? 4 : 2

/// Drawn as the window that is in use, though it never comes to the screen.
final class PreviewWindow: NSWindow {
    override var backingScaleFactor: CGFloat { scale }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    /// What AppKit's own controls ask, the three round buttons among them.
    @objc(_hasActiveAppearance) var hasActiveAppearance: Bool { true }
    @objc(hasKeyAppearance) var hasKeyAppearance: Bool { true }
    @objc(hasMainAppearance) var hasMainAppearance: Bool { true }
}

@MainActor
func draw(_ view: some View, size: NSSize, to path: String) throws {
    let host = NSHostingView(rootView: view)
    host.sceneBridgingOptions = .all
    let window = PreviewWindow(contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.title = StoreApp.displayName
    window.toolbarStyle = .unifiedCompact
    window.appearance = NSAppearance(named: flag("--dark") ? .darkAqua : .aqua)
    window.contentView = host
    window.setContentSize(size)
    // AppKit's controls and the apps' icons are drawn after some turns of the run loop.
    for _ in 0..<3 {
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }
    guard let frame = window.contentView?.superview,
          let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * scale), pixelsHigh: Int(frame.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
    picture.size = frame.bounds.size
    frame.cacheDisplay(in: frame.bounds, to: picture)
    try write(picture, to: path)
    print("wrote \(path) (\(Int(frame.bounds.width)) x \(Int(frame.bounds.height)) pt)")
}

func write(_ picture: NSBitmapImageRep, to path: String) throws {
    guard let png = picture.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: URL(filePath: path))
}

/// The Finder menu that the extension makes for the sample folder.
@MainActor
func drawFinder(_ model: StoreModel, to path: String) throws {
    model.select([SampleFacts.project], holding: [])
    let lines = StoreMenu.lines(for: model.urls, settings: model.settings, destinations: model.shownDestinations, productName: nil, localizer: model.l10n)
    let renderer = ImageRenderer(content: FinderPicture(lines: lines).environment(\.colorScheme, flag("--dark") ? .dark : .light))
    renderer.scale = scale
    guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
    try write(NSBitmapImageRep(cgImage: image), to: path)
    print("wrote \(path) (\(Int(FinderPicture.size.width)) x \(Int(FinderPicture.size.height)) pt)")
}

do {
    _ = NSApplication.shared
    defer {
        try? FileManager.default.removeItem(at: SampleFacts.support)
        UserDefaults.standard.removePersistentDomain(forName: SampleFacts.suite)
    }
    let model = try sampleModel()
    let direction: LayoutDirection = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en").characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
    if show == "finder" {
        try drawFinder(model, to: arguments[1])
    } else if ["settings", "folders", "templates"].contains(show) {
        try draw(StoreSettingsView(model: model).environment(\.layoutDirection, direction).environment(\.controlActiveState, .key), size: NSSize(width: 500, height: flag("--minimum") ? 560 : 640), to: arguments[1])
    } else {
        let size = flag("--minimum") ? NSSize(width: 500, height: 430) : flag("--card") ? NSSize(width: 570, height: 430) : NSSize(width: 660, height: 540)
        try draw(StoreWorkspace(model: model).environment(\.layoutDirection, direction).environment(\.controlActiveState, .key), size: size, to: arguments[1])
    }
} catch {
    FileHandle.standardError.write(Data("preview_store: \(error)\n".utf8))
    exit(1)
}
