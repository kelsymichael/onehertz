// Spike: what does each input event say about who made it? Tallies events by type, the
// posting process id (0 = hardware) and source state id, from a listen-only event tap and
// from an NSEvent global monitor (mouse and scroll only: no permission). Reads no key
// codes and no positions. usage: tap <new output file> <seconds>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count == 3, let seconds = Double(args[2]), !args[1].isEmpty else {
    FileHandle.standardError.write(Data("usage: tap <new output file> <seconds>\n".utf8)); exit(2)
}
let fd = open(args[1], O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o644)
guard fd >= 0 else { FileHandle.standardError.write(Data("cannot create \(args[1])\n".utf8)); exit(1) }
let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func say(_ s: String) { out.write(Data((s + "\n").utf8)) }

nonisolated(unsafe) var tally: [String: Int] = [:]
func name(_ t: CGEventType) -> String {
    switch t { case .keyDown: "keyDown"; case .leftMouseDown: "leftDown"; case .rightMouseDown: "rightDown"
               case .scrollWheel: "scroll"; default: "type\(t.rawValue)" }
}
func note(_ via: String, _ e: CGEvent) {
    let pid = e.getIntegerValueField(.eventSourceUnixProcessID)
    let state = e.getIntegerValueField(.eventSourceStateID)
    tally["\(via) \(name(e.type)) pid=\(pid == 0 ? "0" : "posted") state=\(state)", default: 0] += 1
}

say("CGPreflightListenEventAccess: \(CGPreflightListenEventAccess())  AXIsProcessTrusted: \(AXIsProcessTrusted())")
let mask: CGEventMask = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
    .reduce(0) { $0 | (1 << CGEventMask($1.rawValue)) }
let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                             eventsOfInterest: mask, callback: { _, _, e, _ in note("tap", e); return Unmanaged.passUnretained(e) },
                             userInfo: nil)
say("event tap created: \(port != nil)")
if let port {
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { e in
    if let c = e.cgEvent { note("monitor", c) }
}
say("global monitor created: \(monitor != nil)")
let start = Date()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    let t = Date().timeIntervalSince(start)
    if !tally.isEmpty {
        say(String(format: "%6.1f  ", t) + tally.sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" }.joined(separator: " | "))
        tally = [:]
    }
    if t >= seconds { exit(0) }
}
app.run()
