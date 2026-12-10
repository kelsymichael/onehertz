import AVFoundation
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

/// Keyframes every third frame, so a short master has several and frames between them.
private func masterWithSeveralKeyframes(in folder: URL) async throws -> URL {
    try await Fixtures.master(at: (0..<8).map(Double.init), in: folder, keyFrameInterval: 3)
}

/// A sample buffer rebuilt around the same bytes comes back without its per-sample
/// attachments, and a copy written from those marks every frame as a keyframe (measured:
/// 2201 keyframes in a copy against 37 in its master, research/2026-11-30/playback-copies).
@Test(arguments: [60, 120])
func playbackCopyKeepsTheMastersKeyframes(fps: Int) async throws {
    let folder = try Fixtures.newFolder()
    let master = try await masterWithSeveralKeyframes(in: folder)
    let copy = folder.appendingPathComponent("copy-\(fps).mov")
    _ = try await Retimer.retime(master: master, to: copy, framesPerSecond: fps)

    let original = try await Fixtures.samples(of: master).samples.map(\.sync)
    let retimed = try await Fixtures.samples(of: copy).samples.map(\.sync)
    // Only a test if the master has both kinds of frame.
    #expect(original.filter { $0 }.count >= 2 && original.contains(false))
    #expect(retimed == original)
}

/// What scrubbing does: start reading at a frame that is not a keyframe. A copy that calls
/// every frame a keyframe starts decoding right there, without the frames it depends on.
@Test func seekingIntoAPlaybackCopyShowsTheSamePictureAsPlayingToIt() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await masterWithSeveralKeyframes(in: folder)
    let copy = folder.appendingPathComponent("copy.mov")
    _ = try await Retimer.retime(master: master, to: copy, framesPerSecond: 60)

    let sync = try await Fixtures.samples(of: master).samples.map(\.sync)
    let between = try #require(sync.lastIndex(of: false))
    let time = CMTime(value: CMTimeValue(between), timescale: 60)
    let played = try await Fixtures.picture(of: copy, at: time, seeking: false)
    let sought = try await Fixtures.picture(of: copy, at: time, seeking: true)
    #expect(played != nil && sought == played)
}

/// QuickTime Player and Photos play a movie of 85 fps or more as a slow-motion clip: the
/// middle at quarter speed, the start and end at full speed. Seen in QuickTime Player on
/// macOS 27.2 at 90 and 120 fps without this metadata, and not at 120 fps with it
/// (research/2026-11-30/playback-copies). Every copy carries it, whatever its rate.
@Test(arguments: [60, 120])
func playbackCopyAsksToBePlayedAtFullFrameRate(fps: Int) async throws {
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1, 2], in: folder)
    let copy = folder.appendingPathComponent("copy-\(fps).mov")
    _ = try await Retimer.retime(master: master, to: copy, framesPerSecond: fps)

    let items = try await AVURLAsset(url: copy).load(.metadata)
    let intent = try #require(items.first { $0.identifier == .quickTimeMetadataFullFrameRatePlaybackIntent })
    #expect(try await intent.load(.numberValue) == 1)
    #expect(intent.dataType == kCMMetadataBaseDataType_UInt8 as String)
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

// MARK: Share copies

/// Grey frames, each a step brighter than the one before, so a decoded frame says which
/// captured frame it came from.
private func greyMaster(frames: Int, in folder: URL) async throws -> URL {
    let profile = Fixtures.bestProfile
    // Capture times are never exactly one second apart.
    let times = (0..<frames).map { Double($0) + [0, 0.02, -0.01][$0 % 3] }
    return try await Fixtures.master(at: times, in: folder, profile: profile) { index in
        let level = greyLevel(index)
        return Fixtures.flat(red: level, green: level, blue: level, for: profile)
    }
}

private func greyLevel(_ index: Int) -> Double { 0.1 + 0.05 * Double(index) }

/// A share copy decodes, so its speed is a frame step: 60x keeps every captured frame,
/// 120x every second one. It is 60 fps whatever the speed, under the 85 fps at which Apple's
/// players slow a movie down.
@Test(arguments: ShareExporter.Speed.allCases)
func shareCopyKeepsOneFrameInEachStep(speed: ShareExporter.Speed) async throws {
    let folder = try Fixtures.newFolder()
    let master = try await greyMaster(frames: 17, in: folder)
    let copy = folder.appendingPathComponent("share.mp4")
    let expected = [ShareExporter.Speed.x60: 17, .x120: 9, .x240: 5, .x480: 3][speed]!
    #expect(speed.frames(from: 17) == expected)

    let result = try await ShareExporter.export(master: master, to: copy, preset: .init(height: 180, speed: speed))
    #expect(result.frames == expected && result.masterFrames == 17)
    #expect(result.seconds == Double(expected) / 60)
    #expect(result.bytes == (try FileManager.default.attributesOfItem(atPath: copy.path)[.size] as? Int))

    let written = try await Fixtures.samples(of: copy)
    #expect(written.samples.count == expected)
    for (index, sample) in written.samples.enumerated() {
        #expect(sample.time == CMTime(value: CMTimeValue(index), timescale: 60))
        #expect(sample.duration == CMTime(value: 1, timescale: 60))
    }
    #expect(abs(written.frameRate - 60) < 0.01)

    // Frame k of the copy is captured frame k times the step: grey in, the same grey out,
    // moved from full to limited range.
    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == expected)
    for (index, picture) in pictures.enumerated() {
        let grey = 16 + 219 * greyLevel(index * speed.frameStep)
        #expect(abs(picture.luma - grey) < 3, "frame \(index) at \(speed.rawValue)x: \(picture.luma), expected \(grey)")
    }
}

@Test func shareSpeedsAreFrameStepsAtSixtyFramesPerSecond() {
    #expect(ShareExporter.framesPerSecond == 60)
    #expect(ShareExporter.Speed.allCases.map(\.rawValue) == [60, 120, 240, 480])
    #expect(ShareExporter.Speed.allCases.map(\.frameStep) == [1, 2, 4, 8])
    #expect(ShareExporter.Speed.x480.frames(from: 0) == 0)
    #expect(ShareExporter.Speed.x480.frames(from: 1) == 1)
    #expect(ShareExporter.Speed.x480.frames(from: 8) == 1)
    #expect(ShareExporter.Speed.x480.frames(from: 9) == 2)
    #expect(ShareExporter.Speed.x60.frames(from: 2201) == 2201)
}

/// H.264 High, 8-bit 4:2:0, limited range, in an MPEG-4 file: what every browser, phone and
/// chat app plays. The master's own full-range 4:4:4 buffers handed to the encoder give a
/// full-range file instead (research/2026-11-30/share-export).
@Test func shareCopyIsSmallLimitedRangeH264WithAKeyframeEveryTwoSeconds() async throws {
    let folder = try Fixtures.newFolder()
    // Long enough to hold a second keyframe.
    let master = try await Fixtures.master(at: (0..<125).map(Double.init), in: folder)
    let copy = folder.appendingPathComponent("share.mp4")
    let result = try await ShareExporter.export(master: master, to: copy, preset: .init(height: 180))
    #expect(result.width == 320 && result.height == 180 && result.frames == 125)

    let (samples, format, _) = try await Fixtures.samples(of: copy)
    let size = CMVideoFormatDescriptionGetDimensions(format)
    #expect(size.width == 320 && size.height == 180)
    #expect(CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264)
    // The second byte of the decoder configuration is the profile: 100 is High, which is
    // 8-bit 4:2:0 by definition.
    let atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
    let configuration = try #require(atoms?["avcC"] as? Data)
    #expect(configuration.count > 3 && configuration[configuration.startIndex + 1] == 100)
    #expect(CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_FullRangeVideo) as? Bool != true)
    func tag(_ key: CFString) -> String? { CMFormatDescriptionGetExtension(format, extensionKey: key) as? String }
    // Literals on purpose: changing the constants in the code must fail here.
    #expect(tag(kCMFormatDescriptionExtension_ColorPrimaries) == "ITU_R_709_2")
    #expect(tag(kCMFormatDescriptionExtension_TransferFunction) == "IEC_sRGB")
    #expect(tag(kCMFormatDescriptionExtension_YCbCrMatrix) == "ITU_R_709_2")

    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == 125)
    #expect(pictures.allSatisfy { $0.pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange })
    #expect(pictures.allSatisfy { $0.width == 320 && $0.height == 180 })

    // A player can start at frame 0 and at frame 120, and never waits longer than that.
    let keyframes = samples.indices.filter { samples[$0].sync }
    #expect(keyframes.contains(0) && keyframes.contains(120))
    #expect(zip(keyframes, keyframes.dropFirst()).allSatisfy { $1 - $0 <= ShareExporter.keyFrameInterval })
    #expect(keyframes.count < samples.count / 2)
    // The index sits where `isComplete` looks for it, and the name says nothing about speed.
    #expect(RecordingLibrary.isComplete(movie: copy))
}

@Test func shareCopyKeepsTheMastersShapeAndNeverEnlargesIt() async throws {
    #expect(ShareExporter.size(masterWidth: 5120, masterHeight: 2880, height: 1080) == (1920, 1080))
    #expect(ShareExporter.size(masterWidth: 5120, masterHeight: 2880, height: 1440) == (2560, 1440))
    #expect(ShareExporter.size(masterWidth: 3456, masterHeight: 2234, height: 1080) == (1670, 1080))
    #expect(ShareExporter.size(masterWidth: 640, masterHeight: 360, height: 1080) == (640, 360))
    #expect(ShareExporter.size(masterWidth: 641, masterHeight: 361, height: 1080) == (640, 360))
    #expect(ShareExporter.size(masterWidth: 640, masterHeight: 360, height: 181) == (320, 180))

    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1], in: folder)
    let result = try await ShareExporter.export(master: master, to: folder.appendingPathComponent("share.mp4"))
    #expect(result.width == Fixtures.width && result.height == Fixtures.height)
}

/// An input made with settings the writer does not allow raises an exception Swift cannot
/// catch, and the writer has agreed to settings it then could not start (AV1 in a `.mov`).
/// So the settings are asked about at each size on offer, and the default one is run for real.
@Test func shareSettingsAreAcceptedAndTheDefaultPresetReallyEncodes() async throws {
    let folder = try Fixtures.newFolder()
    for (width, height) in [(1920, 1080), (2560, 1440), (3840, 2160), (320, 180)] {
        let writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("unused-\(height).mp4"), fileType: .mp4)
        let settings = ShareExporter.settings(width: width, height: height, quality: ShareExporter.Preset().quality)
        #expect(writer.canApply(outputSettings: settings, forMediaType: .video), "\(width)×\(height)")
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)

    let preset = ShareExporter.Preset()
    #expect(preset.height == 1080 && preset.quality == 0.56 && preset.speed == .x60)
    let profile = Fixtures.bestProfile
    let master = try await Fixtures.master(at: [0, 1, 2], in: folder, profile: profile, width: 2560, height: 1440)
    let copy = folder.appendingPathComponent("share.mp4")
    let result = try await ShareExporter.export(master: master, to: copy, preset: preset)
    #expect(result.width == 1920 && result.height == 1080 && result.frames == 3)
    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == 3 && pictures.allSatisfy { $0.width == 1920 && $0.height == 1080 })
    // High profile at level 4.2, the lowest that allows 1080p at 60 fps. Left to itself the
    // encoder says 4.0, which stops at 30 fps.
    let format = try await Fixtures.samples(of: copy).format
    let atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
    let configuration = try #require(atoms?["avcC"] as? Data)
    #expect(Array(configuration.prefix(4)).count == 4 && configuration[configuration.startIndex + 1] == 100)
    #expect(configuration[configuration.startIndex + 3] == 42)
}

/// The master is Display P3; the copy says BT.709. Saying so without converting the pixels
/// leaves every saturated colour wrong. Each patch is a Display P3 colour that BT.709 can
/// show; `converted` is what independent arithmetic gives for it (sRGB curve to linear
/// light, P3 to BT.709 primaries, back through the curve, BT.709 matrix, limited range), and
/// `relabelled` is what the same pixels are when only the label changes
/// (research/2026-11-30/share-export/expected-colours.py).
@Test(arguments: Fixtures.profiles.filter { $0 != .main })
func shareCopyConvertsDisplayP3ToBT709(profile: MasterProfile) async throws {
    typealias Triple = (Double, Double, Double)
    let patches: [(name: String, p3: Triple, converted: Triple, relabelled: Triple)] = [
        ("grey", (0.5, 0.5, 0.5), (125.5, 128.0, 128.0), (125.5, 128.0, 128.0)),
        ("red", (0.80, 0.25, 0.20), (87.3, 107.3, 205.3), (95.6, 108.3, 190.1)),
        ("blue", (0.25, 0.35, 0.85), (95.6, 190.6, 107.6), (95.9, 186.6, 111.7)),
        ("pink", (0.9, 0.5, 0.7), (146.1, 141.8, 180.4), (147.3, 140.1, 170.7)),
    ]
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: (0..<patches.count).map(Double.init), in: folder, profile: profile) { index in
        let colour = patches[index].p3
        return Fixtures.flat(red: colour.0, green: colour.1, blue: colour.2, for: profile)
    }
    let copy = folder.appendingPathComponent("share.mp4")
    // The master's own size, so nothing but the colour changes.
    _ = try await ShareExporter.export(master: master, to: copy, preset: .init(height: Fixtures.height))

    let pictures = try await Fixtures.pictures(of: copy)
    #expect(pictures.count == patches.count)
    let tolerance = 3.0
    for (patch, picture) in zip(patches, pictures) {
        let seen = [picture.luma, picture.blueDifference, picture.redDifference]
        let wanted = [patch.converted.0, patch.converted.1, patch.converted.2]
        for (channel, name) in ["Y", "Cb", "Cr"].enumerated() {
            #expect(abs(seen[channel] - wanted[channel]) <= tolerance,
                    "\(patch.name) \(name): \(seen[channel]), expected \(wanted[channel])")
        }
    }
    // Only a test if a relabelled copy would fail it.
    let red = patches[1]
    #expect(abs(red.converted.2 - red.relabelled.2) > 3 * tolerance)
}

@Test func shareCopyRefusesAnExistingFileAndBadSettings() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1], in: folder)
    let existing = folder.appendingPathComponent("kept.mp4")
    try Data("kept".utf8).write(to: existing, options: .withoutOverwriting)
    await #expect(throws: OneHertzError.outputExists(existing.path)) {
        _ = try await ShareExporter.export(master: master, to: existing)
    }
    #expect(try Data(contentsOf: existing) == Data("kept".utf8))

    let refused: [(String, ShareExporter.Preset)] = [
        ("share.mov", .init()), ("share", .init()),
        ("share.mp4", .init(height: 100)), ("share.mp4", .init(height: 4320)),
        ("share.mp4", .init(quality: 1.5)), ("share.mp4", .init(quality: -0.1)),
    ]
    for (name, preset) in refused {
        do {
            _ = try await ShareExporter.export(master: master, to: folder.appendingPathComponent(name), preset: preset)
            Issue.record("\(name) with \(preset) was accepted")
        } catch OneHertzError.invalidShareSettings {
        }
    }
    // A master that is not a movie.
    await #expect(throws: (any Error).self) {
        _ = try await ShareExporter.export(master: existing, to: folder.appendingPathComponent("from-text.mp4"))
    }
    // A refusal leaves nothing behind.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["kept.mp4", "master.mov"])
}

@Test func shareCopyReportsItsProgressInOrderAndEndsAtOne() async throws {
    final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []
        func add(_ value: Double) { lock.withLock { values.append(value) } }
        var all: [Double] { lock.withLock { values } }
    }
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: (0..<12).map(Double.init), in: folder)
    let reports = Reports()
    _ = try await ShareExporter.export(master: master, to: folder.appendingPathComponent("share.mp4"),
                                       preset: .init(height: 180, speed: .x120)) { reports.add($0) }
    let seen = reports.all
    #expect(seen.count >= 3 && seen.last == 1)
    #expect(seen == seen.sorted() && Set(seen).count == seen.count)
    #expect(seen.allSatisfy { (0...1).contains($0) })
}

/// The same hang as `morePlaybackCopiesAtOnceThanCoresAllFinish`, with a decoder and an
/// encoder in every copy. And the encoder serves only so many sessions: asked for more than
/// 32 at once it refused the rest, so the exporter runs a few and makes the others wait.
@Test func moreShareCopiesAtOnceThanCoresOrEncoderSessionsAllFinish() async throws {
    let folder = try Fixtures.newFolder()
    let master = try await Fixtures.master(at: [0, 1, 2], in: folder)
    let count = max(40, ProcessInfo.processInfo.activeProcessorCount * 2)
    let frames = try await withThrowingTaskGroup(of: Int.self) { group in
        for index in 0..<count {
            group.addTask {
                let copy = folder.appendingPathComponent("share-\(index).mp4")
                return try await ShareExporter.export(master: master, to: copy, preset: .init(height: 180)).frames
            }
        }
        return try await group.reduce(0, +)
    }
    #expect(frames == count * 3)
    #expect(ShareExporter.atOnce <= 4)
}

@Test func theGateRunsOnlySoManyAtOnceAndLetsEveryoneThrough() async throws {
    actor Count {
        var (now, most) = (0, 0)
        func enter() { now += 1; most = max(most, now) }
        func leave() { now -= 1 }
    }
    let gate = Gate(atOnce: 3)
    let count = Count()
    let done = try await withThrowingTaskGroup(of: Int.self) { group in
        for index in 0..<40 {
            group.addTask {
                // A failure gives its place back like a success does.
                do {
                    return try await gate.run {
                        await count.enter()
                        try await Task.sleep(for: .milliseconds(2))
                        await count.leave()
                        if index % 7 == 0 { throw OneHertzError.readerFailed("on purpose") }
                        return 1
                    }
                } catch OneHertzError.readerFailed {
                    return 1
                }
            }
        }
        return try await group.reduce(0, +)
    }
    #expect(done == 40)
    #expect(await count.most == 3)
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
    let log = try ContextLog(url: try Fixtures.newFolder().appendingPathComponent("context.jsonl"), titles: false,
                             count: { totals.values[$0] ?? 0 }, frontWindowTitle: { _ in nil })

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

// MARK: Changes

/// script/release.sh takes a release's note from its section of CHANGELOG.md, so the
/// current version needs one, with Unreleased kept on top for what comes next.
@Test func changelogHasASectionForThisVersion() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
    let headings = text.split(separator: "\n").filter { $0.hasPrefix("## ") }.map { line in
        String(line.dropFirst(3).split(separator: " ").first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ",:"))
    }
    #expect(headings.first == "Unreleased")
    #expect(headings.contains(OneHertz.version), "CHANGELOG.md has no section for \(OneHertz.version)")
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
    #expect(recordings[1].playable == [.original(framesPerSecond: 120)])
    #expect(recordings[1].bytes > 0)
    #expect(RecordingLibrary.recordings(in: root, limit: 1, now: later).map(\.name) == ["a-newer"])
    #expect(RecordingLibrary.recordings(in: root.appendingPathComponent("missing")).isEmpty)

    // Right now the newer master has no summary and was just written: it is still going,
    // and gets no play buttons. So does the folder this app is recording into.
    let now = RecordingLibrary.recordings(in: root, active: older)
    #expect(now.map(\.isInProgress) == [true, true])
    #expect(now.allSatisfy { $0.playable.isEmpty })
}

@Test func anUnfinishedCopyIsNeverPlayedAndNeverReplaced() async throws {
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try await Fixtures.master(at: [0, 1, 2], in: folder.url)
    #expect(RecordingLibrary.isComplete(movie: folder.master))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .original(framesPerSecond: 60)) == nil)

    // A copy cut off part way: the start of a real copy, without its index.
    let scratch = SessionFolder(url: try Fixtures.newFolder())
    let full = scratch.url.appendingPathComponent("full.mov")
    _ = try await Retimer.retime(master: folder.master, to: full, framesPerSecond: 60)
    #expect(RecordingLibrary.isComplete(movie: full))
    let cut = folder.url.appendingPathComponent("timelapse-60fps.mov")
    try Data(try Data(contentsOf: full).prefix(4096)).write(to: cut, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: cut))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .original(framesPerSecond: 60)) == nil)

    // The next attempt gets a new name and leaves the unfinished one alone.
    let next = RecordingLibrary.nextCopyURL(in: folder, kind: .original(framesPerSecond: 60))
    #expect(next.lastPathComponent == "timelapse-60fps-2.mov")
    _ = try await Retimer.retime(master: folder.master, to: next, framesPerSecond: 60)
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .original(framesPerSecond: 60)) == next)
    #expect(try Data(contentsOf: cut).count == 4096)
    #expect(RecordingLibrary.nextCopyURL(in: folder, kind: .original(framesPerSecond: 60)).lastPathComponent == "timelapse-60fps-3.mov")
    #expect(RecordingLibrary.nextCopyURL(in: folder, kind: .original(framesPerSecond: 120)).lastPathComponent == "timelapse-120fps.mov")
    #expect(RecordingLibrary.recordings(in: root, now: Date().addingTimeInterval(60)).first?.playable == [.original(framesPerSecond: 60)])

    // Files that are not movies, or are empty, are not complete.
    let text = scratch.url.appendingPathComponent("notes.mov")
    try Data("not a movie at all".utf8).write(to: text, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: text))
    let empty = scratch.url.appendingPathComponent("empty.mov")
    try Data().write(to: empty, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: empty))
    #expect(!RecordingLibrary.isComplete(movie: scratch.url.appendingPathComponent("missing.mov")))

    // A box whose 64-bit size runs far past the end of the file is the end of the search.
    let huge = scratch.url.appendingPathComponent("huge.mov")
    let box: [UInt8] = [0, 0, 0, 1] + Array("free".utf8) + [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xF0]
    try Data(box + [UInt8](repeating: 0, count: 32)).write(to: huge, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isComplete(movie: huge) && !RecordingLibrary.isCurrent(copy: huge))
}

/// Copies made before they kept their keyframes and asked for full-rate playback are still
/// on disk. They are never played again and never replaced: the next copy gets the next name.
@Test func aCopyFromBeforeFullRatePlaybackIsNeverPlayedAndNeverReplaced() async throws {
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try await Fixtures.master(at: [0, 1, 2], in: folder.url)

    // A whole movie without the metadata, under a copy's name: the master's own bytes.
    let old = folder.url.appendingPathComponent("timelapse-120fps.mov")
    let bytes = try Data(contentsOf: folder.master)
    try bytes.write(to: old, options: .withoutOverwriting)
    #expect(RecordingLibrary.isComplete(movie: old) && !RecordingLibrary.isCurrent(copy: old))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .original(framesPerSecond: 120)) == nil)
    #expect(RecordingLibrary.recordings(in: root, now: Date().addingTimeInterval(60)).first?.playable == [])

    let next = RecordingLibrary.nextCopyURL(in: folder, kind: .original(framesPerSecond: 120))
    #expect(next.lastPathComponent == "timelapse-120fps-2.mov")
    _ = try await Retimer.retime(master: folder.master, to: next, framesPerSecond: 120)
    #expect(RecordingLibrary.isCurrent(copy: next))
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .original(framesPerSecond: 120)) == next)
    #expect(RecordingLibrary.recordings(in: root, now: Date().addingTimeInterval(60)).first?.playable == [.original(framesPerSecond: 120)])
    #expect(try Data(contentsOf: old) == bytes)

    // Not a movie, cut off, or missing: not current either.
    let cut = root.appendingPathComponent("cut.mov")
    try Data(try Data(contentsOf: next).prefix(4096)).write(to: cut, options: .withoutOverwriting)
    #expect(!RecordingLibrary.isCurrent(copy: cut))
    #expect(!RecordingLibrary.isCurrent(copy: root.appendingPathComponent("missing.mov")))
}

/// Share copies and re-timed copies sit side by side: each kind has its own names, and one
/// kind is never taken for the other.
@Test func shareCopiesAreListedBesideReTimedOnes() async throws {
    typealias Kind = RecordingLibrary.Copy.Kind
    let root = try Fixtures.newFolder()
    let folder = SessionFolder(url: root.appendingPathComponent("session"))
    try folder.create()
    try await Fixtures.master(at: [0, 1, 2], in: folder.url)
    let later = Date().addingTimeInterval(60)
    let share = Kind.share(speed: .x120, height: 1080)

    let first = RecordingLibrary.nextCopyURL(in: folder, kind: share)
    #expect(first.lastPathComponent == "share-1080p-120x.mp4")
    #expect(RecordingLibrary.playableCopy(in: folder, kind: share) == nil)
    _ = try await ShareExporter.export(master: folder.master, to: first, preset: .init(speed: .x120))
    _ = try await Retimer.retime(master: folder.master, to: RecordingLibrary.nextCopyURL(in: folder, kind: .original(framesPerSecond: 60)), framesPerSecond: 60)

    #expect(RecordingLibrary.playableCopy(in: folder, kind: share) == first)
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .standard) == nil)
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .share(speed: .x120, height: 1440)) == nil)
    #expect(RecordingLibrary.recordings(in: root, now: later).first?.playable == [share, .original(framesPerSecond: 60)])

    // A share copy cut off part way is never played and never replaced.
    let cut = folder.url.appendingPathComponent("share-1080p-60x.mp4")
    try Data(try Data(contentsOf: first).prefix(64)).write(to: cut, options: .withoutOverwriting)
    #expect(RecordingLibrary.playableCopy(in: folder, kind: .standard) == nil)
    #expect(RecordingLibrary.nextCopyURL(in: folder, kind: .standard).lastPathComponent == "share-1080p-60x-2.mp4")
    #expect(RecordingLibrary.recordings(in: root, now: later).first?.playable.contains(.standard) == false)
}

/// The app names each copy by how long it plays.
@Test func copiesAreLabelledByHowLongTheyPlay() {
    typealias Kind = RecordingLibrary.Copy.Kind
    #expect(Kind.share(speed: .x60, height: 1080).seconds(masterFrames: 2201) == 2201.0 / 60)
    #expect(Kind.share(speed: .x480, height: 1080).seconds(masterFrames: 2201) == 276.0 / 60)
    #expect(Kind.original(framesPerSecond: 120).seconds(masterFrames: 2201) == 2201.0 / 120)
    let labels: [(Double, String)] = [
        (0, "1 s"), (0.4, "1 s"), (4.6, "5 s"), (36.7, "37 s"), (59.4, "59 s"), (60, "1 min"),
        (125, "2 min 5 s"), (480, "8 min"), (3600, "1 h"), (3780, "1 h 3 min"),
    ]
    for (seconds, label) in labels {
        #expect(RecordingLibrary.lengthLabel(seconds: seconds) == label)
    }
}

@Test func copyNamesRoundTrip() throws {
    typealias Kind = RecordingLibrary.Copy.Kind
    let names: [(Kind, Int, String)] = [
        (.original(framesPerSecond: 60), 1, "timelapse-60fps.mov"),
        (.original(framesPerSecond: 120), 3, "timelapse-120fps-3.mov"),
        (.share(speed: .x60, height: 1080), 1, "share-1080p-60x.mp4"),
        (.share(speed: .x480, height: 1440), 12, "share-1440p-480x-12.mp4"),
    ]
    for (kind, attempt, name) in names {
        #expect(RecordingLibrary.copyName(kind, attempt: attempt) == name)
        let parsed = try #require(RecordingLibrary.parseCopyName(name), "\(name)")
        #expect(parsed.kind == kind && parsed.attempt == attempt, "\(name)")
    }
    for speed in ShareExporter.Speed.allCases {
        let kind = Kind.share(speed: speed, height: 1080)
        #expect(RecordingLibrary.parseCopyName(RecordingLibrary.copyName(kind))?.kind == kind)
    }
    #expect(Kind.standard == .share(speed: .x60, height: 1080))
    // Neither kind's name is read as the other's, and a speed or height that is not offered is no copy.
    for name in ["timelapse-fps.mov", "timelapse-0fps.mov", "timelapse-60fps-0.mov", "master.mov", "timelapse-60fps.mov.txt",
                 "timelapse-60fps.mp4", "share-1080p-60x.mov", "share-1080p-90x.mp4", "share-1080p-60x-0.mp4",
                 "share-60x.mp4", "share-9999p-60x.mp4", "share-1080p-60x.mp4.sb-12345678-abcdef"] {
        #expect(RecordingLibrary.parseCopyName(name) == nil, "\(name)")
    }
}

@Test func copyMenuNamesEachCopyByHowLongItPlays() {
    let menu = CopyMenu(masterFrames: 2201)
    #expect(menu.sections.map(\.title) == ["Share (1080p, small)", "Original (full size)"])
    let items = menu.sections.flatMap(\.items)
    #expect(items.map(\.title) == [
        "37 s · 60×", "18 s · 120×", "9 s · 240×", "5 s · 480×",
        "37 s · Original (60 fps)", "18 s · Original (120 fps)",
    ])
    #expect(items.map(\.kind) == [
        .share(speed: .x60, height: 1080), .share(speed: .x120, height: 1080),
        .share(speed: .x240, height: 1080), .share(speed: .x480, height: 1080),
        .original(framesPerSecond: 60), .original(framesPerSecond: 120),
    ])
    #expect(menu.text.contains("  37 s · 60×"))
}

@Test func copyMenuWithoutAFrameCountHasTheBareNames() {
    let items = CopyMenu(masterFrames: nil).sections.flatMap(\.items)
    #expect(items.map(\.title) == ["60×", "120×", "240×", "480×", "Original (60 fps)", "Original (120 fps)"])
}

// MARK: Pausing

@Test func aTickLandsAtTheHostClocksTimeSinceTheFirst() {
    var timeline = TickTimeline()
    func host(_ seconds: Double) -> CMTime { CMTime(seconds: 5000 + seconds, preferredTimescale: 600) }
    #expect(timeline.time(at: host(0), after: .invalid) == .zero)
    #expect(timeline.time(at: host(1), after: .zero).seconds == 1)
    #expect(abs(timeline.time(at: host(2.02), after: CMTime(value: 1, timescale: 1)).seconds - 2.02) < 0.01)
}

@Test func afterAPauseTheNextFrameFollowsTheLastByOneSecond() {
    var timeline = TickTimeline()
    func host(_ seconds: Double) -> CMTime { CMTime(seconds: 5000 + seconds, preferredTimescale: 600) }
    _ = timeline.time(at: host(0), after: .invalid)
    let last = timeline.time(at: host(7), after: CMTime(value: 6, timescale: 1))
    #expect(last.seconds == 7)
    // Paused for twenty minutes: the master holds no gap.
    timeline.rebase()
    #expect(timeline.time(at: host(1207), after: last).seconds == 8)
    #expect(timeline.time(at: host(1208), after: CMTime(value: 8, timescale: 1)).seconds == 9)
    // And again after a second pause.
    timeline.rebase()
    #expect(timeline.time(at: host(5000), after: CMTime(value: 9, timescale: 1)).seconds == 10)
}

@Test func aRecorderThatIsNotRunningCannotPauseOrResume() async throws {
    let recorder = ScreenRecorder(folder: SessionFolder(url: try Fixtures.newFolder().appendingPathComponent("session")))
    #expect(!recorder.isPaused)
    await #expect(throws: OneHertzError.self) { try await recorder.pause() }
    await #expect(throws: OneHertzError.self) { try await recorder.resume() }
    #expect(!recorder.isPaused)
}
