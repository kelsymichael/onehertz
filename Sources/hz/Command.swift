import Foundation
import OneHertzCore

@main
enum Command {
    static let usage = """
    Usage:
      hz record [--out FOLDER] [--seconds N] [--quality 0-1] [--no-cursor] [--no-context]
                [--no-titles]
          Record the main display, one full-resolution frame per second, until Ctrl-C.
          --no-titles leaves the front window's title out of context.jsonl.
          Default folder: ~/Movies/onehertz/<start time>/
      hz export <FOLDER or master.mov> [--fps 60|120] [--out FILE.mov]
          Make a playback copy: every captured frame gets one frame interval. No re-encode,
          so the copy is as large as the master.
      hz export <FOLDER or master.mov> --share [--speed 60|120|240|480] [--height 1080]
                [--quality 0-1] [--keep-away] [--out FILE.mp4]
          Make a small copy to share: H.264 at 60 fps, scaled down. --speed is how many
          times faster than the recording it plays: 60 keeps every frame, 120 every second.
          It leaves out time away (2 minutes or more with no input and nothing happening
          on screen, and locked time) and holds a marked frame where each gap was;
          --keep-away keeps every frame.
      hz recover <FOLDER>
          For a recording that was not closed (the app quit, or the Mac lost power): count
          the frames that reached master.mov and write the missing summary.json, so the
          recording has a length again. The master is only read.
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
            case "recover":
                arguments.removeFirst()
                try await recover(arguments)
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
            case "--no-titles": options.logsWindowTitles = false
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

    // MARK: recover

    static func recover(_ arguments: [String]) async throws {
        guard arguments.count == 1, let path = arguments.first, !path.hasPrefix("-") else {
            throw UsageError("recover takes one recording folder.")
        }
        let folder = SessionFolder(url: URL(fileURLWithPath: path))
        let summary = try await Recovery.close(folder)
        print("Recovered \(summary.frames) frames (\(Int(summary.seconds)) s) of \(folder.master.path)")
        print("→ \(folder.summary.path)")
    }

    // MARK: export

    static func export(_ arguments: [String]) async throws {
        var source: String?
        var out: String?
        var fps: Int?
        var share = false
        var speed: ShareExporter.Speed?
        var height: Int?
        var quality: Double?
        var keepAway = false
        var parser = Arguments(arguments)
        while let argument = parser.next() {
            switch argument {
            case "--fps":
                guard let value = Int(try parser.value(for: argument)) else { throw UsageError("--fps needs a whole number.") }
                fps = value
            case "--share": share = true
            case "--speed":
                let speeds = ShareExporter.Speed.allCases
                guard let value = Int(try parser.value(for: argument)).flatMap(ShareExporter.Speed.init(rawValue:)) else {
                    throw UsageError("--speed needs one of \(speeds.map { String($0.rawValue) }.joined(separator: ", ")).")
                }
                speed = value
            case "--height":
                let heights = ShareExporter.Preset.heights
                guard let value = Int(try parser.value(for: argument)), heights.contains(value) else {
                    throw UsageError("--height needs a whole number from \(heights.lowerBound) to \(heights.upperBound).")
                }
                height = value
            case "--quality":
                guard let value = Double(try parser.value(for: argument)), (0...1).contains(value) else { throw UsageError("--quality needs a number from 0 to 1.") }
                quality = value
            case "--keep-away": keepAway = true
            case "--out": out = try parser.path(for: argument)
            case _ where argument.hasPrefix("--"): throw UsageError("Unknown option \(argument).")
            case "": throw UsageError("The folder or movie to export is an empty path.")
            default:
                guard source == nil else { throw UsageError("Give one folder or movie.") }
                source = argument
            }
        }
        guard let source else { throw UsageError("Give the session folder or master movie to export.") }
        if share, fps != nil { throw UsageError("A share copy is always 60 fps. Choose its speed with --speed.") }
        if !share, speed != nil || height != nil || quality != nil || keepAway {
            throw UsageError("--speed, --height, --quality and --keep-away belong to --share.")
        }

        var isFolder: ObjCBool = false
        let given = URL(fileURLWithPath: source).standardizedFileURL
        FileManager.default.fileExists(atPath: given.path, isDirectory: &isFolder)
        let master = isFolder.boolValue ? SessionFolder(url: given).master : given
        let folder = master.deletingLastPathComponent()
        let started = ContinuousClock.now
        func elapsed() -> String {
            (ContinuousClock.now - started).formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow))
        }

        if share {
            var preset = ShareExporter.Preset()
            if let speed { preset.speed = speed }
            if let height { preset.height = height }
            if let quality { preset.quality = quality }
            let output = out.map { URL(fileURLWithPath: $0).standardizedFileURL }
                ?? folder.appendingPathComponent(RecordingLibrary.copyName(.share(speed: preset.speed, height: preset.height)))
            let away = keepAway ? TimeAway.none : try await TimeAway.measure(folder: SessionFolder(url: folder))
            // A copy that keeps every frame says so, and the app does not play it in place of one that leaves time away out.
            // Progress on one line, only when a person is watching.
            let watched = isatty(STDERR_FILENO) == 1
            let result = try await ShareExporter.export(master: master, to: output, preset: preset, away: away, keepAll: keepAway) { fraction in
                guard watched else { return }
                try? FileHandle.standardError.write(contentsOf: Data("\r\(Int(fraction * 100))%".utf8))
            }
            if watched { try? FileHandle.standardError.write(contentsOf: Data("\r    \r".utf8)) }
            if result.skippedFrames > 0 {
                print("Left out \(RecordingLibrary.lengthLabel(seconds: Double(result.skippedFrames))) away "
                    + "(\(result.skippedFrames) frames, \(result.holds) marked \(result.holds == 1 ? "gap" : "gaps")).")
            }
            print("\(result.masterFrames) frames → \(result.frames) at \(preset.speed.rawValue)×, "
                + "\(String(format: "%.1f", result.seconds)) s at \(ShareExporter.framesPerSecond) fps, "
                + "\(result.width)×\(result.height), \(String(format: "%.1f", Double(result.bytes) / 1_000_000)) MB, in \(elapsed())")
            print("→ \(output.path)")
            return
        }

        let rate = fps ?? 60
        let output = out.map { URL(fileURLWithPath: $0).standardizedFileURL }
            ?? folder.appendingPathComponent(RecordingLibrary.copyName(.original(framesPerSecond: rate)))
        let result = try await Retimer.retime(master: master, to: output, framesPerSecond: rate)
        print("\(result.frames) frames → \(String(format: "%.1f", result.seconds)) s at \(rate) fps, in \(elapsed())")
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
