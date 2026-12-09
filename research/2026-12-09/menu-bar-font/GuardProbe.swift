import AppKit
import OneHertzCore
// The app's pattern: a fresh font each draw, nothing holding one, layout under Guarded.run. Writes no files.
_ = NSApplication.shared
let n = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1])! : 200_000
let hold = CommandLine.arguments.count > 2
let heldFont = HeldFont(monospacedOfSize: 12, weight: .medium)
let held: NSFont? = nil
var thrown = 0, nilFonts = 0
var first = ""
for i in 0..<n {
    autoreleasepool {
        let text = "\(i / 60 % 100):\(i % 60)"
        let image = NSImage(size: NSSize(width: 60, height: 22), flipped: false) { rect in
            do {
                try Guarded.run("drawing") {
                    guard let font = hold ? heldFont.value : Optional(NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)) else { nilFonts += 1; return }
                    let drawn = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
                    let line = drawn.size()
                    drawn.draw(at: NSPoint(x: 2, y: ((rect.height - line.height) / 2).rounded()))
                }
            } catch { thrown += 1; if first.isEmpty { first = "\(error)" } }
            return true
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 44, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 60, height: 22))
        NSGraphicsContext.restoreGraphicsState()
    }
}
print("ran \(n), held font: \(held != nil), nil fonts \(nilFonts), guard threw \(thrown)")
if !first.isEmpty { print(first.prefix(300)) }
