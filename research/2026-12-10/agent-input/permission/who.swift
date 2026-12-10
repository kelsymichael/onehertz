// Spike: which processes post scroll and click events? Names only. usage: who <new output file> <seconds>
import AppKit
import CoreGraphics
import Darwin

let args = CommandLine.arguments
guard args.count == 3, let seconds = Double(args[2]), !args[1].isEmpty else { exit(2) }
let fd = open(args[1], O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o644)
guard fd >= 0 else { exit(1) }
let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
nonisolated(unsafe) var tally: [String: Int] = [:]
func name(_ pid: Int64) -> String {
    if pid == 0 { return "hardware" }
    var buffer = [CChar](repeating: 0, count: 256)
    proc_name(Int32(pid), &buffer, 256)
    let n = String(cString: buffer)
    return n.isEmpty ? "posted by a process that has exited" : "posted by \(n)"
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
_ = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { e in
    guard let c = e.cgEvent else { return }
    let phase = e.type == .scrollWheel ? " phase=\(e.phase.rawValue) momentum=\(e.momentumPhase.rawValue)" : ""
    tally["type\(c.type.rawValue) \(name(c.getIntegerValueField(.eventSourceUnixProcessID)))\(phase)", default: 0] += 1
}
let start = Date()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    if Date().timeIntervalSince(start) >= seconds {
        for (k, v) in tally.sorted(by: { $0.key < $1.key }) { out.write(Data("\(k) x\(v)\n".utf8)) }
        out.write(Data("end\n".utf8)); exit(0)
    }
}
app.run()
