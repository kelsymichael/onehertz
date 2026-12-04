import Foundation
import OneHertzGuard

/// Runs calls that can raise an Objective-C exception, and throws it as a Swift error.
///
/// An exception nobody catches ends the process, and with it a recording in progress: on
/// macOS 27.2.1 laying out the menu-bar item's text raised `NSInvalidArgumentException`
/// from inside Core Text, twice, mid-recording (research/2026-12-04/quit-while-recording).
/// Swift has no way to catch one, so the calls known to raise go through here: text layout,
/// and making an `AVAssetWriterInput`.
public enum Guarded {
    /// `what` names the work in the error: "drawing the menu-bar item".
    public static func run<Value>(_ what: String, _ work: () throws -> Value) throws -> Value {
        var result: Result<Value, any Error>?
        let raised = OHZCatching {
            result = Result { try work() }
        }
        if let raised {
            throw OneHertzError.raised(what, "\(raised.name.rawValue): \(raised.reason ?? "no reason given")")
        }
        guard let result else { throw OneHertzError.raised(what, "the work did not run") }
        return try result.get()
    }
}
