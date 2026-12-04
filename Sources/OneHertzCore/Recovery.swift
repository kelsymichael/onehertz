import AVFoundation
import Foundation

/// What can be said about a recording that was never closed: the app quit, the Mac lost
/// power, or the process was killed before `summary.json` was written.
///
/// The master is written in five-second fragments, so everything up to the last few seconds
/// is in the file and plays as it is. Only the summary is missing, and with it the frame
/// count the app names a clip's length by. This reads that back from the master's index and
/// the context log. It never touches the master.
public enum Recovery {
    /// Said in the summary of a recording that was recovered.
    public static let interruption = "not closed cleanly; the last few seconds were not saved"

    /// A master modified this recently may still be recording (`hz record` in another
    /// process). `close` leaves such a folder alone.
    static let settleSeconds: TimeInterval = 60

    /// The summary an unclosed recording would have got, from the frames that reached the
    /// file. Reads the master's index and the context log, not the frames. Writes nothing.
    public static func summary(of folder: SessionFolder) async throws -> ScreenRecorder.Summary {
        let asset = AVURLAsset(url: folder.master)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw OneHertzError.noVideoTrack(folder.master.path)
        }
        let (frames, last): (Int, CMTime) = await withTaskExecutorPreference(BlockingExecutor.shared) {
            var frames = 0
            var last = CMTime.invalid
            if let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() {
                repeat {
                    frames += 1
                    last = cursor.presentationTimeStamp
                } while cursor.stepInDecodeOrder(byCount: 1) == 1
            }
            return (frames, last)
        }
        guard frames > 0, last.isValid else {
            throw OneHertzError.notRecoverable("no frame reached \(folder.master.path)")
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: folder.master.path)[.size] as? Int) ?? 0
        let log = (try? Data(contentsOf: folder.context)) ?? Data()
        return ScreenRecorder.Summary(
            frames: frames, repeatedFrames: repeatedFrames(context: log, frames: frames), droppedFrames: 0,
            // As the recorder counts: the last frame is given one second, like every other.
            seconds: last.seconds + 1, bytes: bytes, interruption: interruption)
    }

    /// Writes the missing `summary.json`, a new file, and returns it. Refuses a recording
    /// that has one, and one whose master changed in the last minute.
    @discardableResult
    public static func close(_ folder: SessionFolder, now: Date = Date()) async throws -> ScreenRecorder.Summary {
        guard !FileManager.default.fileExists(atPath: folder.summary.path) else {
            throw OneHertzError.outputExists(folder.summary.path)
        }
        let modified = try FileManager.default.attributesOfItem(atPath: folder.master.path)[.modificationDate] as? Date
        if let modified, now.timeIntervalSince(modified) < settleSeconds {
            throw OneHertzError.notRecoverable("\(folder.master.path) changed less than a minute ago; it may still be recording")
        }
        let summary = try await summary(of: folder)
        try folder.writeNew(summary, to: folder.summary)
        return summary
    }

    private struct Line: Decodable {
        var frame: Int
        var repeated: Bool?
    }

    /// Frames the log marks as repeats, among those that reached the master. The log is
    /// flushed line by line and can run a few frames past the movie.
    static func repeatedFrames(context: Data, frames: Int) -> Int {
        let decoder = JSONDecoder()
        var repeated: Set<Int> = []
        for row in context.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? decoder.decode(Line.self, from: row), line.repeated == true,
                  line.frame >= 0, line.frame < frames
            else { continue }
            repeated.insert(line.frame)
        }
        return repeated.count
    }
}
