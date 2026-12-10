// Spike: what can an app with no grants of its own learn about input, and what is it asked for?
// usage (through `open --args`): <new output file> <seconds> monitor|mousetap|keytap
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count == 4, let seconds = Double(args[2]), !args[1].isEmpty else { exit(2) }
let fd = open(args[1], O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o644)
guard fd >= 0 else { exit(1) }
let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func say(_ s: String) { out.write(Data((s + "\n").utf8)) }

nonisolated(unsafe) var tally: [String: Int] = [:]
func note(_ via: String, _ e: CGEvent) {
    let pid = e.getIntegerValueField(.eventSourceUnixProcessID)
    tally["\(via) type\(e.type.rawValue) \(pid == 0 ? "hardware" : "posted")", default: 0] += 1
}
say("mode \(args[3])  bundle \(Bundle.main.bundleIdentifier ?? "none")")
say("before: CGPreflightListenEventAccess \(CGPreflightListenEventAccess())  AXIsProcessTrusted \(AXIsProcessTrusted())")

func mask(_ types: [CGEventType]) -> CGEventMask { types.reduce(0) { $0 | (1 << CGEventMask($1.rawValue)) } }
let wanted: [CGEventType]? = switch args[3] {
case "mousetap": [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
case "keytap": [.keyDown]
default: nil
}
if let wanted {
    let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                 eventsOfInterest: mask(wanted),
                                 callback: { _, _, e, _ in note("tap", e); return Unmanaged.passUnretained(e) }, userInfo: nil)
    say("tap created: \(port != nil)")
    if let port { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes) }
    say("after tap: CGPreflightListenEventAccess \(CGPreflightListenEventAccess())")
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let monitor = NSEvent.addGlobalMonitorForEvents(
    matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]) { e in
    if let c = e.cgEvent { note("monitor", c) }
}
say("global monitor created: \(monitor != nil)")
let start = Date()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    let t = Date().timeIntervalSince(start)
    if !tally.isEmpty {
        say(String(format: "%5.1f  ", t) + tally.sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" }.joined(separator: " | "))
        tally = [:]
    }
    if t >= seconds { say("end"); exit(0) }
}
app.run()
