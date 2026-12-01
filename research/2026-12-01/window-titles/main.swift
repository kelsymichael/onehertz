// Throwaway timing harness for window titles and SessionContext (README.md beside it).
// Prints numbers only: never a title or an app name. Build it with the library's sources,
// from the repository root, into a new folder:
//
//   xcrun swiftc -O -swift-version 6 -module-name Bench -target arm64-apple-macos27.0 \
//     Sources/OneHertzCore/*.swift research/2026-12-01/window-titles/main.swift -o <new folder>/bench
//
// Usage: bench <new folder>. An existing folder is an error.
import AppKit
import Foundation

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)

func micros(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1e6 + Double(duration.components.attoseconds) / 1e12
}

func report(_ label: String, _ values: [Double]) {
    let sorted = values.sorted()
    func at(_ p: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
    print(String(format: "%@: n=%d median=%.1f us p99=%.1f us max=%.1f us", label, sorted.count, at(0.5), at(0.99), sorted.last ?? 0))
}

// MARK: Window titles

let clock = ContinuousClock()
let front = NSWorkspace.shared.frontmostApplication
let pid = front?.processIdentifier ?? getpid()
let windowCount = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?.count ?? -1
let named = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?
    .filter { ($0[kCGWindowName as String] as? String).map { !$0.isEmpty } ?? false }.count ?? -1
print("on-screen windows: \(windowCount), with a name: \(named) (0 means no Screen Recording permission for this process)")

var titleTimes: [Double] = []
var found = 0
for _ in 0..<1000 {
    let start = clock.now
    let title = ContextLog.frontWindowTitle(of: pid)
    titleTimes.append(micros(clock.now - start))
    if title != nil { found += 1 }
}
report("frontWindowTitle x1000 (title found \(found) times)", titleTimes)

// The whole per-frame sample, titles off and on.
for titles in [false, true] {
    let log = try ContextLog(url: out.appendingPathComponent("sample-\(titles).jsonl"), titles: titles)
    var times: [Double] = []
    for frame in 0..<1000 {
        let start = clock.now
        _ = log.sample(frame: frame, at: Double(frame), repeated: false)
        times.append(micros(clock.now - start))
    }
    report("ContextLog.sample titles=\(titles) x1000", times)
}

// MARK: SessionContext

let apps: [(String, String)] = (0..<8).map { ("com.example.app\($0)", "App \($0)") }
func writeLog(lines: Int, in folder: SessionFolder) throws {
    try folder.create()
    let log = try ContextLog(url: folder.context, titles: false)
    var sample = ContextSample(frame: 0, t: 0, wall: Date(timeIntervalSince1970: 1_767_323_045.25), repeated: false,
                               app: nil, appName: nil, idle: 0, keys: 0, clicks: 0, scrolls: 0)
    for frame in 0..<lines {
        let app = apps[(frame / 300) % apps.count]
        sample.frame = frame
        sample.t = Double(frame)
        sample.wall = Date(timeIntervalSince1970: 1_767_323_045.25 + Double(frame))
        sample.repeated = frame % 3 == 0
        sample.app = app.0
        sample.appName = app.1
        sample.idle = Double(frame % 400)
        sample.keys = frame % 7
        sample.clicks = frame % 2
        sample.changed = frame % 5 == 0 ? 0 : 12_000
        sample.title = frame % 10 == 0 ? nil : "Document \((frame / 60) % 30) — Project \(frame % 4)"
        try log.append(sample)
    }
}

let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
for lines in [3_600, 36_000] {
    let folder = SessionFolder(url: out.appendingPathComponent("lines-\(lines)"))
    try writeLog(lines: lines, in: folder)
    let bytes = (try FileManager.default.attributesOfItem(atPath: folder.context.path)[.size] as? Int) ?? 0
    var times: [Double] = []
    var result: SessionContext?
    for _ in 0..<20 {
        let start = clock.now
        result = try SessionContext.read(folder: folder)
        times.append(micros(clock.now - start))
    }
    print("lines=\(lines) bytes=\(bytes) apps=\(result?.apps.count ?? -1) windows=\(result?.windows.count ?? -1) seconds=\(result?.seconds ?? -1)")
    report("SessionContext.read \(lines) lines", times)

    // For comparison: decoding every line as a whole ContextSample.
    var full: [Double] = []
    for _ in 0..<5 {
        let start = clock.now
        let data = try Data(contentsOf: folder.context)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try iso.parse($0.singleValueContainer().decode(String.self)) }
        let samples = data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(ContextSample.self, from: $0) }
        _ = SessionContext(samples: samples)
        full.append(micros(clock.now - start))
    }
    report("whole ContextSample decode + summary \(lines) lines", full)
}

// MARK: Ways to decode, compared

struct Fields: Decodable {
    var app: String?
    var appName: String?
    var idle: Double
    var title: String?
}

for lines in [3_600, 36_000] {
    let folder = SessionFolder(url: out.appendingPathComponent("lines-\(lines)"))
    var perLine: [Double] = [], array: [Double] = [], serialization: [Double] = []
    for _ in 0..<10 {
        var start = clock.now
        let data = try Data(contentsOf: folder.context)
        let decoder = JSONDecoder()
        let a = data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Fields.self, from: $0) }
        perLine.append(micros(clock.now - start))

        start = clock.now
        let data2 = try Data(contentsOf: folder.context)
        var joined = Data([UInt8(ascii: "[")])
        joined.reserveCapacity(data2.count + 2)
        for (index, row) in data2.split(separator: UInt8(ascii: "\n")).enumerated() {
            if index > 0 { joined.append(UInt8(ascii: ",")) }
            joined.append(row)
        }
        joined.append(UInt8(ascii: "]"))
        let b = try JSONDecoder().decode([Fields].self, from: joined)
        array.append(micros(clock.now - start))

        start = clock.now
        let data3 = try Data(contentsOf: folder.context)
        var c = 0
        for row in data3.split(separator: UInt8(ascii: "\n")) {
            guard let object = try? JSONSerialization.jsonObject(with: row) as? [String: Any], object["idle"] is Double || object["idle"] is Int else { continue }
            _ = object["app"] as? String; _ = object["appName"] as? String; _ = object["title"] as? String
            c += 1
        }
        serialization.append(micros(clock.now - start))
        precondition(a.count == lines && b.count == lines && c == lines)
    }
    report("decode only, per line \(lines)", perLine)
    report("decode only, one array \(lines)", array)
    report("decode only, JSONSerialization \(lines)", serialization)
}
