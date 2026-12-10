import AppKit
import Foundation
import Testing
@testable import OneHertzCore

// MARK: Window titles in the log

private func sample(_ frame: Int = 0, app: String? = "com.example.editor", name: String? = "Editor",
                    idle: Double = 0.5, title: String? = nil) -> ContextSample {
    ContextSample(frame: frame, t: Double(frame), wall: Date(timeIntervalSince1970: 1_767_323_045.25 + Double(frame)),
                  repeated: false, app: app, appName: name, idle: idle, keys: 1, clicks: 0, scrolls: 0,
                  changed: 100, title: title)
}

private func lines(of url: URL) throws -> [[String: Any]] {
    try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        .map { try #require(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
}

@Test func aTitleIsWrittenWhenThereIsOneAndLeftOutWhenNot() throws {
    let url = try Fixtures.newFolder().appendingPathComponent("context.jsonl")
    let log = try ContextLog(url: url)
    try log.append(sample(0))
    try log.append(sample(1, title: "Menubar UI"))
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.split(separator: "\n").first?.contains("title") == false)
    let decoded = try lines(of: url)
    #expect(decoded[0]["title"] == nil)
    #expect(decoded[1]["title"] as? String == "Menubar UI")
}

/// A line written before titles were logged (and before change was measured) still reads.
@Test func aLineFromBeforeTitlesStillDecodes() throws {
    let old = #"{"app":"com.example.editor","appName":"Editor","clicks":0,"frame":7,"idle":1.5,"keys":2,"repeated":false,"scrolls":0,"t":7,"wall":"2026-01-02T03:04:05.250Z"}"#
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(decoder.singleValueContainer().decode(String.self))
    }
    let decoded = try decoder.decode(ContextSample.self, from: Data(old.utf8))
    #expect(decoded.frame == 7 && decoded.appName == "Editor" && decoded.title == nil && decoded.changed == nil)
    #expect(SessionContext(samples: [decoded]).line == "Editor")
}

/// The title comes from the frontmost app's process, trimmed, no longer than the limit.
@Test func theFrontWindowTitleIsAskedOfTheFrontAppAndCleaned() throws {
    final class Asked: @unchecked Sendable {
        var pids: [pid_t] = []
        var answer: String?
    }
    let asked = Asked()
    let log = try ContextLog(url: try Fixtures.newFolder().appendingPathComponent("context.jsonl"), titles: true,
                             count: { _ in 0 }, frontWindowTitle: { pid in asked.pids.append(pid); return asked.answer })
    let me = NSRunningApplication.current

    asked.answer = "  Menubar UI — onehertz\n"
    #expect(log.sample(frame: 0, at: 0, repeated: false, front: me).title == "Menubar UI — onehertz")
    #expect(asked.pids == [me.processIdentifier])

    asked.answer = String(repeating: "é", count: 150) + " " + String(repeating: "x", count: 150)
    let long = try #require(log.sample(frame: 1, at: 1, repeated: false, front: me).title)
    #expect(long.count == ContextLog.titleLimit && long.hasPrefix("éé") && long.hasSuffix("xx"))

    // Cut just after a space: the trailing space goes too.
    asked.answer = String(repeating: "a", count: 199) + " tail"
    #expect(log.sample(frame: 2, at: 2, repeated: false, front: me).title == String(repeating: "a", count: 199))

    for empty in [" \n\t", "", nil] as [String?] {
        asked.answer = empty
        #expect(log.sample(frame: 3, at: 3, repeated: false, front: me).title == nil)
    }

    // No frontmost app: nothing to ask.
    asked.pids = []
    asked.answer = "Somewhere"
    #expect(log.sample(frame: 4, at: 4, repeated: false, front: nil).title == nil)
    #expect(asked.pids.isEmpty)
}

/// A repeated frame (the screen did not change) of the same app keeps the title last read,
/// without asking the window server again; a fresh frame or another app asks.
@Test func aRepeatedFrameOfTheSameAppKeepsTheLastTitle() throws {
    final class Asked: @unchecked Sendable {
        var count = 0
        var answer: String?
    }
    let asked = Asked()
    let log = try ContextLog(url: try Fixtures.newFolder().appendingPathComponent("context.jsonl"), titles: true,
                             count: { _ in 0 }, frontWindowTitle: { _ in asked.count += 1; return asked.answer })
    let me = NSRunningApplication.current

    asked.answer = "First"
    #expect(log.sample(frame: 0, at: 0, repeated: true, front: me).title == "First")
    #expect(asked.count == 1)
    asked.answer = "Second"
    #expect(log.sample(frame: 1, at: 1, repeated: true, front: me).title == "First")
    #expect(asked.count == 1)
    #expect(log.sample(frame: 2, at: 2, repeated: false, front: me).title == "Second")
    #expect(asked.count == 2)

    // Another app in front is asked even on a repeat.
    let other = try #require(NSWorkspace.shared.runningApplications.first { $0.processIdentifier != me.processIdentifier })
    asked.answer = "Other"
    #expect(log.sample(frame: 3, at: 3, repeated: true, front: other).title == "Other")
    #expect(asked.count == 3)
}

@Test func withTitlesOffNoTitleIsAskedOrWritten() throws {
    final class Asked: @unchecked Sendable { var count = 0 }
    let asked = Asked()
    let url = try Fixtures.newFolder().appendingPathComponent("context.jsonl")
    let log = try ContextLog(url: url, titles: false, count: { _ in 0 },
                             frontWindowTitle: { _ in asked.count += 1; return "Private" })
    try log.append(log.sample(frame: 0, at: 0, repeated: false, front: NSRunningApplication.current))
    #expect(asked.count == 0)
    #expect(try lines(of: url)[0]["title"] == nil)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(!text.contains("Private"))
}

@Test func recordingsLogWindowTitlesUnlessTurnedOff() {
    #expect(ScreenRecorder.Options().logsWindowTitles)
}

// MARK: Summing a session

private let figma = (id: "com.figma.Desktop", name: "Figma")
private let xcode = (id: "com.apple.dt.Xcode", name: "Xcode")
private let safari = (id: "com.apple.Safari", name: "Safari")
private let finder = (id: "com.apple.finder", name: "Finder")

private func samples(_ count: Int, _ app: (id: String, name: String), idle: Double = 0.5, title: String? = nil) -> [ContextSample] {
    (0..<count).map { sample($0, app: app.id, name: app.name, idle: idle, title: title) }
}

/// The lock screen, OneHertz itself and time away from the desk are not what a session was
/// about. Away starts at two minutes without input, like `TimeAway`.
@Test func aSessionCountsTheAppsInFrontWhileSomeoneWasThere() {
    let all = samples(3, figma, title: "Menubar UI")
        + samples(1, figma, title: "Icons")
        + samples(1, figma)
        + samples(4, xcode, title: "ContextLog.swift")
        + samples(1, xcode)
        + samples(2, safari, title: "Release notes")
        + samples(1, finder, idle: 119.9)
        + samples(600, finder, idle: 120)
        + samples(900, finder, idle: 1800, title: "Downloads")
        + samples(400, (TimeAway.lockScreenApp, "loginwindow"))
        + samples(30, ("design.kelsy.onehertz.dev", "OneHertz Dev"), title: "OneHertz")
        + samples(30, ("design.kelsy.onehertz", "OneHertz"))
    let context = SessionContext(samples: all)

    // Figma and Xcode tie at five seconds: by name.
    #expect(context.apps == [
        .init(name: "Figma", bundleID: figma.id, seconds: 5),
        .init(name: "Xcode", bundleID: xcode.id, seconds: 5),
        .init(name: "Safari", bundleID: safari.id, seconds: 2),
        .init(name: "Finder", bundleID: finder.id, seconds: 1),
    ])
    #expect(context.windows == [
        .init(app: "Xcode", title: "ContextLog.swift", seconds: 4),
        .init(app: "Figma", title: "Menubar UI", seconds: 3),
        .init(app: "Safari", title: "Release notes", seconds: 2),
        .init(app: "Figma", title: "Icons", seconds: 1),
    ])
    #expect(context.seconds == 13)
    // The top app's own most-used title, not the session's.
    #expect(context.line == "Figma · Menubar UI")
    #expect(context.shareableLine == "Figma, Xcode, Safari")
}

/// With the recording's measured time away, a stretch without input but with the screen
/// moving (a render being watched) still counts, and only the measured spans are left out,
/// as the share copies leave them out. Without it, two minutes of idle stands in.
@Test func aSessionLeavesOutTheMeasuredTimeAwayNotJustIdle() {
    let blender = (id: "org.blenderfoundation.blender", name: "Blender")
    // 0-9 Xcode with input; 10-609 Blender with no input while a render moves; 610-1209
    // Finder, walked away.
    var all: [ContextSample] = (0..<10).map { sample($0, app: xcode.id, name: xcode.name) }
    all += (10..<610).map { sample($0, app: blender.id, name: blender.name, idle: Double($0 - 9), title: "Render") }
    all += (610..<1210).map { sample($0, app: finder.id, name: finder.name, idle: Double($0 - 9)) }

    let measured = SessionContext(samples: all, away: TimeAway(spans: [610..<1210]))
    #expect(measured.apps.map(\.name) == ["Blender", "Xcode"])
    #expect(measured.apps.first?.seconds == 600)
    #expect(measured.seconds == 610)
    #expect(measured.line == "Blender · Render")

    // Idle 1 to 119 s counts; from 120 s on it does not.
    let rough = SessionContext(samples: all)
    #expect(rough.apps.map(\.seconds) == [119, 10])
}

@Test func sessionLinesWithoutTitlesOrWithoutAnything() {
    let untitled = SessionContext(samples: samples(5, xcode) + samples(2, safari, title: "Docs"))
    #expect(untitled.line == "Xcode")
    #expect(untitled.shareableLine == "Xcode, Safari")

    // An app without a name goes by its bundle id; one without either is not counted.
    let unnamed = SessionContext(samples: [sample(0, app: "com.example.tool", name: nil), sample(1, app: nil, name: nil)])
    #expect(unnamed.apps == [.init(name: "com.example.tool", bundleID: "com.example.tool", seconds: 1)])
    #expect(unnamed.line == "com.example.tool")

    let nobody = SessionContext(samples: samples(300, finder, idle: 500) + samples(5, (TimeAway.lockScreenApp, "loginwindow")))
    #expect(nobody.apps.isEmpty && nobody.windows.isEmpty && nobody.seconds == 0)
    #expect(nobody.line == nil && nobody.shareableLine == nil)
    #expect(SessionContext(samples: []) == nobody)
}

// MARK: Reading a recording

/// A recording in progress ends in a partial line, and a recording from before titles has
/// none; both read. A folder without a log has no context.
@Test func aSessionIsReadFromItsContextLog() throws {
    let root = try Fixtures.newFolder()
    let written = root.appendingPathComponent("written.jsonl")
    let log = try ContextLog(url: written)
    for sample in samples(3, figma, title: "Menubar UI") + samples(2, xcode) { try log.append(sample) }
    let old = #"{"app":"com.apple.Safari","appName":"Safari","clicks":0,"frame":9,"idle":0.2,"keys":2,"repeated":false,"scrolls":0,"t":9,"wall":"2026-01-02T03:04:14.250Z"}"#
    let partial = #"{"app":"com.apple.Safari","appName":"Saf"#
    var data = try Data(contentsOf: written)
    data.append(Data((old + "\n" + partial).utf8))

    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try data.write(to: folder.context, options: .withoutOverwriting)
    let context = try #require(try SessionContext.read(folder: folder))
    #expect(context.apps.map(\.name) == ["Figma", "Xcode", "Safari"])
    #expect(context.seconds == 6)
    #expect(context.line == "Figma · Menubar UI")

    let empty = SessionFolder(url: root.appendingPathComponent("no-context"))
    try empty.create()
    #expect(try SessionContext.read(folder: empty) == nil)
}

/// An hour of log, the length of a long recording's, counts every second.
@Test func anHourOfLogIsReadWhole() throws {
    let folder = SessionFolder(url: try Fixtures.newFolder().appendingPathComponent("session"))
    try folder.create()
    let log = try ContextLog(url: folder.context)
    let apps = [figma, xcode, safari, finder]
    for frame in 0..<3600 {
        let app = apps[(frame / 300) % apps.count]
        try log.append(sample(frame, app: app.id, name: app.name, idle: Double(frame % 200),
                              title: frame % 10 == 0 ? nil : "Window \(frame % 3)"))
    }
    let context = try #require(try SessionContext.read(folder: folder))
    // Idle runs 0 to 199 and repeats; 120 and over is away.
    #expect(context.seconds == 3600 * 120 / 200)
    #expect(context.apps.map(\.seconds).reduce(0, +) == context.seconds)
    #expect(context.apps.count == 4 && context.windows.count == 12)
}

// MARK: Which apps a recording used

private func context(_ apps: [(String, Int)]) -> SessionContext {
    var frame = 0
    var samples: [ContextSample] = []
    for (name, seconds) in apps {
        for _ in 0..<seconds {
            samples.append(sample(frame, app: "com.example.\(name.lowercased())", name: name))
            frame += 1
        }
    }
    return SessionContext(samples: samples)
}

@Test func anAppCountsAsUsedFromOneMinuteInFront() {
    #expect(SessionContext.usedSeconds == 60)
    // 59 s is out, 60 s is in; most time first.
    #expect(context([("Editor", 300), ("Browser", 60), ("Mail", 59)]).usedApps == ["Editor", "Browser"])
    #expect(context([("Browser", 60), ("Editor", 61)]).usedApps == ["Editor", "Browser"])
}

@Test func theAppInFrontTheLongestAlwaysCounts() {
    // A recording shorter than a minute still has its app, and only that one.
    #expect(context([("Editor", 30), ("Browser", 12)]).usedApps == ["Editor"])
    // So does a longer one spent hopping, where no app reaches the minute.
    #expect(context([("Editor", 50), ("Browser", 45), ("Mail", 40)]).usedApps == ["Editor"])
    #expect(SessionContext(apps: [], windows: [], seconds: 0).usedApps.isEmpty)
}

@Test func usedAppsAreNamesOnlyEachOnce() {
    // Two apps with one name (a release and a beta, say) are one name to a person.
    let twice = SessionContext(
        apps: [
            SessionContext.App(name: "Browser", bundleID: "com.example.browser", seconds: 200),
            SessionContext.App(name: "Browser", bundleID: "com.example.browser.beta", seconds: 100),
        ],
        windows: [SessionContext.Window(app: "Browser", title: "A private page", seconds: 200)], seconds: 300)
    #expect(twice.usedApps == ["Browser"])
}

// MARK: A pause in the log

@Test func aPauseIsLoggedOnTheFirstFrameAfterItAndNowhereElse() throws {
    let url = try Fixtures.newFolder().appendingPathComponent("context.jsonl")
    let log = try ContextLog(url: url)
    try log.record(frame: 0, at: 0, repeated: false)
    try log.record(frame: 1, at: 1, repeated: false, paused: 1234.5)
    try log.record(frame: 2, at: 2, repeated: false)
    let decoded = try lines(of: url)
    #expect(decoded[0]["paused"] == nil && decoded[2]["paused"] == nil)
    #expect(decoded[1]["paused"] as? Double == 1234.5)
    // The log with a pause in it still sums as before: the pause is no frame.
    let context = try #require(try SessionContext.read(folder: SessionFolder(url: url.deletingLastPathComponent())))
    #expect(context.seconds <= 3)
}
