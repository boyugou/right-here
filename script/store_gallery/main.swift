import AppKit

// Puts pictures of the store edition on the cards of its App Store page (script/store_gallery.sh). Each card is 2880 x 1800 pixels, a size the store takes for a Mac.

struct Card {
    let name: String
    let headline: String
    let detail: String
    let picture: String
    /// How wide the picture is on the card, in points of a card that is 1440 wide.
    let width: CGFloat
    let isDark: Bool
}

let cards = [
    Card(name: "1-finder", headline: "It starts with\na right-click", detail: "Your terminal, your editor, an agent, a new file or a path.", picture: "finder", width: 856, isDark: true),
    Card(name: "2-ask", headline: "Ask an agent\nabout your files", detail: "Claude Code, Claude or Codex opens with your request filled in. You send it.", picture: "typed", width: 800, isDark: false),
    Card(name: "3-paths", headline: "The path in the\nform you need", detail: "From home, from the git root, quoted for the shell, as a link or an @ mention.", picture: "paths", width: 800, isDark: true),
    Card(name: "4-settings", headline: "Only the apps\nyou use", detail: "Choose a terminal and an editor, add any app, and uncheck the rest.", picture: "settings", width: 640, isDark: false)
]

let size = NSSize(width: 1440, height: 900)
let forest = NSColor(srgbRed: 0.145, green: 0.314, blue: 0.282, alpha: 1)
let night = NSColor(srgbRed: 0.063, green: 0.145, blue: 0.129, alpha: 1)
let cream = NSColor(srgbRed: 0.957, green: 0.957, blue: 0.910, alpha: 1)
let leaf = NSColor(srgbRed: 0.769, green: 0.851, blue: 0.659, alpha: 1)

func text(_ words: String, _ font: NSFont, _ color: NSColor, lineHeight: CGFloat) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = lineHeight
    return NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
}

func draw(_ card: Card, from folder: URL, to output: URL) throws {
    let file = folder.appending(path: card.picture + ".png")
    guard let picture = NSImage(contentsOf: file), let pixels = picture.representations.first,
          let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 3,
                                        hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32) else { throw CocoaError(.fileReadUnknown) }
    canvas.size = size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    NSGraphicsContext.current?.imageInterpolation = .high
    let bounds = NSRect(origin: .zero, size: size)
    NSGradient(starting: card.isDark ? night : forest, ending: card.isDark ? NSColor(srgbRed: 0.04, green: 0.09, blue: 0.08, alpha: 1) : night)?.draw(in: bounds, angle: -60)

    let height = card.width * CGFloat(pixels.pixelsHigh) / CGFloat(pixels.pixelsWide)
    let window = NSRect(x: size.width - card.width - 72, y: (size.height - height) / 2, width: card.width, height: height)
    let shape = NSBezierPath(roundedRect: window, xRadius: 18, yRadius: 18)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.45)
    shadow.shadowBlurRadius = 48
    shadow.shadowOffset = NSSize(width: 0, height: -18)
    shadow.set()
    NSColor.windowBackgroundColor.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    picture.draw(in: window, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    NSGraphicsContext.restoreGraphicsState()

    let column = NSRect(x: 80, y: 0, width: window.minX - 80 - 56, height: size.height)
    let headline = text(card.headline, .systemFont(ofSize: 58, weight: .bold), cream, lineHeight: 0.98)
    let detail = text(card.detail, .systemFont(ofSize: 25, weight: .regular), leaf, lineHeight: 1.12)
    let headlineSize = headline.boundingRect(with: column.size, options: .usesLineFragmentOrigin).size
    let detailSize = detail.boundingRect(with: column.size, options: .usesLineFragmentOrigin).size
    guard abs(headline.size().height - headlineSize.height) < 1 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "the headline of \(card.name) does not fit"]) }
    let top = (size.height + headlineSize.height + 26 + detailSize.height) / 2
    headline.draw(with: NSRect(x: column.minX, y: top - headlineSize.height, width: column.width, height: headlineSize.height), options: .usesLineFragmentOrigin)
    detail.draw(with: NSRect(x: column.minX, y: top - headlineSize.height - 26 - detailSize.height, width: column.width, height: detailSize.height), options: .usesLineFragmentOrigin)

    // The canvas has no transparency, which the store refuses.
    guard let png = canvas.converting(to: .sRGB, renderingIntent: .default)?.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: output.appending(path: card.name + ".png"))
    print("wrote \(card.name).png")
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: store_gallery <folder with the pictures> <folder for the cards>\n".utf8))
    exit(2)
}
do {
    let output = URL(filePath: arguments[2], directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for card in cards { try draw(card, from: URL(filePath: arguments[1], directoryHint: .isDirectory), to: output) }
} catch {
    FileHandle.standardError.write(Data("store_gallery: \(error)\n".utf8))
    exit(1)
}
