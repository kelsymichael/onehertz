import AppKit
import Foundation
import OneHertzGuard

/// Runs calls that can raise an Objective-C exception, and throws it as a Swift error.
///
/// An exception nobody catches ends the process, and with it a recording in progress: on
/// macOS 27.2.1 laying out the menu-bar item's text raised `NSInvalidArgumentException`
/// from inside Core Text, twice, mid-recording (research/2026-12-04/quit-while-recording).
/// Swift has no way to catch one, so the calls known to raise go through here: text layout,
/// and making an `AVAssetWriterInput`.
///
/// It is not enough for text: the exception Core Text raises from inside its own code goes
/// past every handler, this one included, and ends the process (the app quit a third time
/// on 2026-12-09 with the raise under `Guarded.run`; research/2026-12-09/menu-bar-font).
/// What stops that raise is never giving Core Text a nil font: see `HeldFont`.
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

/// The monospaced system font, made once and kept for the life of the process.
///
/// `NSFont.monospacedSystemFont(ofSize:weight:)` returns nil now and then when nothing holds
/// the font from the call before (measured on macOS 27.2.1: up to 2,810 of 200,000 calls;
/// never with one held, and never from the other system-font calls). Swift takes the nil
/// for a font, the attribute dictionary carries it to Core Text, and Core Text raises an
/// exception no handler sees. So text that is drawn again and again asks here: the font is
/// made through a call Swift knows can fail, kept once it exists, and `value` is nil until
/// then (the caller draws no text that time).
public final class HeldFont: @unchecked Sendable {
    private let size: CGFloat
    private let weight: NSFont.Weight
    private let lock = NSLock()
    private var font: NSFont?

    public init(monospacedOfSize size: CGFloat, weight: NSFont.Weight) {
        self.size = size
        self.weight = weight
    }

    public var value: NSFont? {
        lock.withLock {
            if font == nil { font = OHZMonospacedSystemFont(size, weight) }
            return font
        }
    }
}
