// Spike: log both counter states twice a second while something else (a computer-use
// tool, a person) makes input. usage: monitor <new output file> <seconds>
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count == 3, let seconds = Double(args[2]), !args[1].isEmpty else {
    FileHandle.standardError.write(Data("usage: monitor <new output file> <seconds>\n".utf8)); exit(2)
}
let fd = open(args[1], O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o644)   // an existing path is an error
guard fd >= 0 else { FileHandle.standardError.write(Data("cannot create \(args[1])\n".utf8)); exit(1) }
let out = FileHandle(fileDescriptor: fd, closeOnDealloc: true)

let types: [(String, CGEventType)] = [("keyDown", .keyDown), ("leftDown", .leftMouseDown),
                                      ("rightDown", .rightMouseDown), ("scroll", .scrollWheel), ("moved", .mouseMoved)]
func read(_ s: CGEventSourceStateID) -> [UInt32] { types.map { CGEventSource.counterForEventType(s, eventType: $0.1) } }
let any = CGEventType(rawValue: ~0)!
var h = read(.hidSystemState), c = read(.combinedSessionState)
let start = Date()
out.write(Data("# t  hid deltas | combined deltas | idle hid, idle combined   (\(types.map(\.0).joined(separator: " ")))\n".utf8))
while Date().timeIntervalSince(start) < seconds {
    usleep(500_000)
    let h1 = read(.hidSystemState), c1 = read(.combinedSessionState)
    let dh = zip(h, h1).map { $1 &- $0 }, dc = zip(c, c1).map { $1 &- $0 }
    let ih = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any)
    let ic = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    if dh.contains(where: { $0 > 0 }) || dc.contains(where: { $0 > 0 }) {
        let line = String(format: "%6.1f  hid %@ | comb %@ | idle %.1f %.1f\n", Date().timeIntervalSince(start),
                          dh.map(String.init).joined(separator: " "), dc.map(String.init).joined(separator: " "), ih, ic)
        out.write(Data(line.utf8))
    }
    h = h1; c = c1
}
