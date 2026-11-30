import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import OneHertzCore

@Test func sourceVersionDetectsUncommittedAddedFiles() throws {
    let root = try Fixtures.newFolder()
    for name in ["Sources", "script"] {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: false)
    }
    try Data("package".utf8).write(to: root.appendingPathComponent("Package.swift"), options: .withoutOverwriting)
    let before = try SourceVersion.fingerprint(at: root)
    // Fixed fixture pins the shasum-compatible manifest used by the packaging script.
    #expect(before == "737bffb1ca53796e219c0a5a8bb7b9f1674479e443ef666214107816b2154bef")
    #expect(try SourceVersion.fingerprint(at: root) == before)
    try Data("new source".utf8).write(to: root.appendingPathComponent("Sources/Added.swift"), options: .withoutOverwriting)
    #expect(try SourceVersion.fingerprint(at: root) != before)
    let after = try SourceVersion.fingerprint(at: root)
    try Data("build instructions".utf8).write(to: root.appendingPathComponent("script/build.sh"), options: .withoutOverwriting)
    #expect(try SourceVersion.fingerprint(at: root) != after)
}

// MARK: Profile

@Test func bestProfileIsTheMostDetailedOneOnOffer() {
    #expect(MasterProfile.best(among: [.main, .main422Ten, .main444Ten]) == .main444Ten)
    #expect(MasterProfile.best(among: [.main, .main422Ten]) == .main422Ten)
    #expect(MasterProfile.best(among: [.main]) == .main)
    // An encoder that reports nothing still gets a profile every HEVC encoder has.
    #expect(MasterProfile.best(among: []) == .main)
}

@Test func tenBitProfilesCaptureFullRange444() {
    #expect(MasterProfile.main444Ten.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange)
    #expect(MasterProfile.main422Ten.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange)
    #expect(MasterProfile.main.pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
}

// MARK: Master

@Test(arguments: Fixtures.profiles)
func masterKeepsEveryFrameAtItsCaptureTime(profile: MasterProfile) async throws {
    let times = [0, 1.01, 2.0, 3.02, 4.0]
    let url = try await Fixtures.master(at: times, in: Fixtures.newFolder(), profile: profile)
    let (samples, format, _) = try await Fixtures.samples(of: url)

    #expect(samples.count == times.count)
    for (sample, expected) in zip(samples, times) {
        #expect(abs(sample.time.seconds - expected) <= 1.0 / Double(MasterWriter.timeScale))
    }
    let size = CMVideoFormatDescriptionGetDimensions(format)
    #expect(size.width == Int32(Fixtures.width) && size.height == Int32(Fixtures.height))
    #expect(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_HEVC)
}

/// The capture's 10-bit buffers are P3 primaries, sRGB curve, BT.601 matrix, full range
/// (measured: research/2026-11-18/live-spike/Spike3-results.txt). These are literals on
/// purpose: changing the constant in the code must fail here.
@Test(arguments: Fixtures.profiles.filter { $0 != .main })
func tenBitMasterIsTaggedAsMeasured(profile: MasterProfile) async throws {
    let url = try await Fixtures.master(at: [0, 1], in: Fixtures.newFolder(), profile: profile)
    let (_, format, _) = try await Fixtures.samples(of: url)
    func tag(_ key: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: key) as? String }
    #expect(tag(kCMFormatDescriptionExtension_ColorPrimaries) == "P3_D65")
    #expect(tag(kCMFormatDescriptionExtension_TransferFunction) == "IEC_sRGB")
    #expect(tag(kCMFormatDescriptionExtension_YCbCrMatrix) == "ITU_R_601_4")
    #expect(CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_FullRangeVideo) as? Bool == true)
}

@Test func masterRefusesAnExistingFile() async throws {
    let url = try await Fixtures.master(at: [0, 1], in: Fixtures.newFolder())
    let before = try Data(contentsOf: url)
    #expect(throws: OneHertzError.outputExists(url.path)) {
        _ = try MasterWriter(url: url, settings: .init(width: Fixtures.width, height: Fixtures.height, profile: Fixtures.bestProfile))
    }
    #expect(try Data(contentsOf: url) == before)
}

@Test func masterDropsAFrameWhoseTimeDoesNotAdvance() async throws {
    let profile = Fixtures.bestProfile
    let writer = try MasterWriter(
        url: try Fixtures.newFolder().appendingPathComponent("master.mov"),
        settings: .init(width: Fixtures.width, height: Fixtures.height, profile: profile))
    #expect(try writer.append(Fixtures.frame(0, for: profile), at: CMTime(value: 1, timescale: 1)))
    #expect(try writer.append(Fixtures.frame(1, for: profile), at: CMTime(value: 1, timescale: 1)) == false)
    #expect(try writer.append(Fixtures.frame(1, for: profile), at: CMTime(value: 1, timescale: 2)) == false)
    #expect(writer.frameCount == 1)
    try await writer.finish()
}

@Test func aFinishedMasterTakesNoMoreFrames() async throws {
    let profile = Fixtures.bestProfile
    let writer = try MasterWriter(
        url: try Fixtures.newFolder().appendingPathComponent("master.mov"),
        settings: .init(width: Fixtures.width, height: Fixtures.height, profile: profile))
    #expect(try writer.append(Fixtures.frame(0, for: profile), at: .zero))
    try await writer.finish()
    // A writer that is no longer writing must say so, not report a dropped frame.
    #expect(throws: OneHertzError.self) {
        _ = try writer.append(Fixtures.frame(1, for: profile), at: CMTime(value: 1, timescale: 1))
    }
    await #expect(throws: OneHertzError.self) { try await writer.finish() }
}

// MARK: The tick

@Test func aStillScreenRepeatsItsLastFrameEveryTick() {
    var latest = LatestFrame<Int>()
    #expect(latest.frame == nil)

    var written: [(frame: Int, repeated: Bool)] = []
    func tick() {
        guard let frame = latest.frame else { return }
        written.append((frame, !latest.isFresh))
        latest.markWritten()
    }

    tick()                              // nothing captured yet: nothing written
    latest.store(1); tick()             // a new frame
    tick(); tick()                      // still screen: the same frame, once per tick
    latest.store(2); latest.store(3)    // two captures between ticks: the newest wins
    tick()
    tick()

    #expect(written.map(\.frame) == [1, 1, 1, 3, 3])
    #expect(written.map(\.repeated) == [false, true, true, false, true])
}

// MARK: Playback copies

@Test(arguments: [60, 120])
func playbackCopyGivesEveryFrameOneInterval(fps: Int) async throws {
    let folder = try Fixtures.newFolder()
    // Capture times are never exactly one second apart, a missed second leaves a gap, and a
    // last interval that is not one second makes the master trim its final frame.
    let master = try await Fixtures.master(at: [0, 0.98, 2.01, 3.0, 6.0, 7.02], in: folder)
    let copy = folder.appendingPathComponent("copy-\(fps).mov")

    let result = try await Retimer.retime(master: master, to: copy, framesPerSecond: fps)
    #expect(result == Retimer.Result(frames: 6, seconds: 6.0 / Double(fps)))

    let original = try await Fixtures.samples(of: master)
    let retimed = try await Fixtures.samples(of: copy)
    #expect(retimed.samples.count == 6)
    for (index, sample) in retimed.samples.enumerated() {
        #expect(sample.time == CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
        #expect(sample.duration == CMTime(value: 1, timescale: CMTimeScale(fps)))
    }
    // No re-encode: the compressed frames are the master's, byte for byte.
    #expect(retimed.samples.map(\.payload) == original.samples.map(\.payload))
    #expect(abs(retimed.frameRate - Float(fps)) < 0.01)
}

@Test func playbackCopyRefusesAnExistingFileAndBadRates() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1], in: folder)
    let before = try Data(contentsOf: master)
    await #expect(throws: OneHertzError.outputExists(master.path)) {
        _ = try await Retimer.retime(master: master, to: master, framesPerSecond: 60)
    }
    #expect(try Data(contentsOf: master) == before)

    let copy = folder.appendingPathComponent("copy.mov")
    for fps in [0, -60, 241] {
        await #expect(throws: OneHertzError.invalidFrameRate(fps)) {
            _ = try await Retimer.retime(master: master, to: copy, framesPerSecond: fps)
        }
    }
    #expect(!FileManager.default.fileExists(atPath: copy.path))
}

/// AVAssetReader blocks its thread while it reads. Run on Swift's cooperative threads, one
/// per CPU core, more reads at once than cores left no thread for the work they wait on, and
/// every one of them waited for ever (CI on the eight-core M1 mini hung).
@Test func morePlaybackCopiesAtOnceThanCoresAllFinish() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1, 2], in: folder)
    let count = ProcessInfo.processInfo.activeProcessorCount * 2
    let frames = try await withThrowingTaskGroup(of: Int.self) { group in
        for index in 0..<count {
            group.addTask {
                let copy = folder.appendingPathComponent("copy-\(index).mov")
                return try await Retimer.retime(master: master, to: copy, framesPerSecond: 60).frames
            }
        }
        return try await group.reduce(0, +)
    }
    #expect(frames == count * 3)
}

// MARK: Session folder

@Test func sessionFolderEqualityIgnoresHowTheURLWasSpelled() throws {
    let root = try Fixtures.newFolder()
    let before = SessionFolder(url: root.appendingPathComponent("s"))
    try before.create()
    let after = SessionFolder(url: root.appendingPathComponent("s"))
    let slashed = SessionFolder(url: URL(fileURLWithPath: root.path + "/s/", isDirectory: true))
    #expect(before == after && before == slashed)
    #expect(before != SessionFolder(url: root.appendingPathComponent("t")))
}

@Test func sessionFolderIsNamedForItsStartTime() {
    // A made-up time and an arbitrary zone ten hours behind UTC, so the name must be local.
    let start = Date(timeIntervalSince1970: 1_767_323_045) // 2026-01-02 03:04:05 UTC
    let root = URL(fileURLWithPath: "/recordings")
    let folder = SessionFolder.standard(startingAt: start, in: root, timeZone: TimeZone(identifier: "Pacific/Honolulu")!)
    #expect(folder.url.path == "/recordings/2026-01-01_17-04-05")
    #expect(folder.master.lastPathComponent == "master.mov")
}

@Test func sessionFolderNeverOverwrites() throws {
    let folder = SessionFolder(url: try Fixtures.newFolder())
    try folder.create()
    try folder.writeNew(["a": 1], to: folder.session)
    #expect(throws: (any Error).self) { try folder.writeNew(["a": 2], to: folder.session) }
    #expect(try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: folder.session)) == ["a": 1])
}

/// A folder that already holds any file of a recording is refused before anything is
/// created, so a start can never leave a new master beside someone else's context log.
@Test(arguments: ["master.mov", "session.json", "context.jsonl", "summary.json"])
func sessionFolderRefusesAFolderThatHoldsARecordingFile(name: String) throws {
    let folder = SessionFolder(url: try Fixtures.newFolder())
    let existing = folder.url.appendingPathComponent(name)
    try Data("kept".utf8).write(to: existing, options: .withoutOverwriting)
    #expect(throws: OneHertzError.outputExists(existing.path)) { try folder.create() }
    #expect(try Data(contentsOf: existing) == Data("kept".utf8))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == [name])
}

// MARK: Context

@Test func contextLogAppendsOneJSONLinePerFrame() throws {
    let url = try Fixtures.newFolder().appendingPathComponent("context.jsonl")
    let log = try ContextLog(url: url)
    let first = ContextSample(frame: 0, t: 0, wall: Date(timeIntervalSince1970: 1_767_323_045.25), repeated: false,
                              app: "com.example.editor", appName: "Editor", idle: 0.5, keys: 12, clicks: 1, scrolls: 0)
    var second = first
    second.frame = 1
    second.t = 1.5
    second.repeated = true
    second.app = nil
    second.appName = nil
    try log.append(first)
    try log.append(second)

    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    #expect(lines.count == 2)
    let decoded = try lines.map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
    #expect(decoded[0]["app"] as? String == "com.example.editor")
    #expect(decoded[0]["keys"] as? Int == 12)
    #expect(decoded[0]["wall"] as? String == "2026-01-02T03:04:05.250Z")
    #expect(decoded[1]["repeated"] as? Bool == true)
    #expect(decoded[1]["app"] == nil)

    #expect(throws: OneHertzError.outputExists(url.path)) { _ = try ContextLog(url: url) }
    #expect(try String(contentsOf: url, encoding: .utf8).split(separator: "\n").count == 2)
}

@Test func contextCountsInputSinceThePreviousSample() throws {
    final class Totals: @unchecked Sendable { var values: [CGEventType: UInt32] = [.keyDown: 100, .leftMouseDown: 10, .rightMouseDown: 5, .scrollWheel: UInt32.max - 1] }
    let totals = Totals()
    let log = try ContextLog(url: try Fixtures.newFolder().appendingPathComponent("context.jsonl")) { totals.values[$0] ?? 0 }

    totals.values[.keyDown] = 142
    totals.values[.leftMouseDown] = 12
    totals.values[.rightMouseDown] = 6
    totals.values[.scrollWheel] = 3   // the system counter wrapped around
    let first = log.sample(frame: 0, at: 0, repeated: false)
    #expect(first.keys == 42 && first.clicks == 3 && first.scrolls == 5)

    let second = log.sample(frame: 1, at: 1, repeated: true)
    #expect(second.keys == 0 && second.clicks == 0 && second.scrolls == 0)
    #expect(second.frame == 1 && second.t == 1 && second.repeated)
}

// MARK: The rule this project exists under

/// onehertz never deletes or overwrites a file. A harness that removed "its old output" once
/// erased a folder of originals; this keeps every such call out of the code and scripts.
@Test func noCodeInThisPackageDeletesOrOverwritesFiles() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func files(_ folder: String, _ extensions: Set<String>) -> [URL] {
        let walker = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? []).filter { extensions.contains($0.pathExtension) }
    }

    // Swift. Spelled in two halves so this file does not trip itself.
    let banned = [
        "remove" + "Item", "trash" + "Item", "replace" + "Item", "move" + "Item", "copy" + "Item",
        "un" + "link", "rm" + "dir(", "remove" + "(", "remove" + "file", "rename" + "(", "rename" + "at", "renamex" + "_np",
        "create" + "File(atPath", "trunc" + "ate", "O_" + "TRUNC", "fop" + "en(", "copy" + "file(",
        "cancel" + "Writing", "FileHandle(for" + "Writing", "FileHandle(for" + "Updating", "NSFile" + "Handle",
        "OutputStream" + "(", ".at" + "omic", "atomic" + "ally:", "Pro" + "cess(", "NS" + "Task", "sys" + "tem(",
        "posix" + "_spawn", "AVAssetExport" + "Session", "recy" + "cle(", "performFile" + "Operation",
    ]
    /// The text of each call `name(...)` in `text`, parentheses balanced.
    func calls(of name: String, in text: String, where keep: (Character?) -> Bool) -> [Substring] {
        var found: [Substring] = []
        var search = text.startIndex
        while let hit = text.range(of: name, range: search..<text.endIndex) {
            search = hit.upperBound
            let before = hit.lowerBound > text.startIndex ? text[text.index(before: hit.lowerBound)] : nil
            guard keep(before) else { continue }
            var depth = 0
            var end = hit.upperBound
            for index in text[text.index(before: hit.upperBound)...].indices {
                if text[index] == "(" { depth += 1 }
                if text[index] == ")" { depth -= 1; if depth == 0 { end = text.index(after: index); break } }
            }
            found.append(text[hit.lowerBound..<end])
        }
        return found
    }
    let swiftFiles = files("Sources", ["swift"]) + files("Tests", ["swift"])
    for file in swiftFiles {
        let text = try String(contentsOf: file, encoding: .utf8)
        for call in banned {
            // The requested local updater launches only the audited, append-only build
            // script. Keep the subprocess ban everywhere else and pin its invocation.
            if file.lastPathComponent == "AppUpdater.swift", call == "Pro" + "cess(" {
                #expect(text.contains("process.arguments = [script.path]"))
                #expect(text.contains("root.appendingPathComponent(\"script/build_app.sh\")"))
                #expect(text.components(separatedBy: call).count == 2)
                continue
            }
            #expect(!text.contains(call), "\(file.lastPathComponent) uses \(call)")
        }
        // Every write of a whole file refuses an existing one; appending to a handle is fine.
        for call in calls(of: ".write" + "(", in: text, where: { _ in true }) where !call.hasPrefix(".write" + "(contentsOf:") {
            #expect(call.contains("withoutOverwriting"), "\(file.lastPathComponent): \(call.prefix(80)) does not refuse an existing file")
        }
        // Every POSIX open creates exclusively. A method called on a value, like NSWorkspace's, is not one.
        let posixOpen = calls(of: "open" + "(", in: text) { before in
            guard let before else { return true }
            return !(before.isLetter || before.isNumber || before == "_" || before == ".")
        } + calls(of: "Darwin." + "op" + "en(", in: text) { _ in true }
        for call in posixOpen {
            #expect(call.contains("O_EXCL"), "\(file.lastPathComponent): \(call.prefix(80)) does not create exclusively")
        }
    }
    #expect(swiftFiles.count >= 13)

    // Scripts and CI.
    let scripts = files("script", ["sh"]) + files(".github", ["yml", "yaml"])
    let forbidden = try Regex(#"(^|[\s;&|(`])(rm|rmdir|mv|ditto|rsync|u[n]link|shred|trunc[a]te|tee|srm)(\s|$)|-delete\b|>\||sed\s+-i|git\s+(clean|reset|checkout\s+--|restore)"#)
    let copy = try Regex(#"(^|[\s;&|(])cp\s"#)
    for file in scripts {
        let text = try String(contentsOf: file, encoding: .utf8)
        if file.pathExtension == "sh" {
            #expect(text.contains("set -o noclobber"), "\(file.lastPathComponent) must set noclobber so > never overwrites")
        }
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let code = line.drop { $0 == " " }
            guard !code.hasPrefix("#") else { continue }
            #expect(line.firstMatch(of: forbidden) == nil, "\(file.lastPathComponent):\(number + 1) can delete or overwrite: \(code)")
            if line.firstMatch(of: copy) != nil {
                #expect(line.contains("cp -n"), "\(file.lastPathComponent):\(number + 1) copies without -n")
            }
        }
    }
    #expect(scripts.count >= 2)
}

// MARK: App icon

/// AppIcon.icon is an Icon Composer document that script/build_app.sh compiles with actool.
/// Icon Composer refuses a document that breaks these rules and only says why once it is
/// opened, so they are checked here. Edit the icon in Icon Composer, not by hand.
@Test func appIconIsACompleteIconComposerDocument() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let icon = root.appendingPathComponent("Sources/OneHertzApp/AppIcon.icon")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: icon.appendingPathComponent("icon.json")))
    let document = try #require(json as? [String: Any])
    let groups = try #require(document["groups"] as? [[String: Any]])
    // Icon Composer shows at most four groups.
    #expect((1...4).contains(groups.count))

    // A base key beside its own specializations ("fill" with "fill-specializations") makes
    // Icon Composer reject the whole file as not in the correct format.
    var images: Set<String> = []
    func walk(_ value: Any, _ path: String) {
        if let object = value as? [String: Any] {
            for (key, child) in object {
                if key.hasSuffix("-specializations") {
                    let base = String(key.dropLast("-specializations".count))
                    #expect(!object.keys.contains(base), "\(path) has both \(base) and \(key)")
                }
                if key == "image-name", let name = child as? String { images.insert(name) }
                if key == "image-name-specializations", let options = child as? [[String: Any]] {
                    images.formUnion(options.compactMap { $0["value"] as? String })
                }
                walk(child, path + "." + key)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() { walk(child, "\(path)[\(index)]") }
        }
    }
    walk(document, "icon.json")

    // Every layer's image is in Assets, and Assets holds nothing else. Finder's .DS_Store is ignored.
    let folder = icon.appendingPathComponent("Assets")
    let assets = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix(".") }
    #expect(Set(assets) == images)
    #expect(images.count >= 4)

    for name in assets {
        let bytes = try Data(contentsOf: folder.appendingPathComponent(name))
        if name.hasSuffix(".svg") {
            #expect(String(decoding: bytes, as: UTF8.self).contains(#"viewBox="0 0 1024 1024""#), "\(name) is not on the 1024 canvas")
            continue
        }
        // Layers line up only on the full 1024 by 1024 canvas. Text and EXIF chunks can carry
        // names, paths and software details that should not ship in a public repository.
        #expect(name.hasSuffix(".png"), "\(name) is neither PNG nor SVG")
        #expect(bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), "\(name) is not a PNG")
        let field: (Int) -> Int = { start in bytes[start..<start + 4].reduce(0) { $0 << 8 | Int($1) } }
        var offset = 8
        var types: [String] = []
        var size: [Int] = []
        while offset + 8 <= bytes.count {
            let type = String(decoding: bytes[offset + 4..<offset + 8], as: UTF8.self)
            if type == "IHDR", offset + 16 <= bytes.count { size = [field(offset + 8), field(offset + 12)] }
            types.append(type)
            offset += 12 + field(offset)
        }
        #expect(size == [1024, 1024], "\(name) is \(size), not 1024 by 1024")
        #expect(types.last == "IEND", "\(name) is cut short")
        let metadata = types.filter { ["tEXt", "iTXt", "zTXt", "eXIf"].contains($0) }
        #expect(metadata.isEmpty, "\(name) carries \(metadata)")
    }
}

// MARK: Updates

/// Public builds update through Sparkle. These are the rules its code signing guide and our
/// release depend on, which a tidy-up could break without any build failing.
@Test func sparkleIsPinnedAndSignedInsideOutOnlyForPublicFeeds() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func read(_ path: String) throws -> String { try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }

    // One exact Sparkle, and Package.resolved agrees, so a new updater is always a reviewed change.
    let manifest = try read("Package.swift")
    let pinned = try #require(manifest.firstMatch(of: #/sparkle-project/Sparkle", exact: "([0-9.]+)"/#)?.output.1)
    #expect(try read("Package.resolved").contains(#""version" : "\#(pinned)""#))

    let build = try read("script/build_app.sh")
    // Nested code is signed before the code that contains it: helpers, framework, app.
    let order = ["XPCServices/Installer.xpc", "XPCServices/Downloader.xpc", "Versions/B/Autoupdate",
                 "Versions/B/Updater.app", #""$FRAMEWORK"; do"#, #"codesign "${SIGN[@]}" "$APP""#]
    let positions = try order.map { try #require(build.range(of: $0)?.lowerBound, "build_app.sh does not sign \($0)") }
    #expect(positions == positions.sorted(), "build_app.sh signs Sparkle out of order")
    // Signing with --deep would give every helper the app's settings. Verifying with it is
    // fine. Any line counts, so --deep added to the SIGN flags or a continued line is caught.
    let code = build.split(separator: "\n").filter { !$0.drop { $0 == " " }.hasPrefix("#") }
    for line in code where line.contains("--deep") {
        #expect(line.contains("--verify"), "build_app.sh signs with --deep: \(line)")
    }
    // Only a public build learns where updates come from, and it insists on signed updates.
    let entries = try #require(build.range(of: #"UPDATE_ENTRIES="<key>SUFeedURL"#))
    #expect(build[..<entries.lowerBound].hasSuffix(#"if [[ "$RELEASE" == "1" && -n "$FEED_URL" ]]; then\#n  "#))
    for key in ["SUPublicEDKey", "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed"] {
        #expect(build[entries.lowerBound...].prefix(400).contains(key), "a public build is missing \(key)")
    }

    // The update and the feed are signed in their final form: the disk image after stapling.
    let release = try read("script/release.sh")
    let stapled = try #require(release.range(of: "stapler staple")?.lowerBound)
    let signed = try #require(release.range(of: #"sign_update" --account "$KEY_ACCOUNT" -p "$DMG""#)?.lowerBound)
    #expect(stapled < signed, "release.sh signs the update before stapling changes it")
}

// MARK: Recording library

@Test func libraryListsRecordingsNewestFirstAndSkipsFoldersWithoutAMaster() async throws {
    let root = try Fixtures.newFolder()
    let older = SessionFolder(url: root.appendingPathComponent("b-older"))
    let newer = SessionFolder(url: root.appendingPathComponent("a-newer"))
    let empty = SessionFolder(url: root.appendingPathComponent("c-no-master"))
    for folder in [older, newer, empty] { try folder.create() }
    try await Fixtures.master(at: [0, 1, 2], in: older.url)
    try await Fixtures.master(at: [0, 1], in: newer.url)
    try empty.writeNew(["only": "a session file"], to: empty.session)
    let summary = ScreenRecorder.Summary(frames: 3, repeatedFrames: 1, droppedFrames: 0, seconds: 3, bytes: 1, interruption: nil)
    try older.writeNew(summary, to: older.summary)
    _ = try await Retimer.retime(master: older.master, to: older.url.appendingPathComponent("timelapse-120fps.mov"), framesPerSecond: 120)
    try Data().write(to: older.url.appendingPathComponent("timelapse-notes.txt"), options: .withoutOverwriting)

    // A minute from now, nothing counts as still being written.
    let later = Date().addingTimeInterval(60)
    let recordings = RecordingLibrary.recordings(in: root, now: later)
    // Newest first by when the master was made, not by folder name.
    #expect(recordings.map(\.name) == ["a-newer", "b-older"])
    #expect(recordings[0].summary == nil && !recordings[0].isInProgress)
    #expect(recordings[1].summary == summary)
    #expect(recordings[1].playbackRates == [120])
    #expect(recordings[1].bytes > 0)
    #expect(RecordingLibrary.recordings(in: root, limit: 1, now: later).map(\.name) == ["a-newer"])
    #expect(RecordingLibrary.recordings(in: root.appendingPathComponent("missing")).isEmpty)

    // Right now the newer master has no summary and was just written: it is still going,
    // and gets no play buttons. So does the folder this app is recording into.
    let now = RecordingLibrary.recordings(in: root, active: older)
    #expect(now.map(\.isInProgress) == [true, true])
    #expect(now.allSatisfy { $0.playbackRates.isEmpty })
}

@Test func anUnfinishedCopyIsNeverPlayedAndNeverReplaced() async throws {
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try await Fixtures.master(at: [0, 1, 2], in: folder.url)
    #expect(RecordingLibrary.isComplete(movie: folder.master))
    #expect(RecordingLibrary.playableCopy(in: folder, framesPerSecond: 60) == nil)

    // A copy cut off part way: the start of a real copy, without its index.
    let scratch = SessionFolder(url: try Fixtures.newFolder())
    let full = scratch.url.appendingPathComponent("full.mov")
    _ = try await Retimer.retime(master: folder.master, to: full, framesPerSecond: 60)
    #expect(RecordingLibrary.isComplete(movie: full))
    let cut = folder.url.appendingPathComponent("timelapse-60fps.mov")
    try Data(try Data(contentsOf: full).prefix(4096)).write(to: cut, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: cut))
    #expect(RecordingLibrary.playableCopy(in: folder, framesPerSecond: 60) == nil)

    // The next attempt gets a new name and leaves the unfinished one alone.
    let next = RecordingLibrary.nextCopyURL(in: folder, framesPerSecond: 60)
    #expect(next.lastPathComponent == "timelapse-60fps-2.mov")
    _ = try await Retimer.retime(master: folder.master, to: next, framesPerSecond: 60)
    #expect(RecordingLibrary.playableCopy(in: folder, framesPerSecond: 60) == next)
    #expect(try Data(contentsOf: cut).count == 4096)
    #expect(RecordingLibrary.nextCopyURL(in: folder, framesPerSecond: 60).lastPathComponent == "timelapse-60fps-3.mov")
    #expect(RecordingLibrary.nextCopyURL(in: folder, framesPerSecond: 120).lastPathComponent == "timelapse-120fps.mov")
    #expect(RecordingLibrary.recordings(in: root, now: Date().addingTimeInterval(60)).first?.playbackRates == [60])

    // Files that are not movies, or are empty, are not complete.
    let text = scratch.url.appendingPathComponent("notes.mov")
    try Data("not a movie at all".utf8).write(to: text, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: text))
    let empty = scratch.url.appendingPathComponent("empty.mov")
    try Data().write(to: empty, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: empty))
    #expect(!RecordingLibrary.isComplete(movie: scratch.url.appendingPathComponent("missing.mov")))
}

@Test func copyNamesRoundTrip() {
    #expect(RecordingLibrary.copyName(framesPerSecond: 60, attempt: 1) == "timelapse-60fps.mov")
    #expect(RecordingLibrary.copyName(framesPerSecond: 120, attempt: 3) == "timelapse-120fps-3.mov")
    #expect(RecordingLibrary.parseCopyName("timelapse-60fps.mov")! == (60, 1))
    #expect(RecordingLibrary.parseCopyName("timelapse-120fps-3.mov")! == (120, 3))
    for name in ["timelapse-fps.mov", "timelapse-0fps.mov", "timelapse-60fps-0.mov", "master.mov", "timelapse-60fps.mov.txt"] {
        #expect(RecordingLibrary.parseCopyName(name) == nil, "\(name)")
    }
}
