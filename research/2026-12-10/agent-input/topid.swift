// Spike: events sent straight to one process (CGEvent.postToPid), as a background agent does.
import CoreGraphics
import Foundation
guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]) else { exit(2) }
let types: [(String, CGEventType)] = [("keyDown", .keyDown), ("scroll", .scrollWheel)]
func read(_ s: CGEventSourceStateID) -> [UInt32] { types.map { CGEventSource.counterForEventType(s, eventType: $0.1) } }
for round in 1...3 {
    let h0 = read(.hidSystemState), c0 = read(.combinedSessionState)
    for _ in 0..<10 {
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)?.postToPid(pid)
        CGEvent(keyboardEventSource: nil, virtualKey: 90, keyDown: true)?.postToPid(pid)
        CGEvent(keyboardEventSource: nil, virtualKey: 90, keyDown: false)?.postToPid(pid)
    }
    usleep(1_500_000)
    let h1 = read(.hidSystemState), c1 = read(.combinedSessionState)
    print("round \(round): 10 scroll + 10 key postToPid   hid: key=\(h1[0] &- h0[0]) scroll=\(h1[1] &- h0[1])   combined: key=\(c1[0] &- c0[0]) scroll=\(c1[1] &- c0[1])")
}
