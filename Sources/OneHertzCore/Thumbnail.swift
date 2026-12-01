import AVFoundation
import CoreGraphics

/// A recording's card picture: one frame of its master, decoded small in memory. Nothing is
/// written to disk.
public enum Thumbnail {
    /// How far from the asked-for second the frame may be: half the master's keyframe
    /// interval (60 frames, a minute), so a keyframe is always in reach and nothing else
    /// needs decoding first. With 5 s to spare, the middle of a minute of a 5K master took
    /// about 200 ms, decoded up from the keyframe before it; with 30 s, 35 to 50 ms
    /// (research/2026-12-01/previews).
    static let tolerance = CMTime(value: 30, timescale: 1)

    /// A picture of the recording for its card: one frame of the master, decoded at most
    /// `maxPixelSize` on its longer side, never enlarged, within half a minute of `seconds`.
    /// 8-bit Display P3. Throws if the master is missing or cannot be read. A master still
    /// being written is not supported.
    public static func image(master: URL, at seconds: Double, maxPixelSize: Int = 640) async throws -> CGImage {
        guard FileManager.default.fileExists(atPath: master.path) else {
            throw OneHertzError.readerFailed("there is no movie at \(master.path)")
        }
        let asset = AVURLAsset(url: master)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw OneHertzError.noVideoTrack(master.path)
        }
        let range = try await track.load(.timeRange)
        // Kept inside the track, where the generator has frames to choose from.
        let latest = max(range.start.seconds, range.end.seconds - 0.5)
        let wanted = min(max(seconds.isNaN ? 0 : seconds, range.start.seconds), latest)
        // The generator calls back on its own queue; the executor is for whatever it may
        // block on first, as with the readers (see `BlockingExecutor`).
        let decoded = try await withTaskExecutorPreference(BlockingExecutor.shared) {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            let side = CGFloat(max(1, maxPixelSize))
            generator.maximumSize = CGSize(width: side, height: side)
            generator.requestedTimeToleranceBefore = tolerance
            generator.requestedTimeToleranceAfter = tolerance
            return try await generator.image(at: CMTime(seconds: wanted, preferredTimescale: MasterWriter.timeScale)).image
        }
        return displayP3(decoded) ?? decoded
    }

    /// The generator's picture has 16 bits a channel, in a colour space it builds from the
    /// master's tags (P3 primaries, sRGB curve: Display P3 without the name). Drawn into
    /// 8-bit Display P3 it takes half the memory and says plainly what it is.
    static func displayP3(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// Which second to show: the middle of the longest stretch that is not time away, else
    /// the middle of the recording. `frames` is the master's frame count; the master has one
    /// frame a second, so a frame's index is about its second.
    public static func representativeSecond(frames: Int, away: TimeAway?) -> Double {
        guard frames > 0 else { return 0 }
        var longest = 0..<0
        var start = 0
        // The stretches between spans, and after the last; the first of equal ones wins.
        for span in (away?.spans ?? []) + [frames..<frames] {
            let end = min(span.lowerBound, frames)
            if end - start > longest.count { longest = start..<end }
            start = max(start, min(span.upperBound, frames))
        }
        let stretch = longest.isEmpty ? 0..<frames : longest
        return Double(stretch.lowerBound + stretch.upperBound) / 2
    }
}
