// Posts 10 each of: a one-pixel scroll (down then up), an F20 key, a press of mouse button 6.
// usage: poster hid|session
import CoreGraphics
import Foundation
let tap: CGEventTapLocation = CommandLine.arguments.dropFirst().first == "session" ? .cgSessionEventTap : .cghidEventTap
let at = CGEvent(source: nil)?.location ?? .zero
for i in 0..<10 {
    CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: i % 2 == 0 ? 1 : -1, wheel2: 0, wheel3: 0)?.post(tap: tap)
    CGEvent(keyboardEventSource: nil, virtualKey: 90, keyDown: true)?.post(tap: tap)
    CGEvent(keyboardEventSource: nil, virtualKey: 90, keyDown: false)?.post(tap: tap)
    if let button = CGMouseButton(rawValue: 5) {
        CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: at, mouseButton: button)?.post(tap: tap)
        CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: at, mouseButton: button)?.post(tap: tap)
    }
    usleep(100_000)
}
