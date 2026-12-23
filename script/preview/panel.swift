import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The action panel of the demo Mac, in one of its states: on a plain desktop, or on nothing at all for a page that has its own background
/// (`--no-backdrop`, the website's and the README's pictures).
@MainActor
func renderPanel(_ state: String, to path: String) async {
    let facts = demoFacts()
    let folder = "\(demoHome)/Code/project"
    let answer: Result<FinderState, any Error> = switch state {
    case "file": .success(FinderState(selection: ["\(folder)/src/main.swift", "\(folder)/README.md"], frontWindowFolder: folder))
    case "notAllowed": .failure(ExecutionError.automationDenied(application: "Finder"))
    case "nothing": .success(FinderState(selection: [], frontWindowFolder: nil))
    default: .success(FinderState(selection: [], frontWindowFolder: folder))
    }
    let builder = MenuBuilder(config: demoConfig(bypass: false), facts: facts, localizer: .system)
    let model = PanelModel(ask: { try answer.get() }, menu: builder.build, run: { _, _ in })
    if state != "asking" { await model.look() }
    if state == "query" { model.query = "fi" }
    if state == "noMatch" { model.query = "print" }
    requireNothingOfThisMac(model.rows.map(\.title))

    let icons = IconProvider(facts: facts)
    let dark = flag("--dark")
    let shape = RoundedRectangle(cornerRadius: PanelLayout.cornerRadius)
    let view = PanelView(model: model, icon: { icon in icon.flatMap { standInIcon($0) ?? icons.image(for: $0, side: PanelLayout.iconSide) } }, localizer: .system, fileIcon: { NSWorkspace.shared.icon(for: $0.pathExtension.isEmpty ? .folder : .plainText) }, home: demoHome, isSlow: state == "asking")
        .accentColor(previewAccent(dark: dark))
        .background(dark ? WindowPalette.darkMenu : WindowPalette.lightMenu, in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
        .padding(48)
        .background(flag("--no-backdrop") ? Color.clear : Color(white: dark ? 0.25 : 0.8))
        .environment(\.colorScheme, dark ? .dark : .light)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
        print("render failed"); exit(1)
    }
    try? png.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}
