import AppKit
import Foundation
import SwiftUI
import Testing
@testable import OneHertzUI

/// Glass is only on what floats over content. The header and the sidebar lie on the
/// window's frame: as one glass surface each they were a grey fill with nothing under it,
/// and the Record button inside the header's glass was drawn washed out, as if it were
/// off (seen in the running app, light and dark, 2026-12-15).
@Suite struct ChromeTests {
    @Test func glassIsOnlyOnTheSelectionBars() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }.sorted()
        #expect(names.contains("Chrome.swift"))
        var surfaces: [String] = []
        for name in names {
            let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            // Only `chrome(in:)` itself asks the system for glass.
            if name != "Chrome.swift" { #expect(!text.contains("glassEffect("), "\(name)") }
            for (index, line) in text.components(separatedBy: "\n").enumerated() where line.contains(".chrome(in:") {
                surfaces.append("\(name):\(index + 1)")
            }
        }
        // One call: `raisedBar`, which both selection bars draw.
        #expect(surfaces.count == 1, "\(surfaces)")
        #expect(surfaces.allSatisfy { $0.hasPrefix("SelectionBar.swift:") }, "\(surfaces)")
    }

    /// The menu-bar panel does not draw a system colour as it is: darker in the light
    /// appearance, lighter in the dark one. On a surface of the other tone that dulled it:
    /// Record's red dot was a dark red on the near-black button in light and a pale pink on
    /// the near-white one in dark, and the preview card's green dot a dark green on its
    /// pill in light (seen in the panel, 2026-12-15). So the dot on the Record button and
    /// the dots on the dark pills take colours with values of their own, the same in both
    /// appearances.
    @MainActor
    @Test func theDotsOnTheRecordButtonAndTheDarkPillsAreFixedColours() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/OneHertzUI")
        let pane = try String(contentsOf: folder.appendingPathComponent("CapturePane.swift"), encoding: .utf8)
        // The Record button's style, and the preview card's dot: each from its first line
        // to the brace that closes it.
        let parts: [(start: String, end: String)] = [("struct RecordButtonStyle", "\n}\n"), ("private var liveDot: Color {", "\n    }\n")]
        for part in parts {
            let start = try #require(pane.range(of: part.start), "\(part.start)")
            let end = try #require(pane.range(of: part.end, range: start.upperBound..<pane.endIndex), "\(part.start)")
            let text = pane[start.lowerBound..<end.lowerBound]
            // A whole word, so `.reduce` or `.redacted` is not taken for the colour.
            #expect(
                text.range(of: #"\.(red|green|orange)\b"#, options: .regularExpression) == nil,
                "\(part.start) names a system colour")
            #expect(text.contains("Palette.recordRed"), "\(part.start)")
        }
        // The "Live" pill over a clip's picture and the dot on a row's picture, in the panel:
        // the file names the system's red nowhere, however it is spelt out.
        let clips = try String(contentsOf: folder.appendingPathComponent("ClipViews.swift"), encoding: .utf8)
        #expect(clips.range(of: #"\.red\b|systemRed"#, options: .regularExpression) == nil)

        func values(_ colour: Color, in name: NSAppearance.Name) -> [Int] {
            var values: [Int] = []
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                guard let resolved = NSColor(colour).usingColorSpace(.sRGB) else { return }
                values = [resolved.redComponent, resolved.greenComponent, resolved.blueComponent].map { Int(($0 * 255).rounded()) }
            }
            return values
        }
        // The system's red, green and orange for a dark appearance, as AppKit gave them on
        // macOS 27.2. They are numbers here and not the system's own colours, which another
        // version of macOS may change.
        let wanted: [(Color, [Int])] = [
            (Palette.recordRed, [255, 66, 69]), (Palette.readyGreen, [48, 209, 88]), (Palette.waitingOrange, [255, 146, 48]),
        ]
        for (colour, levels) in wanted {
            #expect(values(colour, in: .aqua) == levels)
            #expect(values(colour, in: .darkAqua) == levels)
        }
    }
}
