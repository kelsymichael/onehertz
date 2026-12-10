// Spike: do events posted by software stay out of CGEventSource's .hidSystemState counters?
// Posts harmless events (zero-delta scroll, F20 key) through every source/tap pair and
// prints how far each state's counter moved. Writes nothing.
import CoreGraphics
import Foundation
import ApplicationServices

let types: [(String, CGEventType)] = [("keyDown", .keyDown), ("scroll", .scrollWheel),
                                      ("leftDown", .leftMouseDown), ("moved", .mouseMoved)]

func read(_ state: CGEventSourceStateID) -> [UInt32] {
    types.map { CGEventSource.counterForEventType(state, eventType: $0.1) }
}
func delta(_ a: [UInt32], _ b: [UInt32]) -> String {
    zip(types, zip(a, b)).map { "\($0.0)=\($1.1 &- $1.0)" }.joined(separator: " ")
}

print("AXIsProcessTrusted: \(AXIsProcessTrusted())  CGPreflightPostEventAccess: \(CGPreflightPostEventAccess())")

let sources: [(String, CGEventSource?)] = [
    ("nil", nil),
    ("hidSystemState", CGEventSource(stateID: .hidSystemState)),
    ("combinedSessionState", CGEventSource(stateID: .combinedSessionState)),
    ("privateState", CGEventSource(stateID: .privateState)),
]
let taps: [(String, CGEventTapLocation)] = [
    ("cghidEventTap", .cghidEventTap), ("cgSessionEventTap", .cgSessionEventTap),
    ("cgAnnotatedSessionEventTap", .cgAnnotatedSessionEventTap),
]
let n = 10

// Baseline: what the person does in the same span with nothing posted.
do {
    let h0 = read(.hidSystemState), c0 = read(.combinedSessionState)
    usleep(1_500_000)
    print("baseline 0.4 s, nothing posted   hid: \(delta(h0, read(.hidSystemState)))   combined: \(delta(c0, read(.combinedSessionState)))")
}

for kind in ["scroll", "key"] {
    for (sourceName, source) in sources {
        for (tapName, tap) in taps {
            let h0 = read(.hidSystemState), c0 = read(.combinedSessionState)
            for _ in 0..<n {
                if kind == "scroll" {
                    CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)?.post(tap: tap)
                } else {
                    CGEvent(keyboardEventSource: source, virtualKey: 90, keyDown: true)?.post(tap: tap)   // F20
                    CGEvent(keyboardEventSource: source, virtualKey: 90, keyDown: false)?.post(tap: tap)
                }
            }
            usleep(1_500_000)
            let h1 = read(.hidSystemState), c1 = read(.combinedSessionState)
            print("\(n) \(kind) source=\(sourceName) tap=\(tapName)\n    hid: \(delta(h0, h1))\n    combined: \(delta(c0, c1))")
        }
    }
}
