// Finds a window, moves the pointer, clicks and presses keys on the desktop of a CI machine. Used by script/desktop_check.sh only.
//
//   pointer window <app name>                prints "x y width height" of its frontmost window
//   pointer windows <app name>               prints how many ordinary windows it has on the screen
//   pointer front                            prints the name of the app whose ordinary window is in front of all others
//   pointer panel <app name>                 the same for a window in front of the ordinary ones: a dialog of macOS, the action panel
//   pointer text <picture> <words> [<x>]    prints "x y start" of these words in a picture of the whole screen: their middle, and where they start;
//                                           left out is what starts within 60 points of x, the column of a menu that is looked past
//   pointer move <x> <y> | click <x> <y> | right-click <x> <y> | key <code> | chord <code> <cmd+shift>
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

/// The windows on the screen, the frontmost first. Layer 0 is that of ordinary windows and leaves out the desktop, menus and panels.
func windows(arePanels: Bool = false) -> [(app: String, frame: CGRect)] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.compactMap { window in
        guard let app = window[kCGWindowOwnerName as String] as? String, (window[kCGWindowLayer as String] as? Int == 0) != arePanels,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds), rect.height > 100 else { return nil }
        return (app, rect)
    }
}

func windows(of app: String, arePanels: Bool = false) -> [CGRect] { windows(arePanels: arePanels).filter { $0.app == app }.map(\.frame) }

/// The middle of some words in a picture of the screen, in the picture's pixels from its top left corner. A line that is nothing but the words comes
/// before one that holds them, so "Allow" is not found in "Don't Allow". `column` leaves out what starts there, from 0 to 1: an entry of a submenu,
/// which opens on either side, can have the name of one in the menu it belongs to.
func place(of words: String, in picture: CGImage, outside column: ClosedRange<Double>) throws -> (middle: CGPoint, start: Double)? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: picture).perform([request])
    let lines = (request.results ?? []).filter { !column.contains($0.boundingBox.minX) }.compactMap { $0.topCandidates(1).first }
    guard let line = lines.first(where: { $0.string == words }) ?? lines.first(where: { $0.string.contains(words) }),
          let range = line.string.range(of: words), let box = try line.boundingBox(for: range)?.boundingBox else { return nil }
    return (CGPoint(x: box.midX * Double(picture.width), y: (1 - box.midY) * Double(picture.height)), box.minX * Double(picture.width))
}

func usage() -> Never {
    fputs("pointer: window <app>, windows <app>, front, panel <app>, text <picture> <words> [<x>], move <x> <y>, click <x> <y>, right-click <x> <y>, key <code> or chord <code> <modifiers>\n", stderr)
    exit(2)
}

let words = Array(CommandLine.arguments.dropFirst())
let numbers = words.dropFirst().compactMap { Double($0) }

switch words.first {
case "window" where words.count == 2, "panel" where words.count == 2:
    guard let rect = windows(of: words[1], arePanels: words[0] == "panel").first else {
        fputs("pointer: \(words[1]) has no window\n", stderr)
        exit(1)
    }
    print(Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height))
case "windows" where words.count == 2:
    print(windows(of: words[1]).count)
case "front" where words.count == 1:
    print(windows().first?.app ?? "nothing")
case "text" where words.count == 3 || words.count == 4 && numbers.count == 1:
    let screen = Double(CGDisplayBounds(CGMainDisplayID()).width)
    // Without a column, one that is not on the screen.
    let column: Double = numbers.first ?? -1000
    let passedOver: ClosedRange<Double> = ((column - 60) / screen)...((column + 60) / screen)
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: words[1]) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let found = try place(of: words[2], in: picture, outside: passedOver) else {
        fputs("pointer: no \"\(words[2])\" in \(words[1])\n", stderr)
        exit(1)
    }
    // The picture has the pixels of the screen, and a click goes to a point.
    let scale = Double(picture.width) / screen
    print(Int(found.middle.x / scale), Int(found.middle.y / scale), Int(found.start / scale))
case "move" where numbers.count == 2:
    mouse(.mouseMoved, CGPoint(x: numbers[0], y: numbers[1]), .left)
case "click" where numbers.count == 2:
    let point = CGPoint(x: numbers[0], y: numbers[1])
    mouse(.mouseMoved, point, .left)
    mouse(.leftMouseDown, point, .left)
    mouse(.leftMouseUp, point, .left)
case "double-click" where numbers.count == 2:
    let point = CGPoint(x: numbers[0], y: numbers[1])
    mouse(.mouseMoved, point, .left)
    for state in [1, 2] {
        for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(state))
            event?.post(tap: .cghidEventTap)
            usleep(40_000)
        }
    }
case "type" where words.count == 2:
    for character in words[1] {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: isDown)
            var units = Array(String(character).utf16)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
            post(event)
        }
    }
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
