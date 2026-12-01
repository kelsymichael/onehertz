// Draws the background of the OneHertz disk image window, at 1x and 2x.
//
//   swift script/dmg_background.swift <new folder> <width> <height> <app x> <applications x> <icon y>
//
// script/make_dmg.sh runs it with the window's layout, so the drawing and the icon
// positions in Finder come from one place. Writes background.png and background@2x.png
// into the new folder; an existing folder or file is an error.
//
// The look is the app icon's: its satin tray, its dot grid, the dial's second ticks and the
// red bead at twelve. The ticks sweep from OneHertz over to Applications like a dial, and a
// hand-inked arrow follows them across. Finder
// draws icon labels in black over any background picture, in light and dark mode alike, so
// the window is light in both.
import AppKit
import CoreGraphics
import CoreText

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 6, let numbers = Optional(arguments.dropFirst().compactMap { Double($0) }), numbers.count == 5 else {
    FileHandle.standardError.write(Data("usage: dmg_background.swift <new folder> <width> <height> <app x> <applications x> <icon y>\n".utf8))
    exit(2)
}
let folder = URL(fileURLWithPath: arguments.first!)
let width = CGFloat(numbers[0]), height = CGFloat(numbers[1])
let appX = CGFloat(numbers[2]), applicationsX = CGFloat(numbers[3]), iconY = CGFloat(numbers[4])

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}
let graphite: UInt32 = 0x4f545f   // the newest capture's face in the icon
let bead: UInt32 = 0xd23b2f       // the red bead
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func png(scale: CGFloat) -> Data {
    let context = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8,
                            bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Points with the origin at the top left, as Finder places icons.
    context.translateBy(x: 0, y: height * scale)
    context.scaleBy(x: scale, y: -scale)

    // The icon's satin tray.
    let tray = CGGradient(colorsSpace: srgb, colors: [color(0xf6f6f5), color(0xebebea)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(tray, start: .zero, end: CGPoint(x: 0, y: height), options: [])

    // Its dot grid, quieter in the middle where the icons and labels sit.
    let pitch: CGFloat = 20
    for row in stride(from: pitch / 2, to: height, by: pitch) {
        for column in stride(from: pitch / 2, to: width, by: pitch) {
            let dx = (column - width / 2) / (width / 2), dy = (row - height / 2) / (height / 2)
            let edge = min(1, max(0, dx * dx * 0.6 + dy * dy - 0.15))
            context.setFillColor(color(0xa5a7ae, 0.10 + 0.30 * edge))
            context.fillEllipse(in: CGRect(x: column - 1, y: row - 1, width: 2, height: 2))
        }
    }

    // A glossy piece lit from the top left, like the icon's bead: a soft shadow, a body
    // shaded from light to dark, and a highlight.
    func glossy(_ shape: CGPath, light: UInt32, body: UInt32, dark: UInt32) {
        let box = shape.boundingBoxOfPath
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: color(0x000000, 0.28))
        context.addPath(shape)
        context.setFillColor(color(body))
        context.fillPath()
        context.restoreGState()
        context.saveGState()
        context.addPath(shape)
        context.clip()
        let shade = CGGradient(colorsSpace: srgb, colors: [color(light), color(body), color(dark)] as CFArray, locations: [0, 0.5, 1])!
        context.drawLinearGradient(shade, start: CGPoint(x: box.minX, y: box.minY), end: CGPoint(x: box.maxX, y: box.maxY), options: [])
        let spot = CGPoint(x: box.minX + box.width * 0.32, y: box.minY + box.height * 0.3)
        let shine = CGGradient(colorsSpace: srgb, colors: [color(0xffffff, 0.8), color(0xffffff, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(shine, startCenter: spot, startRadius: 0, endCenter: spot,
                                   endRadius: max(box.width, box.height) * 0.42, options: [])
        context.restoreGState()
    }

    // A dial's sweep from just right of OneHertz to just left of Applications: second ticks
    // that darken a little in the direction of travel, the longest at twelve.
    let left = appX + 78, right = applicationsX - 78, chordY = iconY - 6, sag: CGFloat = 30
    let half = (right - left) / 2
    let radius = (half * half + sag * sag) / (2 * sag)
    let center = CGPoint(x: (left + right) / 2, y: chordY - sag + radius)
    let span = asin(half / radius)
    let start = -CGFloat.pi / 2 - span, end = -CGFloat.pi / 2 + span
    let ticks = 13
    context.setLineWidth(2)
    context.setLineCap(.round)
    for index in 0..<ticks {
        let progress = CGFloat(index) / CGFloat(ticks - 1)
        let angle = start + (end - start) * progress
        let twelve = index == ticks / 2
        let reach: CGFloat = twelve ? 7 : 4
        context.setStrokeColor(color(graphite, twelve ? 0.62 : 0.42 + 0.16 * progress))
        context.move(to: CGPoint(x: center.x + (radius - reach) * cos(angle), y: center.y + (radius - reach) * sin(angle)))
        context.addLine(to: CGPoint(x: center.x + (radius + reach) * cos(angle), y: center.y + (radius + reach) * sin(angle)))
        context.strokePath()
    }

    // A hand-inked arrow that follows the dial from OneHertz over to Applications, inside
    // the ticks. Its wobble and pressure come from fixed waves, so every build draws the
    // same arrow.
    func ink(_ points: [CGPoint], widths: [CGFloat], alpha: CGFloat) {
        guard points.count > 1 else { return }
        var leftSide: [CGPoint] = [], rightSide: [CGPoint] = []
        for index in points.indices {
            let before = points[max(index - 1, 0)], after = points[min(index + 1, points.count - 1)]
            let dx = after.x - before.x, dy = after.y - before.y
            let length = max(sqrt(dx * dx + dy * dy), 0.0001)
            let normal = CGPoint(x: -dy / length, y: dx / length)
            let half = widths[index] / 2
            leftSide.append(CGPoint(x: points[index].x + normal.x * half, y: points[index].y + normal.y * half))
            rightSide.append(CGPoint(x: points[index].x - normal.x * half, y: points[index].y - normal.y * half))
        }
        let outline = CGMutablePath()
        outline.addLines(between: leftSide + rightSide.reversed())
        outline.closeSubpath()
        for (point, width) in [(points.first!, widths.first!), (points.last!, widths.last!)] {
            outline.addEllipse(in: CGRect(x: point.x - width / 2, y: point.y - width / 2, width: width, height: width))
        }
        context.saveGState()
        context.setFillColor(color(graphite, alpha))
        context.addPath(outline)
        context.fillPath()
        context.restoreGState()
    }
    // Pressure: light at the start, fullest past the middle, lifting at the end.
    func pressure(_ t: CGFloat, _ weight: CGFloat) -> CGFloat {
        weight * (0.45 + 0.55 * sin(.pi * min(1, t * 1.15)) + 0.12 * sin(t * 17))
    }

    let arrowRadius = radius - 21
    let arrowStart = start - 0.17, arrowEnd = end + 0.11
    let samples = 120
    func arrowPoint(_ t: CGFloat, drift: CGFloat, phase: CGFloat) -> CGPoint {
        let angle = arrowStart + (arrowEnd - arrowStart) * t
        // A slow lean (the hand starts a little low), a wobble, and a finer tremor.
        let r = arrowRadius - 3 * (1 - t) * (1 - t) + 1.1 * sin(t * 5.3 + phase) + 0.45 * sin(t * 23 + phase * 2) + drift
        return CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
    }
    let shaft = (0...samples).map { arrowPoint(CGFloat($0) / CGFloat(samples), drift: 0, phase: 0.4) }
    let shaftWidths = (0...samples).map { pressure(CGFloat($0) / CGFloat(samples), 2.9) }
    ink(shaft, widths: shaftWidths, alpha: 0.78)
    // A second, lighter pass a hair to the side, as a marker leaves.
    let pass = (0...samples).map { arrowPoint(CGFloat($0) / CGFloat(samples), drift: 0.7, phase: 1.9) }
    ink(pass, widths: shaftWidths.map { $0 * 0.6 }, alpha: 0.25)

    // The head: two quick strokes back from the tip, not quite the same.
    let tip = shaft.last!
    let lead = shaft[shaft.count - 6]
    let heading = atan2(tip.y - lead.y, tip.x - lead.x)
    for (turn, length, bow) in [(CGFloat(0.52), CGFloat(13), CGFloat(1.4)), (CGFloat(-0.46), CGFloat(11.5), CGFloat(-1.1))] {
        let direction = heading + .pi + turn
        let strokePoints = (0...24).map { step -> CGPoint in
            let t = CGFloat(step) / 24
            let sideways = bow * sin(.pi * t)
            return CGPoint(x: tip.x + cos(direction) * length * t - sin(direction) * sideways,
                           y: tip.y + sin(direction) * length * t + cos(direction) * sideways)
        }
        ink(strokePoints, widths: (0...24).map { 2.9 * (1 - 0.55 * CGFloat($0) / 24) }, alpha: 0.78)
    }

    // The red bead at twelve, as in the icon.
    let beadCenter = CGPoint(x: center.x, y: center.y - radius - 17), beadRadius: CGFloat = 6
    glossy(CGPath(ellipseIn: CGRect(x: beadCenter.x - beadRadius, y: beadCenter.y - beadRadius,
                                    width: 2 * beadRadius, height: 2 * beadRadius), transform: nil),
           light: 0xff6a5c, body: bead, dark: 0x9c2a22)

    // The one instruction, centred under the icons' labels.
    let caption = NSAttributedString(string: "Drag OneHertz to Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor(cgColor: color(graphite, 0.75))!,
    ])
    let line = CTLineCreateWithAttributedString(caption)
    let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    context.saveGState()
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: ((width - bounds.width) / 2).rounded(), y: iconY + 145)
    CTLineDraw(line, context)
    context.restoreGState()

    let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
    bitmap.size = NSSize(width: width, height: height)   // 72 dpi at 1x, 144 at 2x
    return bitmap.representation(using: .png, properties: [:])!
}

do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    try png(scale: 1).write(to: folder.appendingPathComponent("background.png"), options: .withoutOverwriting)
    try png(scale: 2).write(to: folder.appendingPathComponent("background@2x.png"), options: .withoutOverwriting)
} catch {
    FileHandle.standardError.write(Data("dmg_background: \(error.localizedDescription)\n".utf8))
    exit(1)
}
