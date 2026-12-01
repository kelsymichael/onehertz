import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

/// The live preview card's picture: the frame the recorder holds, scaled down and converted to
/// RGB in memory. Nothing is written to disk.
public enum FramePreview {
    /// A small RGB picture of a captured frame for the live preview card: at most `maxWidth`
    /// pixels wide, aspect kept, never enlarged. Nil if the frame cannot be converted.
    ///
    /// VideoToolbox converts by the frame's own tags: the BT.601 matrix that `ColourTags`
    /// puts on the capture's 10-bit buffers, or what the capture stream put on 8-bit ones.
    /// The pixels keep the frame's primaries and curve (Display P3 for a capture), and the
    /// picture's colour space says so.
    public static func image(of frame: CVReadOnlyPixelBuffer, maxWidth: Int = 480) -> CGImage? {
        frame.withUnsafeBuffer { source in image(of: source, maxWidth: maxWidth) }
    }

    /// The preview's size for a frame of `width` × `height`.
    static func size(width: Int, height: Int, maxWidth: Int) -> (width: Int, height: Int) {
        let wide = max(1, min(width, maxWidth))
        let tall = max(1, Int((Double(height) * Double(wide) / Double(max(1, width))).rounded()))
        return (wide, tall)
    }

    private static func image(of source: CVPixelBuffer, maxWidth: Int) -> CGImage? {
        let (width, height) = size(
            width: CVPixelBufferGetWidth(source), height: CVPixelBufferGetHeight(source), maxWidth: maxWidth)
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &created) == kCVReturnSuccess,
              let small = created
        else { return nil }

        // A session per picture, so two calls at once never share one. The 3 ms a 5K frame
        // takes includes making it (research/2026-12-01/previews).
        var made: VTPixelTransferSession?
        guard VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &made) == noErr,
              let session = made
        else { return nil }
        defer { VTPixelTransferSessionInvalidate(session) }
        guard VTPixelTransferSessionTransferImage(session, from: source, to: small) == noErr else { return nil }

        CVPixelBufferLockBaseAddress(small, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(small, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(small) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(small)
        // Copied, so the picture does not hold on to the pixel buffer.
        let pixels = Data(bytes: base, count: rowBytes * height)
        guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
            space: colourSpace(of: source),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The colour space the frame's tags describe. An untagged frame is taken as Display P3,
    /// the colour space the capture stream is asked for.
    static func colourSpace(of source: CVPixelBuffer) -> CGColorSpace {
        let primaries = CVBufferCopyAttachment(source, kCVImageBufferColorPrimariesKey, nil) as? String
        let transfer = CVBufferCopyAttachment(source, kCVImageBufferTransferFunctionKey, nil) as? String
        let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let isDisplayP3 = primaries == kCVImageBufferColorPrimaries_P3_D65 as String
            && transfer == kCVImageBufferTransferFunction_sRGB as String
        if isDisplayP3 || (primaries == nil && transfer == nil) { return displayP3 }
        let attachments = CVBufferCopyAttachments(source, .shouldPropagate)
        return attachments.flatMap { CVImageBufferCreateColorSpaceFromAttachments($0)?.takeRetainedValue() } ?? displayP3
    }
}
