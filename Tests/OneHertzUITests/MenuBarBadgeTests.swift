import AppKit
import Testing
@testable import OneHertzUI

/// The menu-bar item is redrawn every second of a recording. On macOS 27.2.1 Core Text
/// raised an Objective-C exception from inside that drawing, twice, and the app quit with
/// the movie open. These hold the item to drawing its dot whatever text layout does.
@MainActor
@Suite struct MenuBarBadgeTests {
    /// The image drawn into a bitmap at 2x, as the status item draws it.
    private func bitmap(of image: NSImage) throws -> NSBitmapImageRep {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * 2, pixelsHigh: Int(image.size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = image.size
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The colour in the middle of the dot.
    private func dot(in rep: NSBitmapImageRep) throws -> NSColor {
        let x = Int((MenuBarBadge.padding + MenuBarBadge.dotSize / 2) * 2)
        return try #require(rep.colorAt(x: x, y: rep.pixelsHigh / 2))
    }

    private static let raising = MenuBarBadge.Typesetter(
        size: { _ in
            NSException(name: .invalidArgumentException, reason: "attempt to insert nil object from objects[0]").raise()
            return .zero
        },
        draw: { _, _ in NSException(name: .invalidArgumentException, reason: "no line").raise() })

    @Test func aRecordingBadgeDrawsARedDotAndItsTime() throws {
        let badge = MenuBarBadge(dot: .recording, text: "22:01", spoken: "OneHertz, recording, 22:01")
        let rep = try bitmap(of: badge.image)
        let dot = try dot(in: rep)
        #expect(dot.redComponent > 0.8 && dot.greenComponent < 0.5)
        #expect(badge.image.accessibilityDescription == "OneHertz, recording, 22:01")
    }

    /// The fault that quit the app: text layout raising while the item is measured and drawn.
    @Test func textLayoutThatRaisesLeavesTheDotAndDoesNotQuitTheApp() throws {
        let badge = MenuBarBadge(dot: .recording, text: "22:01", spoken: "OneHertz, recording, 22:01")
        let image = badge.image(typesetter: Self.raising)
        // Room for the text is still kept, so the item does not jump when layout works again.
        let expected = MenuBarBadge.padding * 2 + MenuBarBadge.dotSize + MenuBarBadge.gap + 5 * MenuBarBadge.fallbackAdvance
        #expect(image.size == NSSize(width: expected, height: MenuBarBadge.height))
        let dot = try dot(in: try bitmap(of: image))
        #expect(dot.redComponent > 0.8 && dot.greenComponent < 0.5)
    }

    @Test func aShortTextKeepsTheRoomOfFourCharactersWhenItCannotBeMeasured() {
        let ready = MenuBarBadge(dot: .ready, text: MenuBarBadge.readyText, spoken: "OneHertz, ready")
        let expected = MenuBarBadge.padding * 2 + MenuBarBadge.dotSize + MenuBarBadge.gap + 4 * MenuBarBadge.fallbackAdvance
        #expect(ready.image(typesetter: Self.raising).size.width == expected)
    }

    /// Redrawn many times with changing text, as an hour of recording does.
    @Test func anHourOfRedrawsDraws() throws {
        for second in 0..<3600 {
            let badge = MenuBarBadge(dot: .recording, text: Format.clock(TimeInterval(second)), spoken: "")
            _ = try bitmap(of: badge.image)
        }
    }

    // MARK: The font

    /// A new monospaced system font at every draw is what ended three recordings: AppKit
    /// returns nil for one now and then when nothing holds the last, and Core Text raises
    /// past every handler on the nil (research/2026-12-09/menu-bar-font).
    @Test func theItemKeepsOneFontForTheLifeOfTheApp() throws {
        let first = try #require(MenuBarBadge.font)
        for _ in 0..<1_000 { #expect(MenuBarBadge.font === first) }
    }

    @Test func noSwiftSourceAsksAppKitForTheMonospacedSystemFont() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let walker = FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)
        let files = (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        #expect(files.count > 20)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for line in text.split(separator: "\n") where line.contains(".monospaced" + "SystemFont(") {
                #expect(line.trimmingCharacters(in: .whitespaces).hasPrefix("//"), "\(file.lastPathComponent): use HeldFont: \(line)")
            }
        }
    }
}
