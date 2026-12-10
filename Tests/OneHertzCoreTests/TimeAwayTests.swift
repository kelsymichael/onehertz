import AVFoundation
import CoreVideo
import Foundation
import Testing
@testable import OneHertzCore

// MARK: Screen change

/// A copy of `buffer` with a `size`-pixel white square at (`x`, `y`) in its luma plane.
private func withSquare(_ buffer: CVPixelBuffer, x: Int, y: Int, size: Int) -> CVPixelBuffer {
    let format = CVPixelBufferGetPixelFormatType(buffer)
    var created: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    CVPixelBufferCreate(nil, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), format, attributes, &created)
    let copy = created!
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    CVPixelBufferLockBaseAddress(copy, [])
    defer {
        CVPixelBufferUnlockBaseAddress(copy, [])
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
    }
    let tenBit = format == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
    for plane in 0..<2 {
        let from = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!
        let to = CVPixelBufferGetBaseAddressOfPlane(copy, plane)!
        let rowBytes = min(CVPixelBufferGetBytesPerRowOfPlane(buffer, plane), CVPixelBufferGetBytesPerRowOfPlane(copy, plane))
        for row in 0..<CVPixelBufferGetHeightOfPlane(copy, plane) {
            (to + row * CVPixelBufferGetBytesPerRowOfPlane(copy, plane))
                .copyMemory(from: from + row * CVPixelBufferGetBytesPerRowOfPlane(buffer, plane), byteCount: rowBytes)
        }
    }
    let luma = CVPixelBufferGetBaseAddressOfPlane(copy, 0)!
    let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(copy, 0)
    for row in y..<(y + size) {
        for column in x..<(x + size) {
            if tenBit {
                (luma + row * rowBytes).assumingMemoryBound(to: UInt16.self)[column] = 1023 << 6
            } else {
                (luma + row * rowBytes).assumingMemoryBound(to: UInt8.self)[column] = 235
            }
        }
    }
    return copy
}

/// A spinner-sized square changes about its own area; the same picture, or a shift in
/// brightness under compression noise, changes nothing.
@Test(arguments: [MasterProfile.main444Ten, .main])
func screenChangeCountsWhatMovedAndIgnoresNoise(profile: MasterProfile) throws {
    let grey = Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile)
    let same = Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile)
    #expect(ScreenChange.pixels(between: grey, and: same) == 0)

    // 40 × 40 on the 4-pixel grid: 10 × 10 samples, 16 pixels each.
    let square = withSquare(grey, x: 100, y: 100, size: 40)
    #expect(ScreenChange.pixels(between: grey, and: square) == 1600)
    #expect(ScreenChange.pixels(between: square, and: grey) == 1600)

    // 0.53 against 0.5 grey is about 8 of 255, under the 24 that counts.
    let brighter = Fixtures.flat(red: 0.53, green: 0.53, blue: 0.53, for: profile)
    #expect(ScreenChange.pixels(between: grey, and: brighter) == 0)
    let white = Fixtures.flat(red: 1, green: 1, blue: 1, for: profile)
    #expect(ScreenChange.pixels(between: grey, and: white) == Fixtures.width * Fixtures.height)

    let smaller = Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile, width: 320, height: 180)
    #expect(ScreenChange.pixels(between: grey, and: smaller) == nil)
}

/// The recorder keeps samples of the last frame, not the frame: each update measures against
/// the frame before and keeps the new one's samples, and a size change starts again.
@Test(arguments: [MasterProfile.main444Ten, .main])
func screenChangeSamplesFollowTheLastFrame(profile: MasterProfile) throws {
    let grey = Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile)
    let square = withSquare(grey, x: 100, y: 100, size: 40)
    var samples = ScreenChange.Samples()
    #expect(samples.update(with: grey) == nil)
    #expect(samples.update(with: square) == 1600)
    #expect(samples.update(with: square) == 0)
    #expect(samples.update(with: grey) == 1600)
    let smaller = Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile, width: 320, height: 180)
    #expect(samples.update(with: smaller) == nil)
    #expect(samples.update(with: smaller) == 0)
}

// MARK: The rule

private typealias Second = TimeAway.Second

private func seconds(_ runs: (count: Int, second: Second)...) -> [Second] {
    runs.flatMap { Array(repeating: $0.second, count: $0.count) }
}

private let working = Second(touched: true, screen: .changed)
private let still = Second(touched: false, screen: .still)
private let spinning = Second(touched: false, screen: .changed)

/// The 11-30 shape: ten minutes of work, twenty minutes away with the screen still, the Mac
/// locking itself, a few seconds of typing at the lock screen, then work again. All of the
/// time away is one span, from the last input to unlocking.
@Test func walkingAwayIsOneSpanFromTheLastInputToUnlocking() {
    let locked = Second(touched: false, locked: true, screen: .still)
    let unlocking = Second(touched: true, locked: true, screen: .changed)
    let frames = seconds((600, working), (1200, still), (396, locked), (3, unlocking), (6, working))
    let away = TimeAway.find(in: frames)
    #expect(away.spans == [600..<2199])
    #expect(away.marked == [600..<2199])
    #expect(away.skippedFrames == 1599)
    #expect(away.keptFrames(of: frames.count) == 606)
}

/// Nobody types, but something moves every second: an agent's spinner, a status line's
/// timer, a reply streaming in. That is watching, not being away, however long it lasts.
@Test func somethingMovingKeepsAStretchWithNoInput() {
    #expect(TimeAway.find(in: seconds((10, working), (3600, spinning), (10, working))).spans.isEmpty)

    // A render that shows progress every 15 seconds is still happening.
    var progress = seconds((10, working), (900, still), (10, working))
    for frame in stride(from: 10, to: 910, by: 15) { progress[frame] = spinning }
    #expect(TimeAway.find(in: progress).spans.isEmpty)
}

/// The menu-bar clock changes once a minute. On its own that is not something happening.
@Test func aChangeOnceAMinuteDoesNotCountAsActivity() {
    var frames = seconds((10, working), (900, still), (10, working))
    for frame in stride(from: 40, to: 910, by: 60) { frames[frame] = spinning }
    #expect(TimeAway.find(in: frames).spans == [10..<910])
}

@Test func aQuietStretchCountsFromTwoMinutes() {
    #expect(TimeAway.find(in: seconds((5, working), (119, still), (5, working))).spans.isEmpty)
    #expect(TimeAway.find(in: seconds((5, working), (120, still), (5, working))).spans == [5..<125])
    // Frames whose screen could not be read (a keyframe settling) do not break the stretch.
    var frames = seconds((5, working), (200, still), (5, working))
    for frame in stride(from: 5, to: 205, by: 60) { frames[frame].screen = .unknown }
    #expect(TimeAway.find(in: frames).spans == [5..<205])
    // A stretch that runs to the end of the recording counts too.
    #expect(TimeAway.find(in: seconds((5, working), (300, still))).spans == [5..<305])
}

/// Any locked time is left out, even a moment, but only long gaps get a hold.
@Test func lockedTimeIsAlwaysLeftOutButOnlyLongGapsAreMarked() {
    let locked = Second(touched: true, locked: true, screen: .changed)
    let away = TimeAway.find(in: seconds((30, working), (10, locked), (30, working)))
    #expect(away.spans == [30..<40])
    #expect(away.marked.isEmpty)
}

@Test func spansAreSortedAndMerged() {
    let away = TimeAway(spans: [300..<400, 0..<10, 5..<20, 20..<30, 50..<50])
    #expect(away.spans == [0..<30, 300..<400])
    #expect(away.skippedFrames == 130)
    #expect(away.keptFrames(of: 350) == 350 - 30 - 50)
    #expect(TimeAway.none.spans.isEmpty && TimeAway.none.keptFrames(of: 12) == 12)
}

// MARK: Reading a recording

private func contextLine(frame: Int, idle: Double, keys: Int = 0, app: String = "com.example.editor", changed: Int? = nil) -> String {
    var line = #"{"app":"\#(app)","clicks":0,"frame":\#(frame),"idle":\#(idle),"keys":\#(keys),"repeated":false,"scrolls":0,"t":\#(frame),"wall":"2026-01-02T03:04:05.250Z""#
    if let changed { line += #","changed":\#(changed)"# }
    return line + "}"
}

@Test func secondsComeFromTheContextLogAndFrameSizes() {
    typealias Size = TimeAway.FrameSize
    // 5120 × 2880: over 2,000 bytes is a change, in a recording that did not measure change.
    let pixels = 5120 * 2880
    let sizes = [Size(bytes: 900_000, isKeyframe: true)]
        + [4000, 900, 4000, 900, 4000, 900, 4000, 900, 4000].map { Size(bytes: $0, isKeyframe: false) }
    let log = [
        contextLine(frame: 0, idle: 0.4, keys: 3),
        contextLine(frame: 1, idle: 2),
        contextLine(frame: 2, idle: 3, app: TimeAway.lockScreenApp),
        // frame 3 is missing
        contextLine(frame: 4, idle: 5),
        contextLine(frame: 5, idle: 6),
        contextLine(frame: 6, idle: 7),
        contextLine(frame: 7, idle: 8),
        contextLine(frame: 8, idle: 9),
        contextLine(frame: 9, idle: 10, changed: 4000),
        "not json",
    ].joined(separator: "\n")
    let result = TimeAway.seconds(context: Data(log.utf8), frames: sizes, pixels: pixels)
    #expect(result.count == 10)
    #expect(result[0] == Second(touched: true, screen: .unknown))      // a keyframe
    #expect(result[1] == Second(touched: false, screen: .unknown))     // settling after it
    #expect(result[2] == Second(touched: false, locked: true, screen: .unknown))
    #expect(result[3] == Second(touched: true, screen: .unknown))      // not in the log
    #expect(result[5] == Second(touched: false, screen: .unknown))     // still settling, 4,000 bytes or not
    #expect(result[6] == Second(touched: false, screen: .still))       // 900 bytes
    #expect(result[7] == Second(touched: false, screen: .changed))     // 4,000 bytes
    #expect(result[8] == Second(touched: false, screen: .still))
    #expect(result[9] == Second(touched: false, screen: .changed))     // measured: 4,000 pixels

    // A measured frame is judged by its measurement, whatever its size.
    let measured = TimeAway.seconds(
        context: Data(contextLine(frame: 7, idle: 8, changed: 100).utf8),
        frames: sizes, pixels: pixels)
    #expect(measured[7] == Second(touched: false, screen: .still))
    #expect(TimeAway.changedBytes(pixels: pixels) == 2000)
    #expect(TimeAway.changedBytes(pixels: 640 * 360) == 800)
}

/// A real master and its log: a hundred seconds of work, then one picture for five minutes
/// with nobody there. A recording from before change was measured reads stillness from the
/// master's frame sizes; a newer one from its log, which here says the first 49 seconds after
/// the last input were still moving.
@Test(arguments: [false, true])
func aRecordingsTimeAwayIsReadFromItsLogAndMaster(measuredLive: Bool) async throws {
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    let profile = Fixtures.bestProfile
    try await Fixtures.master(at: (0..<400).map(Double.init), in: folder.url, profile: profile) { index in
        Fixtures.frame(min(index, 100), for: profile)
    }
    let log = (0..<400).map { frame in
        frame <= 100
            ? contextLine(frame: frame, idle: 0.2, keys: 2, changed: measuredLive ? 50_000 : nil)
            : contextLine(frame: frame, idle: Double(frame - 100), changed: measuredLive ? (frame < 150 ? 50_000 : 0) : nil)
    }.joined(separator: "\n") + "\n"
    try Data(log.utf8).write(to: folder.context, options: .withoutOverwriting)

    let away = try await TimeAway.measure(folder: folder)
    if measuredLive {
        #expect(away.spans == [150..<400])
    } else {
        // The encoder sharpens a new still picture over a frame or two, which reads as
        // change: the stretch starts a moment after the last input.
        let span = try #require(away.spans.first)
        #expect(away.spans.count == 1 && (101...105).contains(span.lowerBound) && span.upperBound == 400, "\(away.spans)")
    }

    // Without a log, nothing is away.
    let bare = SessionFolder(url: root.appendingPathComponent("bare"))
    try bare.create()
    try await Fixtures.master(at: [0, 1, 2], in: bare.url)
    #expect(try await TimeAway.measure(folder: bare) == .none)
}

// MARK: Share copies

/// A different grey for each frame, cycling, so any frame can be recognised in a copy.
private func level(_ index: Int) -> Double { 0.15 + 0.7 * Double(index % 40) / 40 }

private func steppedMaster(frames: Int, in folder: URL) async throws -> URL {
    let profile = Fixtures.bestProfile
    return try await Fixtures.master(at: (0..<frames).map(Double.init), in: folder, profile: profile) { index in
        let grey = level(index)
        return Fixtures.flat(red: grey, green: grey, blue: grey, for: profile)
    }
}

private func expectedLuma(_ index: Int) -> Double { 16 + 219 * level(index) }

/// The copy leaves the span out and holds the frame before it, darkened and marked, for one
/// second. The frames on either side are the master's own.
@Test func shareCopyLeavesOutTimeAwayAndHoldsTheFrameBefore() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await steppedMaster(frames: 300, in: folder)
    let away = TimeAway(spans: [100..<250])
    let copy = folder.appendingPathComponent("share.mp4")

    let result = try await ShareExporter.export(master: master, to: copy, preset: .init(height: 180), away: away)
    #expect(result.masterFrames == 300 && result.skippedFrames == 150 && result.holds == 1)
    #expect(result.frames == 150 + HoldFrame.frames)
    #expect(result.frames == ShareExporter.frames(from: 300, speed: .x60, away: away))

    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == 210)
    #expect(abs(pictures[99].luma - expectedLuma(99)) < 3)
    let hold = pictures[100..<160]
    #expect(hold.allSatisfy { abs($0.luma - hold.first!.luma) < 3 })
    #expect(abs(hold.first!.luma - expectedLuma(99)) > 5, "the hold is darkened and marked")
    #expect(abs(pictures[160].luma - expectedLuma(250)) < 3)
    #expect(abs(pictures[209].luma - expectedLuma(299)) < 3)
    #expect(RecordingLibrary.isCurrent(shareCopy: copy))
}

@Test func shareCopyMarksGapsAtTheStartAndEndAndCutsShortOnesWithoutAMark() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await steppedMaster(frames: 200, in: folder)
    let cases: [(String, TimeAway, ShareExporter.Speed, frames: Int, holds: Int, first: Int?)] = [
        // Away from the start: the hold shows the first frame after the gap, then that frame.
        ("start", TimeAway(spans: [0..<130]), .x60, 70 + 60, 1, nil),
        ("end", TimeAway(spans: [150..<200]), .x60, 150, 0, 0),
        ("end-long", TimeAway(spans: [60..<200]), .x60, 60 + 60, 1, 0),
        ("short", TimeAway(spans: [50..<80]), .x60, 170, 0, 0),
        ("all", TimeAway(spans: [0..<200]), .x60, 60, 1, nil),
        ("stepped", TimeAway(spans: [20..<170]), .x120, 25 + 60, 1, 0),
        ("none", .none, .x240, 50, 0, 0),
    ]
    for (name, away, speed, frames, holds, first) in cases {
        let copy = folder.appendingPathComponent("share-\(name).mp4")
        let result = try await ShareExporter.export(master: master, to: copy, preset: .init(height: 180, speed: speed), away: away)
        #expect(result.frames == frames && result.holds == holds, "\(name): \(result.frames) frames, \(result.holds) holds")
        #expect(ShareExporter.frames(from: 200, speed: speed, away: away) == frames, "\(name)")
        let pictures = try await Fixtures.pictures(of: copy)
        #expect(pictures.count == frames, "\(name)")
        if let first { #expect(abs(pictures[0].luma - expectedLuma(first)) < 3, "\(name)") }
        if name == "start" {
            #expect(abs(pictures[60].luma - expectedLuma(130)) < 3)
            #expect(abs(pictures[0].luma - expectedLuma(130)) > 5)
        }
    }
}

@Test func holdsSayHowLongTheGapWas() {
    #expect(HoldFrame.label(seconds: 89) == "+1 min")
    #expect(HoldFrame.label(seconds: 120) == "+2 min")
    #expect(HoldFrame.label(seconds: 1595) == "+27 min")
    #expect(HoldFrame.label(seconds: 3600) == "+1 h")
    #expect(HoldFrame.label(seconds: 3900) == "+1 h 5 min")
}

// MARK: The library

/// Share copies from before they left time away out are still on disk. They are never played
/// again and never replaced: the next copy gets the next name.
@Test func aShareCopyFromBeforeTimeAwayIsNeverPlayedAndNeverReplaced() async throws {
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try await Fixtures.master(at: [0, 1, 2], in: folder.url)
    let later = Date().addingTimeInterval(60)

    // A whole movie without the description, under a share copy's name.
    let old = folder.url.appendingPathComponent("share-1080p-60x.mp4")
    let bytes = try Data(contentsOf: folder.master)
    try bytes.write(to: old, options: .withoutOverwriting)
    #expect(RecordingLibrary.isComplete(movie: old) && !RecordingLibrary.isCurrent(shareCopy: old))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .standard) == nil)
    #expect(RecordingLibrary.recordings(in: root, now: later).first?.playable == [])

    // One made to keep every frame (`hz export --share --keep-away`) is not played either.
    let everything = RecordingLibrary.nextCopyURL(in: folder, kind: .standard)
    #expect(everything.lastPathComponent == "share-1080p-60x-2.mp4")
    _ = try await ShareExporter.export(master: folder.master, to: everything, preset: .init(height: 180),
                                       away: TimeAway(spans: [0..<2]), keepAll: true)
    #expect(RecordingLibrary.isComplete(movie: everything) && !RecordingLibrary.isCurrent(shareCopy: everything))
    #expect(try await Fixtures.pictures(of: everything).count == 3)

    let next = RecordingLibrary.nextCopyURL(in: folder, kind: .standard)
    #expect(next.lastPathComponent == "share-1080p-60x-3.mp4")
    _ = try await ShareExporter.export(master: folder.master, to: next, preset: .init(height: 180))
    #expect(RecordingLibrary.isCurrent(shareCopy: next))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .standard) == next)
    #expect(try Data(contentsOf: old) == bytes)
}

/// The menu and the row name a share copy by how long it plays once time away is out.
@Test func copiesAreLabelledByHowLongTheyPlayWithoutTheTimeAway() {
    typealias Kind = RecordingLibrary.Copy.Kind
    let away = TimeAway(spans: [600..<2195])
    #expect(Kind.share(speed: .x60, height: 1080).seconds(masterFrames: 2201, away: away) == Double(606 + 60) / 60)
    #expect(Kind.share(speed: .x120, height: 1080).seconds(masterFrames: 2201, away: away) == Double(303 + 60) / 60)
    #expect(Kind.original(framesPerSecond: 60).seconds(masterFrames: 2201, away: away) == 2201.0 / 60)

    let items = CopyMenu(masterFrames: 2201, away: away).sections.flatMap(\.items)
    #expect(items.map(\.title) == [
        "11 s · 60×", "6 s · 120×", "4 s · 240×", "2 s · 480×",
        "37 s · Original (60 fps)", "18 s · Original (120 fps)",
    ])
}

@Test func contextLogWritesTheChangeWhenItWasMeasured() throws {
    let url = try Fixtures.newFolder().appendingPathComponent("context.jsonl")
    let log = try ContextLog(url: url)
    var sample = ContextSample(frame: 0, t: 0, wall: Date(timeIntervalSince1970: 1_767_323_045.25), repeated: false,
                               app: nil, appName: nil, idle: 3, keys: 0, clicks: 0, scrolls: 0)
    try log.append(sample)
    sample.frame = 1
    sample.changed = 1600
    try log.append(sample)
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    let decoded = try lines.map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    #expect(decoded[0]["changed"] == nil)
    #expect(decoded[1]["changed"] as? Int == 1600)
}

// MARK: Several recordings in one copy

/// A master of `frames` flat frames whose grey says which recording and which frame.
private func sessionMaster(_ base: Double, frames: Int, width: Int = Fixtures.width, height: Int = Fixtures.height) async throws -> URL {
    let profile = Fixtures.bestProfile
    return try await Fixtures.master(
        at: (0..<frames).map(Double.init), in: try Fixtures.newFolder(), profile: profile, width: width, height: height
    ) { _ in Fixtures.flat(red: base, green: base, blue: base, for: profile, width: width, height: height) }
}

/// One movie, the recordings in the order given, a straight cut at each join.
@Test func severalRecordingsBecomeOneCopyInOrderWithAStraightCut() async throws {
    let first = try await sessionMaster(0.2, frames: 40)
    let second = try await sessionMaster(0.8, frames: 30)
    let third = try await sessionMaster(0.5, frames: 20)
    let copy = try Fixtures.newFolder().appendingPathComponent("session.mp4")
    let sources = [first, second, third].map { ShareExporter.Source(master: $0) }

    let result = try await ShareExporter.export(sources: sources, to: copy, preset: .init(height: 180))
    #expect(result.masterFrames == 90 && result.frames == 90 && result.holds == 0 && result.skippedFrames == 0)
    #expect(result.frames == ShareExporter.frames(from: [(40, .none), (30, .none), (20, .none)], speed: .x60))

    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == 90)
    func luma(_ grey: Double) -> Double { 16 + 219 * grey }
    // The last frame of one recording, then the first of the next: nothing between them.
    #expect(abs(pictures[39].luma - luma(0.2)) < 4 && abs(pictures[40].luma - luma(0.8)) < 4)
    #expect(abs(pictures[69].luma - luma(0.8)) < 4 && abs(pictures[70].luma - luma(0.5)) < 4)
    #expect(RecordingLibrary.isCurrent(shareCopy: copy))
    // The masters are as they were: only read.
    #expect(try await Fixtures.samples(of: first).samples.count == 40)
}

/// The frame step runs across the joins, so the whole plays at one speed; each recording's
/// time away is left out and marked as in a copy of it alone.
@Test func aSessionKeepsOneSpeedAcrossItsJoinsAndEachRecordingsTimeAway() async throws {
    let first = try await sessionMaster(0.2, frames: 151)
    let second = try await sessionMaster(0.8, frames: 200)
    let away = TimeAway(spans: [20..<170])
    let sources = [ShareExporter.Source(master: first), ShareExporter.Source(master: second, away: away)]
    for speed in [ShareExporter.Speed.x60, .x120, .x240] {
        let copy = try Fixtures.newFolder().appendingPathComponent("session.mp4")
        let result = try await ShareExporter.export(sources: sources, to: copy, preset: .init(height: 180, speed: speed))
        // 151 kept, then 50 kept of 200 with one hold.
        #expect(result.masterFrames == 351 && result.skippedFrames == 150 && result.holds == 1, "\(speed)")
        #expect(result.frames == speed.frames(from: 201) + HoldFrame.frames, "\(speed): \(result.frames)")
        #expect(result.frames == ShareExporter.frames(from: [(151, .none), (200, away)], speed: speed), "\(speed)")
    }
}

/// The copy has the first recording's shape. One of another shape is fitted inside it:
/// whole, with black bars, never stretched or cropped.
@Test func aRecordingOfAnotherShapeIsFittedWithBlackBars() async throws {
    let wide = try await sessionMaster(1, frames: 10, width: 640, height: 360)
    let tall = try await sessionMaster(1, frames: 10, width: 240, height: 480)
    let copy = try Fixtures.newFolder().appendingPathComponent("session.mp4")
    let result = try await ShareExporter.export(
        sources: [ShareExporter.Source(master: wide), ShareExporter.Source(master: tall)], to: copy, preset: .init(height: 180))
    #expect(result.width == 320 && result.height == 180 && result.frames == 20)
    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == 20 && pictures.allSatisfy { $0.width == 320 && $0.height == 180 })
    // White fills the frame in the first recording. The tall one, whole, is 90 columns
    // wide in the middle of 320. `luma` is the mean over the middle half (160 columns):
    // 90 of white and 70 of black bar. Stretched or cropped, it would be all white.
    let white = 235.0, black = 16.0
    #expect(abs(pictures[5].luma - white) < 4)
    let fitted = black + (white - black) * 90 / 160
    #expect(abs(pictures[15].luma - fitted) < 8, "mean luma \(pictures[15].luma), fitted would be \(fitted)")
    #expect(ShareExporter.isSameShape((5120, 2880), (3840, 2160)) && !ShareExporter.isSameShape((5120, 2880), (3024, 1964)))
}

@Test func aSessionNeedsARecordingAndRefusesAnExistingFile() async throws {
    let master = try await sessionMaster(0.5, frames: 5)
    let copy = try Fixtures.newFolder().appendingPathComponent("session.mp4")
    await #expect(throws: OneHertzError.self) { try await ShareExporter.export(sources: [], to: copy) }
    #expect(!FileManager.default.fileExists(atPath: copy.path))
    _ = try await ShareExporter.export(sources: [ShareExporter.Source(master: master)], to: copy, preset: .init(height: 180))
    await #expect(throws: OneHertzError.self) {
        try await ShareExporter.export(sources: [ShareExporter.Source(master: master)], to: copy, preset: .init(height: 180))
    }
    #expect(ShareExporter.frames(from: [], speed: .x60) == 0)
}

@Test func aSessionCopyIsNamedForItsFirstRecordingAndNeverTakesAUsedName() throws {
    let folder = try Fixtures.newFolder()
    #expect(RecordingLibrary.sessionName(first: "2026-01-02_09-05-12", clips: 3, speed: .x120, height: 1080)
        == "session-2026-01-02_09-05-12-3-clips-1080p-120x.mp4")
    #expect(RecordingLibrary.sessionName(first: "a", clips: 1, speed: .x60, height: 720, attempt: 2) == "session-a-1-clip-720p-60x-2.mp4")
    let first = RecordingLibrary.newSessionURL(in: folder, first: "a", clips: 2, speed: .x60, height: 1080)
    #expect(first.lastPathComponent == "session-a-2-clips-1080p-60x.mp4")
    try Data("x".utf8).write(to: first, options: .withoutOverwriting)
    #expect(RecordingLibrary.newSessionURL(in: folder, first: "a", clips: 2, speed: .x60, height: 1080).lastPathComponent
        == "session-a-2-clips-1080p-60x-2.mp4")
    // Beside the recordings, and with no master in it, so never listed as one.
    #expect(RecordingLibrary.sessionsFolder(in: folder).lastPathComponent == "Sessions")
    try FileManager.default.createDirectory(at: RecordingLibrary.sessionsFolder(in: folder), withIntermediateDirectories: true)
    #expect(RecordingLibrary.recordings(in: folder, limit: .max).isEmpty)
}
