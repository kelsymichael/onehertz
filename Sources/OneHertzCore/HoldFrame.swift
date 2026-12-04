import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// The picture a share copy holds where it leaves out time away: the last frame before the
/// gap, darkened, with how long the gap was across its middle ("+26 min"). The copy shows
/// that time passed instead of jumping.
enum HoldFrame {
    /// How long the hold lasts in the copy, in its frames: one second.
    static let frames = ShareExporter.framesPerSecond

    /// What is left of the picture's brightness behind the label.
    static let dim = 0.35

    /// "+2 min", "+26 min", "+1 h", "+1 h 5 min": a gap of `seconds`, to the minute.
    static func label(seconds: Int) -> String {
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        let (hours, rest) = (minutes / 60, minutes % 60)
        if hours == 0 { return "+\(minutes) min" }
        return rest == 0 ? "+\(hours) h" : "+\(hours) h \(rest) min"
    }

    /// A new 8-bit 4:2:0 video-range frame: `source` darkened, with `label` in white across
    /// the middle. `source` is only read.
    static func make(from source: CVPixelBuffer, label: String) throws -> CVReadOnlyPixelBuffer {
        let format = CVPixelBufferGetPixelFormatType(source)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange else {
            throw OneHertzError.writerFailed("a hold frame needs 8-bit 4:2:0 frames, not \(format)")
        }
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, format, attributes, &created) == kCVReturnSuccess,
              let hold = created
        else { throw OneHertzError.writerFailed("could not make a \(width)×\(height) hold frame") }
        CVBufferPropagateAttachments(source, hold)

        let mask = try coverage(of: label, width: width, height: height)
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(hold, [])
        defer {
            CVPixelBufferUnlockBaseAddress(hold, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }
        // Video range: black is 16 and white 235 for luma; neutral colour is 128.
        for plane in 0..<2 {
            guard let from = CVPixelBufferGetBaseAddressOfPlane(source, plane),
                  let to = CVPixelBufferGetBaseAddressOfPlane(hold, plane)
            else { throw OneHertzError.writerFailed("a hold frame's plane \(plane) has no memory") }
            let rows = CVPixelBufferGetHeightOfPlane(hold, plane)
            let columns = CVPixelBufferGetWidthOfPlane(hold, plane)
            let bytes = plane == 0 ? columns : columns * 2
            let fromRow = CVPixelBufferGetBytesPerRowOfPlane(source, plane)
            let toRow = CVPixelBufferGetBytesPerRowOfPlane(hold, plane)
            let (floor, ink) = plane == 0 ? (16.0, 235.0) : (128.0, 128.0)
            let scale = plane == 0 ? 1 : 2
            for row in 0..<rows {
                let input = (from + row * fromRow).assumingMemoryBound(to: UInt8.self)
                let output = (to + row * toRow).assumingMemoryBound(to: UInt8.self)
                let maskRow = row * scale * mask.width
                for byte in 0..<bytes {
                    let column = plane == 0 ? byte : byte / 2 * 2
                    let alpha = Double(mask.bytes[maskRow + column]) / 255
                    let dimmed = floor + (Double(input[byte]) - floor) * dim
                    output[byte] = UInt8((dimmed * (1 - alpha) + ink * alpha).rounded().clamped(to: 0...255))
                }
            }
        }
        // Made here and never touched again once wrapped.
        nonisolated(unsafe) let made = hold
        return CVReadOnlyPixelBuffer(unsafeBuffer: made)
    }

    /// The label's coverage, 0 to 255 per pixel, in a grey bitmap the size of the frame.
    private struct Coverage {
        /// Row after row from the top, `width` bytes each.
        let bytes: [UInt8]
        let width: Int
    }

    private static func coverage(of label: String, width: Int, height: Int) throws -> Coverage {
        var bytes = [UInt8](repeating: 0, count: width * height)
        // Core Text raises Objective-C exceptions; under `Guarded` one fails this copy only.
        let drawn = try Guarded.run("drawing the hold label") { bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, CGFloat(height) * 0.11, nil)
                ?? CTFontCreateWithName("Helvetica-Bold" as CFString, CGFloat(height) * 0.11, nil)
            let text = NSAttributedString(string: label, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ])
            let line = CTLineCreateWithAttributedString(text)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.setFillColor(gray: 1, alpha: 1)
            // The bitmap's first row is the picture's top; Core Graphics counts from the bottom.
            context.textPosition = CGPoint(
                x: (CGFloat(width) - bounds.width) / 2 - bounds.minX,
                y: (CGFloat(height) - bounds.height) / 2 - bounds.minY)
            CTLineDraw(line, context)
            return true
        } }
        guard drawn else { throw OneHertzError.writerFailed("could not draw the hold label") }
        return Coverage(bytes: bytes, width: width)
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
