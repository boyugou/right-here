// Finds a window, moves the pointer, clicks and presses keys on the desktop of a CI machine. Used by script/desktop_check.sh only.
//
//   pointer window <app name>                prints "x y width height" of its frontmost window
//   pointer panel <app name>                 the same for a window in front of the ordinary ones: a dialog of macOS, the action panel
//   pointer click <x> <y> | right-click <x> <y> | key <code> | chord <code> <cmd+shift>
import CoreGraphics
import Foundation

let environment = ProcessInfo.processInfo.environment
guard environment["GITHUB_ACTIONS"] == "true", environment["RUNNER_ENVIRONMENT"] == "github-hosted" else {
    fputs("pointer: only on a machine that GitHub hosts\n", stderr)
    exit(2)
}

func post(_ event: CGEvent?) {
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

func usage() -> Never {
    fputs("pointer: window <app>, panel <app>, click <x> <y>, right-click <x> <y>, key <code> or chord <code> <modifiers>\n", stderr)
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
    let names: [String: CGEventFlags] = ["cmd": .maskCommand, "shift": .maskShift, "alt": .maskAlternate, "ctrl": .maskControl]
    let flags = words[2].split(separator: "+").compactMap { names[String($0)] }.reduce(into: CGEventFlags()) { $0.insert($1) }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(numbers[0]), keyDown: down)
        event?.flags = flags
        post(event)
    }
default:
    usage()
}
