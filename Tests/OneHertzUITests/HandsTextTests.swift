import Foundation
import OneHertzCore
import Testing
@testable import OneHertzUI

@Test func theActivityRowsNameEachKindItsLengthAndTheHandsOffShare() {
    let hands = Hands(
        spans: [
            Hands.Span(kind: .on, frames: 0..<1440), Hands.Span(kind: .off, frames: 1440..<1800),
            Hands.Span(kind: .away, frames: 1800..<1980), Hands.Span(kind: .on, frames: 1980..<2025),
        ],
        offApps: ["Chat", "Terminal"])
    #expect(HandsText.rows(hands) == [
        HandsText.Row(kind: .on, title: "Hands on", value: "25 min"),
        HandsText.Row(kind: .off, title: "Hands off", value: "6 min · 20%"),
        HandsText.Row(kind: .away, title: "Away", value: "3 min"),
    ])
    let note = HandsText.note(hands)
    #expect(note.contains("mostly in Chat and Terminal") && note.contains("a video playing look the same"))
    #expect(HandsText.labels(hands).first == "HANDS / Estimate")
}

@Test func aRecordingWithHandsOnThroughoutSaysSoAndHasNoAwayRow() {
    let hands = Hands(spans: [Hands.Span(kind: .on, frames: 0..<45)])
    #expect(HandsText.rows(hands).map(\.value) == ["45 sec", "0 sec"])
    #expect(HandsText.note(hands).hasPrefix("The screen never kept changing"))
}

@Test func aShortBurstOfHandsOffIsNeverShownAsNoneOfTheTime() {
    let hands = Hands(spans: [Hands.Span(kind: .on, frames: 0..<7200), Hands.Span(kind: .off, frames: 7200..<7212)])
    #expect(HandsText.rows(hands)[1].value == "12 sec · 1%")
}

@Test func aClipWithoutAnEstimateShowsNoActivityLabels() {
    #expect(HandsText.labels(nil).isEmpty)
}

@Test func countedAgentInputGetsItsOwnRowAndASentence() {
    let hands = Hands(spans: [
        Hands.Span(kind: .on, frames: 0..<600), Hands.Span(kind: .agent, frames: 600..<900), Hands.Span(kind: .on, frames: 900..<1200),
    ])
    #expect(HandsText.rows(hands).map(\.title) == ["Hands on", "Agent input", "Hands off"])
    #expect(HandsText.rows(hands)[1].value == "5 min · 25%")
    #expect(HandsText.note(hands).hasPrefix("Agent input: software clicking, counted."))
}
