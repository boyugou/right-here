// Finds a window, moves the pointer, clicks and presses keys on the desktop of a CI machine. Used by script/desktop_check.sh only.
//
//   pointer window <app name>                prints "x y width height" of its frontmost window
//   pointer panel <app name>                 the same for a window in front of the ordinary ones: a dialog of macOS, the action panel
//   pointer text <picture> <words>          prints "x y" of the middle of these words in a picture of the whole screen
//   pointer click <x> <y> | right-click <x> <y> | key <code> | chord <code> <cmd+shift>
import CoreGraphics
import Foundation
import ImageIO
import Vision

let environment = ProcessInfo.processInfo.environment
guard environment["GITHUB_ACTIONS"] == "true", environment["RUNNER_ENVIRONMENT"] == "github-hosted" else {
    fputs("pointer: only on a machine that GitHub hosts\n", stderr)
    exit(2)
}

/// Every event says which modifier keys are down. One that does not say it takes them from the event before: after Shift-Command-L each key was a Shift-Command
/// key, so that Escape and Return did nothing in the action panel and a C sent Finder to its Computer window (docs/decisions/0045).
func post(_ event: CGEvent?, _ modifiers: CGEventFlags = []) {
    event?.flags = modifiers
    event?.post(tap: .cghidEventTap)
    usleep(120_000)
}

func mouse(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton) {
    post(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button))
}

/// The frontmost window of an app. The list is in front-to-back order; layer 0 is that of ordinary windows and leaves out the desktop, menus and panels.
func frontWindow(of app: String, isPanel: Bool = false) -> CGRect? {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    for window in windows where window[kCGWindowOwnerName as String] as? String == app && (window[kCGWindowLayer as String] as? Int == 0) != isPanel {
        if let bounds = window[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds), rect.height > 100 {
            return rect
        }
    }
    return nil
}

/// The middle of some words in a picture of the screen, in the picture's pixels from its top left corner. A line that is nothing but the words comes
/// before one that holds them, so "Allow" is not found in "Don't Allow".
func place(of words: String, in picture: CGImage) throws -> CGPoint? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: picture).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }
    guard let line = lines.first(where: { $0.string == words }) ?? lines.first(where: { $0.string.contains(words) }),
          let range = line.string.range(of: words), let box = try line.boundingBox(for: range)?.boundingBox else { return nil }
    return CGPoint(x: box.midX * Double(picture.width), y: (1 - box.midY) * Double(picture.height))
}

func usage() -> Never {
    fputs("pointer: window <app>, panel <app>, text <picture> <words>, click <x> <y>, right-click <x> <y>, key <code> or chord <code> <modifiers>\n", stderr)
    exit(2)
}

let words = Array(CommandLine.arguments.dropFirst())
let numbers = words.dropFirst().compactMap { Double($0) }

switch words.first {
case "window" where words.count == 2, "panel" where words.count == 2:
    guard let rect = frontWindow(of: words[1], isPanel: words[0] == "panel") else {
        fputs("pointer: \(words[1]) has no window\n", stderr)
        exit(1)
    }
    print(Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height))
case "text" where words.count == 3:
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: words[1]) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let middle = try place(of: words[2], in: picture) else {
        fputs("pointer: no \"\(words[2])\" in \(words[1])\n", stderr)
        exit(1)
    }
    // The picture has the pixels of the screen, and a click goes to a point.
    let scale = Double(picture.width) / CGDisplayBounds(CGMainDisplayID()).width
    print(Int(middle.x / scale), Int(middle.y / scale))
case "click" where numbers.count == 2:
    let point = CGPoint(x: numbers[0], y: numbers[1])
    mouse(.mouseMoved, point, .left)
    mouse(.leftMouseDown, point, .left)
    mouse(.leftMouseUp, point, .left)
case "right-click" where numbers.count == 2:
    let point = CGPoint(x: numbers[0], y: numbers[1])
    mouse(.mouseMoved, point, .left)
    mouse(.rightMouseDown, point, .right)
    mouse(.rightMouseUp, point, .right)
case "key" where numbers.count == 1:
    let code = CGKeyCode(numbers[0])
    post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
    post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false))
case "chord" where words.count == 3 && numbers.count == 1:
    // As a person presses it: the modifier keys go down first and come up last.
    let modifiers: [String: (code: CGKeyCode, flag: CGEventFlags)] = ["cmd": (55, .maskCommand), "shift": (56, .maskShift), "alt": (58, .maskAlternate), "ctrl": (59, .maskControl)]
    let held = words[2].split(separator: "+").compactMap { modifiers[String($0)] }
    var down: CGEventFlags = []
    for key in held {
        down.insert(key.flag)
        post(CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: true), down)
    }
    for isDown in [true, false] { post(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(numbers[0]), keyDown: isDown), down) }
    for key in held.reversed() {
        down.remove(key.flag)
        post(CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: false), down)
    }
default:
    usage()
}
