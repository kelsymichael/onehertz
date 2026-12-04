import Foundation

public enum OneHertzError: LocalizedError, Equatable {
    case outputExists(String)
    case displayUnavailable(UInt32)
    case writerFailed(String)
    case readerFailed(String)
    case noVideoTrack(String)
    case invalidFrameRate(Int)
    case invalidShareSettings(String)
    /// An Objective-C exception caught by `Guarded`: what was being done, and the exception.
    case raised(String, String)
    case notRecoverable(String)

    public var errorDescription: String? {
        switch self {
        case .outputExists(let path):
            "\(path) already exists. onehertz never overwrites or deletes files; choose a new path."
        case .displayUnavailable(let id):
            "Display \(id) is not available for capture."
        case .writerFailed(let reason):
            "Writing the movie failed: \(reason)"
        case .readerFailed(let reason):
            "Reading the movie failed: \(reason)"
        case .noVideoTrack(let path):
            "\(path) has no video track."
        case .invalidFrameRate(let fps):
            "\(fps) is not a usable playback rate. Use a whole number from 1 to 240."
        case .invalidShareSettings(let reason):
            "A share copy cannot be made: \(reason)"
        case .raised(let what, let exception):
            "macOS raised an exception while \(what): \(exception)"
        case .notRecoverable(let reason):
            "The recording cannot be recovered: \(reason)"
        }
    }
}
