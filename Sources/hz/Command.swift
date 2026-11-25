import Foundation
import OneHertzCore

@main
enum Command {
    static let usage = """
    Usage:
      hz record [--out FOLDER] [--seconds N] [--quality 0-1] [--no-cursor] [--no-context]
          Record the main display, one full-resolution frame per second, until Ctrl-C.
          Default folder: ~/Movies/onehertz/<start time>/
      hz export <FOLDER or master.mov> [--fps 60|120] [--out FILE.mov]
          Make a playback copy: every captured frame gets one frame interval. No re-encode.
      hz --version

    hz never overwrites or deletes a file.
    """

    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        do {
            switch arguments.first {
            case "record":
                arguments.removeFirst()
                try await record(arguments)
            case "export":
                arguments.removeFirst()
                try await export(arguments)
            case "--version":
                print("hz \(OneHertz.version)")
            case nil, "--help", "-h":
                print(usage)
            default:
                throw UsageError("Unknown command \(arguments[0]).")
            }
        } catch let error as UsageError {
            fail("\(error.message)\n\n\(usage)")
        } catch {
            fail("hz: \(error.localizedDescription)")
        }
    }

    // MARK: record

    static func record(_ arguments: [String]) async throws {
        var options = ScreenRecorder.Options()
        var out: String?
        var seconds: Double?
        var parser = Arguments(arguments)
        while let argument = parser.next() {
            switch argument {
            case "--out": out = try parser.path(for: argument)
            case "--seconds":
                guard let value = Double(try parser.value(for: argument)), value >= 1, value <= 31 * 86400 else {
                    throw UsageError("--seconds needs a number from 1 to 2678400 (31 days). Leave it out to record until Ctrl-C.")
                }
                seconds = value
            case "--quality":
                guard let value = Double(try parser.value(for: argument)), (0...1).contains(value) else { throw UsageError("--quality needs a number from 0 to 1.") }
                options.quality = value
            case "--no-cursor": options.showsCursor = false
            case "--no-context": options.recordsContext = false
            default: throw UsageError("Unknown option \(argument).")
            }
        }

        let folder = out.map { SessionFolder(url: URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL) }
            ?? SessionFolder.standard(startingAt: Date())
        let recorder = ScreenRecorder(folder: folder, options: options)

        // The first Ctrl-C, kill or closed terminal closes the movie properly. After that the
        // signals get their normal meaning back, so a second one ends a stop that hangs.
        let (stops, stop) = AsyncStream.makeStream(of: String.self)
        let caught = [SIGINT, SIGTERM, SIGHUP]
        let signals = caught.map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { stop.yield("stopped") }
            source.resume()
            return source
        }

        let session = try await recorder.start { reason in stop.yield("interrupted: \(reason)") }
        print("Recording display \(session.displayID) at \(session.width)×\(session.height), \(session.profile.rawValue)")
        print("→ \(folder.url.path)")
        print(seconds.map { "Stops after \(String(format: "%g", $0)) s, or press Ctrl-C." } ?? "Press Ctrl-C to stop.")

        if let seconds {
            Task {
                // Time asleep does not count: the recording does not advance then either.
                try? await Task.sleep(for: .seconds(seconds), clock: .suspending)
                stop.yield("finished")
            }
        }
        var reason = "stopped"
        for await event in stops {
            reason = event
            break
        }
        signals.forEach { $0.cancel() }
        caught.forEach { signal($0, SIG_DFL) }

        let summary = try await recorder.stop()
        let megabytes = Double(summary.bytes) / 1_000_000
        let perFrame = summary.frames > 0 ? Double(summary.bytes) / Double(summary.frames) / 1000 : 0
        print("\(reason.prefix(1).uppercased() + reason.dropFirst()): \(summary.frames) frames in \(Int(summary.seconds)) s, "
            + String(format: "%.1f MB (%.0f KB per frame)", megabytes, perFrame)
            + ", \(summary.repeatedFrames) repeated, \(summary.droppedFrames) dropped")
        print("Play it back with: \"\(CommandLine.arguments[0])\" export \"\(folder.url.path)\" --fps 60")
        if let interruption = summary.interruption {
            // The movie is closed and playable, but it is shorter than was asked for.
            try? FileHandle.standardError.write(contentsOf: Data("hz: the recording was cut short: \(interruption)\n".utf8))
            exit(3)
        }
    }

    // MARK: export

    static func export(_ arguments: [String]) async throws {
        var source: String?
        var out: String?
        var fps = 60
        var parser = Arguments(arguments)
        while let argument = parser.next() {
            switch argument {
            case "--fps":
                guard let value = Int(try parser.value(for: argument)) else { throw UsageError("--fps needs a whole number.") }
                fps = value
            case "--out": out = try parser.path(for: argument)
            case _ where argument.hasPrefix("--"): throw UsageError("Unknown option \(argument).")
            case "": throw UsageError("The folder or movie to export is an empty path.")
            default:
                guard source == nil else { throw UsageError("Give one folder or movie.") }
                source = argument
            }
        }
        guard let source else { throw UsageError("Give the session folder or master movie to export.") }

        var isFolder: ObjCBool = false
        let given = URL(fileURLWithPath: source).standardizedFileURL
        FileManager.default.fileExists(atPath: given.path, isDirectory: &isFolder)
        let master = isFolder.boolValue ? SessionFolder(url: given).master : given
        let output = out.map { URL(fileURLWithPath: $0).standardizedFileURL }
            ?? master.deletingLastPathComponent().appendingPathComponent("timelapse-\(fps)fps.mov")

        let started = ContinuousClock.now
        let result = try await Retimer.retime(master: master, to: output, framesPerSecond: fps)
        let elapsed = ContinuousClock.now - started
        print("\(result.frames) frames → \(String(format: "%.1f", result.seconds)) s at \(fps) fps, in \(elapsed.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow)))")
        print("→ \(output.path)")
    }

    // MARK: plumbing

    struct UsageError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    struct Arguments {
        private var remaining: ArraySlice<String>
        init(_ arguments: [String]) { remaining = arguments[...] }

        mutating func next() -> String? { remaining.popFirst() }

        mutating func value(for option: String) throws -> String {
            guard let value = remaining.popFirst() else { throw UsageError("\(option) needs a value.") }
            return value
        }

        /// An empty path would resolve to the current folder. Refuse it.
        mutating func path(for option: String) throws -> String {
            let value = try value(for: option)
            guard !value.isEmpty, !value.hasPrefix("--") else { throw UsageError("\(option) needs a path.") }
            return value
        }
    }

    static func fail(_ message: String) -> Never {
        try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
        exit(EXIT_FAILURE)
    }
}
