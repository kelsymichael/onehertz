import Foundation
import Testing
@testable import OneHertzCore

private typealias Second = TimeAway.Second

/// `count` frames with input.
private func typing(_ count: Int) -> [Second] {
    [Second](repeating: Second(touched: true, screen: .changed), count: count)
}

/// `count` frames without input, the screen changing in every one.
private func working(_ count: Int) -> [Second] {
    [Second](repeating: Second(touched: false, screen: .changed), count: count)
}

/// `count` frames without input and a still screen.
private func quiet(_ count: Int) -> [Second] {
    [Second](repeating: Second(touched: false, screen: .still), count: count)
}

private func count(_ kinds: [Hands.Kind], _ kind: Hands.Kind) -> Int {
    kinds.count { $0 == kind }
}

@Test func aScreenThatKeepsChangingWithoutInputIsHandsOff() {
    let kinds = Hands.find(in: typing(30) + working(60) + typing(30))
    #expect(Array(kinds[0..<30]).allSatisfy { $0 == .on })
    #expect(Array(kinds[30..<90]).allSatisfy { $0 == .off })
    #expect(Array(kinds[90...]).allSatisfy { $0 == .on })
}

@Test func aShortStretchWithoutInputStaysWithThePerson() {
    // Nine seconds of reading while a page loads is not an agent.
    let kinds = Hands.find(in: typing(10) + working(Hands.minimumFrames - 1) + typing(10))
    #expect(count(kinds, .off) == 0)
    let longer = Hands.find(in: typing(10) + working(Hands.minimumFrames) + typing(10))
    #expect(count(longer, .off) == Hands.minimumFrames)
}

@Test func readingAStillScreenIsNotHandsOff() {
    let kinds = Hands.find(in: typing(10) + quiet(90) + typing(10))
    #expect(count(kinds, .off) == 0)
    #expect(count(kinds, .on) == 110)
}

@Test func aPauseBetweenTwoBurstsStaysHandsOffAndTheQuietAroundThemDoesNot() {
    let kinds = Hands.find(in: typing(5) + quiet(8) + working(20) + quiet(40) + working(20) + quiet(8) + typing(5))
    #expect(Array(kinds[5..<13]).allSatisfy { $0 == .on })
    #expect(Array(kinds[13..<93]).allSatisfy { $0 == .off })
    #expect(Array(kinds[93...]).allSatisfy { $0 == .on })
}

@Test func theClockChangingOnceAMinuteIsNotSomethingHappening() {
    var seconds = quiet(100)
    seconds[10] = Second(touched: false, screen: .changed)
    seconds[70] = Second(touched: false, screen: .changed)
    #expect(count(Hands.find(in: seconds), .off) == 0)
}

@Test func timeAwayAndTheLockScreenAreAwayWhateverTheScreenDoes() {
    var seconds = typing(10) + working(200)
    seconds[205] = Second(touched: true, locked: true, screen: .changed)
    let kinds = Hands.find(in: seconds, away: TimeAway(spans: [50..<180]))
    #expect(Array(kinds[10..<50]).allSatisfy { $0 == .off })
    #expect(Array(kinds[50..<180]).allSatisfy { $0 == .away })
    #expect(kinds[205] == .away)
    // A span past the end of the log does not trap.
    #expect(Hands.find(in: typing(5), away: TimeAway(spans: [3..<50])).count == 5)
}

private func line(_ frame: Int, idle: Double, keys: Int = 0, changed: Int?, app: String = "com.example.chat", name: String = "Chat") -> String {
    let change = changed.map { ",\"changed\":\($0)" } ?? ""
    return "{\"frame\":\(frame),\"t\":\(frame),\"idle\":\(idle),\"keys\":\(keys),\"clicks\":0,\"scrolls\":0,"
        + "\"app\":\"\(app)\",\"appName\":\"\(name)\"\(change)}"
}

@Test func aLogBecomesSpansTotalsAndTheAppsInFrontWhileHandsWereOff() throws {
    var rows: [String] = []
    for frame in 0..<20 { rows.append(line(frame, idle: 0, keys: 3, changed: 5000, app: "com.example.editor", name: "Editor")) }
    for frame in 20..<60 { rows.append(line(frame, idle: Double(frame - 19), changed: 5000)) }
    // Five frames with another app in front: too few to name it.
    for frame in 60..<65 { rows.append(line(frame, idle: Double(frame - 19), changed: 5000, app: "com.example.player", name: "Player")) }
    for frame in 65..<80 { rows.append(line(frame, idle: 0, keys: 1, changed: 0, app: "com.example.editor", name: "Editor")) }
    let hands = try #require(Hands(context: Data(rows.joined(separator: "\n").utf8)))
    #expect(hands.spans == [
        Hands.Span(kind: .on, frames: 0..<20), Hands.Span(kind: .off, frames: 20..<65), Hands.Span(kind: .on, frames: 65..<80),
    ])
    #expect(hands.frames == 80)
    #expect(hands.seconds(.on) == 35)
    #expect(hands.seconds(.off) == 45)
    #expect(hands.seconds(.away) == 0)
    #expect(hands.offShare == 45.0 / 80.0)
    #expect(hands.offApps == ["Chat"])
}

@Test func aLogFromBeforeChangeWasMeasuredGivesNoEstimate() {
    let rows = (0..<40).map { line($0, idle: Double($0), changed: nil) }
    #expect(Hands(context: Data(rows.joined(separator: "\n").utf8)) == nil)
    #expect(Hands(context: Data()) == nil)
}

@Test func aRecordingThatWasAllAwayHasNoShare() {
    let hands = Hands(spans: [Hands.Span(kind: .away, frames: 0..<300)])
    #expect(hands.offShare == nil)
}

// MARK: Posted input

@Test func postedClicksAndScrollsAreCountedByPosterAndHardwareOnesAreNot() throws {
    let input = PostedInput()
    #expect(input.totals == nil)
    input.watchWithoutMonitor()
    var asked = 0
    let name: (Int64) -> String = { asked += 1; return $0 == 4321 ? "driver" : "wheel-helper" }
    let before = try #require(input.totals)
    input.note(type: .leftMouseDown, sourceProcess: 4321, name: name)
    input.note(type: .rightMouseDown, sourceProcess: 4321, name: name)
    input.note(type: .scrollWheel, sourceProcess: 77, name: name)
    input.note(type: .leftMouseDown, sourceProcess: 0, name: name)
    input.note(type: .scrollWheel, sourceProcess: 0, name: name)
    input.note(type: .keyDown, sourceProcess: 4321, name: name)
    let after = try #require(input.totals)
    #expect(after == PostedInput.Totals(clicks: 2, scrolls: 1, byPoster: ["driver": 2, "wheel-helper": 1]))
    #expect(after.posters(since: before) == ["driver", "wheel-helper"])
    #expect(after.posters(since: after).isEmpty)
    // A process is asked for its name once.
    #expect(asked == 2)
}

@Test func theLogWritesPostedInputSinceThePreviousSampleAndNothingWhenNoneIsCounted() throws {
    final class Box: @unchecked Sendable { var totals: PostedInput.Totals? = PostedInput.Totals(clicks: 7, scrolls: 2) }
    let box = Box()
    let log = try ContextLog(
        url: try Fixtures.newFolder().appendingPathComponent("context.jsonl"), titles: false,
        count: { _ in 0 }, frontWindowTitle: { _ in nil }, posted: { box.totals })
    box.totals = PostedInput.Totals(clicks: 10, scrolls: 2, byPoster: ["driver": 3])
    let first = log.sample(frame: 0, at: 0, repeated: false)
    #expect(first.postedClicks == 3 && first.postedScrolls == 0 && first.postedBy == ["driver"])
    let quiet = log.sample(frame: 1, at: 1, repeated: false)
    #expect(quiet.postedClicks == 0 && quiet.postedBy == nil)
    box.totals = nil
    let second = log.sample(frame: 1, at: 1, repeated: false)
    #expect(second.postedClicks == nil && second.postedScrolls == nil)

    let uncounted = try ContextLog(
        url: try Fixtures.newFolder().appendingPathComponent("context.jsonl"), titles: false,
        count: { _ in 0 }, frontWindowTitle: { _ in nil })
    let sample = uncounted.sample(frame: 0, at: 0, repeated: false)
    #expect(sample.postedClicks == nil)
    #expect(!String(decoding: try JSONEncoder().encode(sample), as: UTF8.self).contains("posted"))
}

@Test func framesBetweenAnAgentsActionsAreItsOwnUnlessAHandTouchesTheMouse() {
    //                     0  1  2  3  4  5  6  7  8  9  10 11 12
    let posted: [Int] =   [0, 1, 0, 0, 2, 0, 0, 0, 1, 0, 0, 1, 0]
    let hardware: [Int] = [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
    let agent = Hands.agentFrames(posted: posted, hardware: hardware)
    // 1...4 bridged; a hardware click at 6 ends the run, so 5...7 are not; 8 alone; 11 is
    // mixed with a hardware click and is not the agent's.
    #expect(agent == [false, true, true, true, true, false, false, false, true, false, false, false, false])
    // Two actions further apart than the limit are not bridged.
    var far = [Int](repeating: 0, count: Hands.minimumFrames + 3)
    far[0] = 1
    far[Hands.minimumFrames + 1] = 1
    #expect(Hands.agentFrames(posted: far, hardware: far.map { _ in 0 }).count { $0 } == 2)
}

@Test func aLogWithPostedInputHasAgentSpans() throws {
    var rows: [String] = []
    func row(_ frame: Int, clicks: Int, posted: Int?, idle: Double = 0) -> String {
        let extra = posted.map { ",\"postedClicks\":\($0),\"postedScrolls\":0" } ?? ""
        return "{\"frame\":\(frame),\"idle\":\(idle),\"keys\":0,\"clicks\":\(clicks),\"scrolls\":0,\"appName\":\"Editor\",\"changed\":5000\(extra)}"
    }
    for frame in 0..<10 { rows.append(row(frame, clicks: 1, posted: 0)) }
    for frame in 10..<30 { rows.append(row(frame, clicks: frame % 4 == 2 ? 1 : 0, posted: frame % 4 == 2 ? 1 : 0, idle: Double(frame % 4))) }
    for frame in 30..<40 { rows.append(row(frame, clicks: 1, posted: 0)) }
    let hands = try #require(Hands(context: Data(rows.joined(separator: "\n").utf8)))
    #expect(hands.spans == [
        Hands.Span(kind: .on, frames: 0..<10), Hands.Span(kind: .agent, frames: 10..<27), Hands.Span(kind: .on, frames: 27..<40),
    ])
    #expect(hands.share(.agent) == 17.0 / 40.0)
}
