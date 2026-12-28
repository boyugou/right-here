import SwiftUI

enum WindowPalette {
    static let warning = Color.orange
    static let danger = Color.red
    static let success = Color.green
    static let needsAction = Color.blue

    static let lightBackground = Color.white
    static let darkBackground = Color(white: 0.11)
    static let lightSidebar = Color(.sRGB, red: 0.941, green: 0.949, blue: 0.941, opacity: 1)
    static let darkSidebar = Color(.sRGB, red: 0.102, green: 0.118, blue: 0.110, opacity: 1)
    static let lightMenu = Color(white: 0.985)
    static let darkMenu = Color(white: 0.19)

    static let lightSelection = Color.white
    static let darkSelection = Color.white.opacity(0.16)
    static let shadow = Color.black

    // Measured on the text editor background in both appearances, for small diff text.
    static func addedText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.52, green: 0.84, blue: 0.59) : Color(red: 0.08, green: 0.39, blue: 0.20)
    }

    static func removedText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.57, blue: 0.57) : Color(red: 0.66, green: 0.15, blue: 0.20)
    }
}

enum WindowType {
    static let badge = Font.caption2.weight(.semibold)
    static let command = Font.system(.caption, design: .monospaced)
    static let editorPointSize: CGFloat = 12
    static let fieldEditorPointSize: CGFloat = 13
    static let editor = Font.system(size: editorPointSize, design: .monospaced)
    static let appName = Font.system(.headline)
    static let navigation = Font.body
    static let pageTitle = Font.system(.title3, weight: .semibold)

    static func symbol(fitting box: CGFloat) -> Font {
        .system(size: box * 0.78)
    }
}

enum WindowSpacing {
    static let none: CGFloat = 0
    static let segmentEdge: CGFloat = 0.5
    static let hairline: CGFloat = 1
    static let badgeInset: CGFloat = 1.5
    static let tight: CGFloat = 2
    static let compact: CGFloat = 4
    static let small: CGFloat = 6
    static let related: CGFloat = 8
    static let row: CGFloat = 10
    static let group: CGFloat = 12
    static let card: CGFloat = 14
    static let content: CGFloat = 16
    static let editor: CGFloat = 18
    static let panel: CGFloat = 20
    static let nested: CGFloat = 22
    static let section: CGFloat = 24
    static let page: CGFloat = 28
    static let optionIndent: CGFloat = 46
}

enum WindowRadius {
    static let hover: CGFloat = 4
    static let field: CGFloat = 5
    static let control: CGFloat = 6
    static let selection: CGFloat = 8
    static let menu: CGFloat = 10
    static let card: CGFloat = 12
}
