import CoreVideo

/// How much of the screen changed between two captured frames. It compares the luma plane
/// at every `step`th pixel across and down, and keeps no pixels: only the count.
///
/// This is what tells "nobody is here" from "nobody is typing, but something is rendering":
/// an agent's 30-pixel spinner moves about 300 to 560 pixels a second, a status line with a
/// timer 300 to 1,600, a streaming pane tens of thousands. A screen left alone moves none
/// (research/2026-12-01/time-away).
enum ScreenChange {
    /// Every `step`th pixel across and down is compared: one in sixteen.
    static let step = 4

    /// A luma change larger than this share of full scale counts. Twice the most the master's
    /// compression noise ever moved a still screen (12 of 255), so a change measured on the
    /// master and one measured live mean the same thing.
    static let threshold = 24.0 / 255.0

    /// Estimated pixels that changed: changed samples times `step` squared. Nil when the two
    /// frames cannot be compared (different sizes or pixel formats, or a format without a
    /// separate luma plane).
    static func pixels(between old: CVPixelBuffer, and new: CVPixelBuffer) -> Int? {
        let format = CVPixelBufferGetPixelFormatType(new)
        guard CVPixelBufferGetPixelFormatType(old) == format,
              CVPixelBufferGetWidth(old) == CVPixelBufferGetWidth(new),
              CVPixelBufferGetHeight(old) == CVPixelBufferGetHeight(new),
              let bytesPerSample = lumaBytes(format)
        else { return nil }

        CVPixelBufferLockBaseAddress(old, .readOnly)
        CVPixelBufferLockBaseAddress(new, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(new, .readOnly)
            CVPixelBufferUnlockBaseAddress(old, .readOnly)
        }
        guard let oldBase = CVPixelBufferGetBaseAddressOfPlane(old, 0),
              let newBase = CVPixelBufferGetBaseAddressOfPlane(new, 0)
        else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(new, 0)
        let height = CVPixelBufferGetHeightOfPlane(new, 0)
        let oldRow = CVPixelBufferGetBytesPerRowOfPlane(old, 0)
        let newRow = CVPixelBufferGetBytesPerRowOfPlane(new, 0)

        var changed = 0
        if bytesPerSample == 2 {
            // 10-bit samples in the top bits of 16: compare them as 16-bit numbers.
            let limit = Int((threshold * 65535).rounded())
            for y in stride(from: 0, to: height, by: step) {
                let a = (oldBase + y * oldRow).assumingMemoryBound(to: UInt16.self)
                let b = (newBase + y * newRow).assumingMemoryBound(to: UInt16.self)
                for x in stride(from: 0, to: width, by: step) where abs(Int(a[x]) - Int(b[x])) > limit {
                    changed += 1
                }
            }
        } else {
            let limit = Int((threshold * 255).rounded())
            for y in stride(from: 0, to: height, by: step) {
                let a = (oldBase + y * oldRow).assumingMemoryBound(to: UInt8.self)
                let b = (newBase + y * newRow).assumingMemoryBound(to: UInt8.self)
                for x in stride(from: 0, to: width, by: step) where abs(Int(a[x]) - Int(b[x])) > limit {
                    changed += 1
                }
            }
        }
        return changed * step * step
    }

    /// Bytes per luma sample for the bi-planar formats the recorder captures in.
    private static func lumaBytes(_ format: OSType) -> Int? {
        switch format {
        case kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange,
             kCVPixelFormatType_422YpCbCr10BiPlanarFullRange, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,
             kCVPixelFormatType_420YpCbCr10BiPlanarFullRange, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:
            2
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            1
        default:
            nil
        }
    }
}
