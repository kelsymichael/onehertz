import AppKit

// The drawing code of MenuBarBadge.image at 6b25e11, verbatim.
let font: () -> NSFont = { .monospacedSystemFont(ofSize: 12, weight: .medium) }
func badge(_ text: String) -> NSImage {
    let attributes: [NSAttributedString.Key: Any] = [.font: font()]
    let textWidth = ceil(max((text as NSString).size(withAttributes: attributes).width, ("0:00" as NSString).size(withAttributes: attributes).width))
    let size = NSSize(width: 14 + 7 + 5 + textWidth, height: 18)
    let image = NSImage(size: size, flipped: false) { rect in
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        NSColor.systemRed.setFill()
        let dotRect = NSRect(x: 7, y: (rect.height - 7) / 2, width: 7, height: 7)
        NSBezierPath(ovalIn: dotRect).fill()
        let drawn = NSAttributedString(string: text, attributes: [.font: font(), .foregroundColor: NSColor.labelColor])
        let line = drawn.size()
        let x = dotRect.maxX + 5 + ((textWidth - line.width) / 2).rounded()
        drawn.draw(at: NSPoint(x: x, y: ((rect.height - line.height) / 2).rounded()))
        return true
    }
    image.isTemplate = false
    return image
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
let button = item.button!
let total = Int(CommandLine.arguments.dropFirst().first ?? "100000")!
var n = 0
let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "cache"
func step() {
    for _ in 0..<200 {
        n += 1
        button.image = badge("\(n / 60 % 600):" + String(format: "%02d", n % 60))
        if mode == "cache" {
            button.effectiveAppearance.performAsCurrentDrawingAppearance {
                if let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds) { button.cacheDisplay(in: button.bounds, to: rep) }
            }
        } else { button.display() }
    }
    if n >= total { print("no crash after", n); exit(0) }
    DispatchQueue.main.async(execute: step)
}
DispatchQueue.main.async(execute: step)
app.run()
