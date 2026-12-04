import AVFoundation
import CoreMedia

/// Makes a playback copy of a master: the same compressed frames, re-timed so every captured
/// frame gets exactly one frame interval. Nothing is re-encoded.
///
/// The copy says it is meant to be played at its full frame rate. QuickTime Player and Photos
/// otherwise treat a movie of 85 fps or more as a slow-motion clip and play its middle at
/// quarter speed. QuickTime Player was seen to honour it; Photos is unchecked
/// (research/2026-11-30/playback-copies).
public enum Retimer {
    public struct Result: Sendable, Equatable {
        public let frames: Int
        public let seconds: Double
    }

    private static func incomplete(_ writer: AVAssetWriter, _ output: URL, _ stop: Feed.Stop? = nil) -> OneHertzError {
        let why = if case .stalled(let limit) = stop {
            "the encoder took no frame for \(limit.components.seconds) s (\(writer.error?.localizedDescription ?? "writer status \(writer.status.rawValue)"))"
        } else {
            writer.error?.localizedDescription ?? "status \(writer.status.rawValue)"
        }
        return .writerFailed("\(why); an incomplete, unplayable copy was left at \(output.path)")
    }

    /// Fails if anything already exists at `output`.
    public static func retime(master: URL, to output: URL, framesPerSecond: Int) async throws -> Result {
        guard (1...240).contains(framesPerSecond) else { throw OneHertzError.invalidFrameRate(framesPerSecond) }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw OneHertzError.outputExists(output.path)
        }

        let asset = AVURLAsset(url: master)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let format = try await track.load(.formatDescriptions).first
        else { throw OneHertzError.noVideoTrack(master.path) }

        return try await withTaskExecutorPreference(BlockingExecutor.shared) {
            let reader = try AVAssetReader(asset: asset)
            let samples = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let provider = reader.outputProvider(for: samples)

            // 256 ticks per frame: 15360 at 60 fps, 30720 at 120 fps.
            let ticks: Int64 = 256
            let scale = CMTimeScale(Int64(framesPerSecond) * ticks)
            let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
            writer.movieTimeScale = scale
            let input = try Guarded.run("setting up the playback copy") { AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format) }
            input.mediaTimeScale = scale
            let fullRate = AVMutableMetadataItem()
            fullRate.identifier = .quickTimeMetadataFullFrameRatePlaybackIntent
            fullRate.dataType = kCMMetadataBaseDataType_UInt8 as String
            fullRate.value = NSNumber(value: UInt8(1))
            writer.metadata = [fullRate]
            let receiver = writer.inputReceiver(for: input)

            do {
                try reader.start()
            } catch {
                throw OneHertzError.readerFailed(error.localizedDescription)
            }
            do {
                try writer.start()
            } catch {
                throw OneHertzError.writerFailed(error.localizedDescription)
            }
            writer.startSession(atSourceTime: .zero)

            var frames: Int64 = 0
            while true {
                let next: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?
                do {
                    next = try await provider.next()
                } catch {
                    throw OneHertzError.readerFailed("\(error.localizedDescription); an incomplete, unplayable copy was left at \(output.path)")
                }
                guard let sample = next else { break }
                let count = sample.sampleCount
                if count == 0 { continue }
                guard count == 1 else {
                    throw OneHertzError.readerFailed("a buffer held \(count) frames; expected one frame per buffer")
                }
                guard let dataSample = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(sample) else {
                    throw OneHertzError.readerFailed("frame \(frames) held unexpected sample content")
                }
                // Build a fresh sample buffer around the same compressed bytes, so any
                // master-time edit-list trims and stale outputPresentationTimeStamp from the
                // reader are dropped.
                let source = dataSample.sampleProperties
                var properties = source
                properties.timings = .sequential(
                    presentationTimeOfFirstSample: CMTime(value: frames * ticks, timescale: scale),
                    uniformDuration: CMTime(value: ticks, timescale: scale))
                var rebuilt = CMReadySampleBuffer(
                    dataBuffer: dataSample.content,
                    formatDescription: dataSample.formatDescription,
                    sampleProperties: properties)
                // That initialiser keeps sizes and timings and drops the per-sample attachments
                // (macOS 27.2), which is where "not a keyframe" lives. Without them the copy
                // marks every frame as a keyframe and a player that seeks decodes from a frame
                // that needs earlier ones. Setting them afterwards holds.
                rebuilt.sampleProperties.attachments = source.attachments
                let retimed = CMReadySampleBuffer(rebuilt)
                do {
                    try await Feed.append(isWriting: { writer.status == .writing }) { try receiver.appendImmediately(retimed) }
                } catch let stop as Feed.Stop {
                    throw incomplete(writer, output, stop)
                } catch {
                    throw incomplete(writer, output)
                }
                frames += 1
            }
            guard reader.status == .completed else {
                throw OneHertzError.readerFailed("\(reader.error?.localizedDescription ?? "status \(reader.status.rawValue)"); an incomplete, unplayable copy was left at \(output.path)")
            }

            receiver.finish()
            writer.endSession(atSourceTime: CMTime(value: frames * ticks, timescale: scale))
            await writer.finishWriting()
            guard writer.status == .completed else { throw incomplete(writer, output) }
            return Result(frames: Int(frames), seconds: Double(frames) / Double(framesPerSecond))
        }
    }
}
