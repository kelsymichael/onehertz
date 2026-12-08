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

    /// Estimated pixels that changed between two frames: changed samples times `step`
    /// squared. Nil when the two frames cannot be compared (different sizes or pixel formats,
    /// or a format without a separate luma plane).
    static func pixels(between old: CVPixelBuffer, and new: CVPixelBuffer) -> Int? {
        var samples = Samples()
        _ = samples.update(with: old)
        return samples.update(with: new)
    }

    /// The luma samples of the last frame measured, kept in place of the frame itself.
    ///
    /// A captured 5K frame is an 88 MB surface from the capture stream's small pool. Holding
    /// the previous one only to compare it with the next kept a second surface out of that
    /// pool all recording; its one-in-sixteen luma samples are 1.8 MB of plain memory.
    struct Samples {
        private var format: OSType = 0
        private var width = 0
        private var height = 0
        private var values: [UInt16] = []

        /// Estimated pixels that changed since the frame these samples came from, then keeps
        /// `frame`'s samples for the next call. Nil for the first frame and when the frames
        /// cannot be compared; the samples are replaced either way (kept empty for a format
        /// without a luma plane).
        mutating func update(with frame: CVPixelBuffer) -> Int? {
            let format = CVPixelBufferGetPixelFormatType(frame)
            guard let bytesPerSample = ScreenChange.lumaBytes(format) else {
                self = Samples()
                return nil
            }
            CVPixelBufferLockBaseAddress(frame, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddressOfPlane(frame, 0) else {
                self = Samples()
                return nil
            }
            let width = CVPixelBufferGetWidthOfPlane(frame, 0)
            let height = CVPixelBufferGetHeightOfPlane(frame, 0)
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(frame, 0)
            let columns = (width + step - 1) / step
            let rows = (height + step - 1) / step
            let comparable = format == self.format && width == self.width && height == self.height
                && values.count == columns * rows
            if !comparable {
                self.format = format
                self.width = width
                self.height = height
                values = [UInt16](repeating: 0, count: columns * rows)
            }

            var changed = 0
            values.withUnsafeMutableBufferPointer { kept in
                if bytesPerSample == 2 {
                    // 10-bit samples in the top bits of 16: compare them as 16-bit numbers.
                    let limit = Int((threshold * 65535).rounded())
                    for row in 0..<rows {
                        let line = (base + row * step * rowBytes).assumingMemoryBound(to: UInt16.self)
                        let start = row * columns
                        for column in 0..<columns {
                            let value = line[column * step]
                            if abs(Int(kept[start + column]) - Int(value)) > limit { changed += 1 }
                            kept[start + column] = value
                        }
                    }
                } else {
                    let limit = Int((threshold * 255).rounded())
                    for row in 0..<rows {
                        let line = (base + row * step * rowBytes).assumingMemoryBound(to: UInt8.self)
                        let start = row * columns
                        for column in 0..<columns {
                            let value = UInt16(line[column * step])
                            if abs(Int(kept[start + column]) - Int(value)) > limit { changed += 1 }
                            kept[start + column] = value
                        }
                    }
                }
            }
            return comparable ? changed * step * step : nil
        }
    }

    /// Bytes per luma sample for the bi-planar formats the recorder captures in.
    fileprivate static func lumaBytes(_ format: OSType) -> Int? {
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
