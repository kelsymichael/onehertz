import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import Testing
@testable import OneHertzCore

// Recording cards show a thumbnail of the master; the header shows a live preview of the
// newest captured frame. Both are made in memory and never written.

/// Saturated Display P3 colours and a grey, as R'G'B' on the sRGB curve, 0 to 1.
private let patches: [(name: String, red: Double, green: Double, blue: Double)] = [
    ("grey", 0.5, 0.5, 0.5),
    ("red", 0.80, 0.25, 0.20),
    ("blue", 0.25, 0.35, 0.85),
    ("pink", 0.9, 0.5, 0.7),
]

/// The 8-bit R'G'B' a picture shows over the middle quarter of its area, drawn into Display P3
/// (Core Graphics converts from the picture's own colour space on the way).
private func meanDisplayP3(of image: CGImage) -> [Double] {
    let (width, height) = (image.width, image.height)
    let space = CGColorSpace(name: CGColorSpace.displayP3)!
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return [] }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data else { return [] }
    let bytes = data.assumingMemoryBound(to: UInt8.self)
    var sums = [0, 0, 0]
    var count = 0
    for row in (height / 4)..<(height * 3 / 4) {
        for column in (width / 4)..<(width * 3 / 4) {
            for channel in 0..<3 { sums[channel] += Int(bytes[row * width * 4 + column * 4 + channel]) }
            count += 1
        }
    }
    return sums.map { Double($0) / Double(max(1, count)) }
}

/// What the same BT.601 pixels show when read with the BT.709 matrix: the mistake the colour
/// tests must be able to see.
private func readAsBT709(red: Double, green: Double, blue: Double) -> [Double] {
    let luma = 0.299 * red + 0.587 * green + 0.114 * blue
    let (blueDifference, redDifference) = ((blue - luma) / 1.772, (red - luma) / 1.402)
    let wrongRed = luma + 1.5748 * redDifference
    let wrongGreen = luma - 0.1873 * blueDifference - 0.4681 * redDifference
    let wrongBlue = luma + 1.8556 * blueDifference
    return [wrongRed, wrongGreen, wrongBlue].map { min(255, max(0, $0 * 255)) }
}

// MARK: Thumbnails

@Test func thumbnailFitsTheLongerSideAndKeepsTheShape() async throws {
    let wide = try await Fixtures.master(at: [0, 1, 2], in: Fixtures.newFolder())
    for (side, expected) in [(320, (320, 180)), (100, (100, 56)), (640, (640, 360))] {
        let image = try await Thumbnail.image(master: wide, at: 1, maxPixelSize: side)
        #expect(max(image.width, image.height) <= side)
        #expect(abs(image.width - expected.0) <= 1 && abs(image.height - expected.1) <= 1,
                "\(side): \(image.width)×\(image.height)")
    }
    // Never enlarged.
    let large = try await Thumbnail.image(master: wide, at: 1, maxPixelSize: 2000)
    #expect(large.width == Fixtures.width && large.height == Fixtures.height)

    let tall = try await Fixtures.master(at: [0, 1], in: Fixtures.newFolder(), width: 360, height: 640)
    let upright = try await Thumbnail.image(master: tall, at: 0, maxPixelSize: 320)
    #expect(upright.width == 180 && upright.height == 320, "\(upright.width)×\(upright.height)")
}

@Test func thumbnailOfAnySecondIsAPicture() async throws {
    let master = try await Fixtures.master(at: (0..<8).map(Double.init), in: Fixtures.newFolder())
    // Before the start, past the end and not a number are all taken to the nearest frame.
    for seconds in [-5, 0, 3.5, 7, 8, 1_000_000, .nan, .infinity] {
        let image = try await Thumbnail.image(master: master, at: seconds, maxPixelSize: 160)
        #expect(image.width == 160, "at \(seconds)")
    }
}

/// The master is Display P3 with the BT.601 matrix at full range. The thumbnail must show the
/// colour that was captured, not the same pixels read with the BT.709 matrix, and say what
/// colour space it is in.
@Test(arguments: Fixtures.profiles.filter { $0 != .main })
func thumbnailShowsTheMastersColour(profile: MasterProfile) async throws {
    let tolerance = 3.0
    for patch in patches {
        let folder = try Fixtures.newFolder()
        let master = try await Fixtures.master(at: [0, 1], in: folder, profile: profile) { _ in
            Fixtures.flat(red: patch.red, green: patch.green, blue: patch.blue, for: profile)
        }
        let image = try await Thumbnail.image(master: master, at: 0, maxPixelSize: 320)
        #expect(image.colorSpace?.name == CGColorSpace.displayP3 && image.bitsPerComponent == 8,
                "\(patch.name): \(String(describing: image.colorSpace)), \(image.bitsPerComponent) bits")

        let seen = meanDisplayP3(of: image)
        let wanted = [patch.red, patch.green, patch.blue].map { $0 * 255 }
        for (channel, name) in ["R", "G", "B"].enumerated() {
            #expect(abs(seen[channel] - wanted[channel]) <= tolerance,
                    "\(profile) \(patch.name) \(name): \(seen[channel]), expected \(wanted[channel])")
        }
        // The same frame as a reader decodes it, with no colour conversion: also P3 R'G'B'.
        let decoded = try #require(try await Fixtures.picture(of: master, at: .zero, seeking: false))
        let middle = (Fixtures.height / 2 * Fixtures.width + Fixtures.width / 2) * 4
        let reader = [decoded[middle + 2], decoded[middle + 1], decoded[middle]].map(Double.init)
        for channel in 0..<3 {
            #expect(abs(seen[channel] - reader[channel]) <= tolerance,
                    "\(profile) \(patch.name): thumbnail \(seen), reader \(reader)")
        }
    }
    // Only a test if reading with the wrong matrix would fail it.
    let red = patches[1]
    let wrong = readAsBT709(red: red.red, green: red.green, blue: red.blue)
    #expect(abs(wrong[0] - red.red * 255) > 3 * tolerance)
}

@Test(.timeLimit(.minutes(1)))
func thumbnailOfAMissingOrUnreadableMasterThrows() async throws {
    let folder = try Fixtures.newFolder()
    let missing = folder.appendingPathComponent("master.mov")
    await #expect(throws: OneHertzError.readerFailed("there is no movie at \(missing.path)")) {
        _ = try await Thumbnail.image(master: missing, at: 0)
    }
    let other = try Fixtures.newFolder().appendingPathComponent("master.mov")
    try Data("not a movie".utf8).write(to: other, options: .withoutOverwriting)
    await #expect(throws: (any Error).self) {
        _ = try await Thumbnail.image(master: other, at: 0)
    }
}

/// The same hang as `morePlaybackCopiesAtOnceThanCoresAllFinish`, if decoding a thumbnail
/// blocked Swift's cooperative threads.
@Test(.timeLimit(.minutes(2)))
func moreThumbnailsAtOnceThanCoresAllFinish() async throws {
    let master = try await Fixtures.master(at: (0..<4).map(Double.init), in: Fixtures.newFolder())
    let count = ProcessInfo.processInfo.activeProcessorCount * 2
    let widths = try await withThrowingTaskGroup(of: Int.self) { group in
        for index in 0..<count {
            group.addTask { try await Thumbnail.image(master: master, at: Double(index % 4), maxPixelSize: 160).width }
        }
        return try await group.reduce(into: [Int]()) { $0.append($1) }
    }
    #expect(widths == [Int](repeating: 160, count: count))
}

@Test func representativeSecondIsTheMiddleOfTheLongestStretchNotAway() {
    func second(_ frames: Int, _ spans: [Range<Int>]?) -> Double {
        Thumbnail.representativeSecond(frames: frames, away: spans.map { TimeAway(spans: $0) })
    }
    // Nothing away: the middle of the recording.
    #expect(second(100, nil) == 50)
    #expect(second(100, []) == 50)
    #expect(second(1, nil) == 0.5)
    #expect(second(0, nil) == 0)
    // Away at the start, in the middle, at the end.
    #expect(second(100, [0..<40]) == 70)
    #expect(second(100, [30..<80]) == 15)
    #expect(second(100, [60..<100]) == 30)
    // Several gaps: the longest stretch between them, the first of equal ones.
    #expect(second(100, [10..<20, 50..<55, 90..<100]) == 72.5)
    #expect(second(100, [45..<55]) == 22.5)
    // A span past the end counts only up to it.
    #expect(second(100, [70..<500]) == 35)
    // All away: the middle of the recording.
    #expect(second(100, [0..<100]) == 50)
    #expect(second(100, [0..<300]) == 50)
}

// MARK: Live preview

/// The pixel formats the capture can deliver: 10-bit 4:4:4 for the 4:4:4 and 4:2:2 masters,
/// 8-bit 4:2:0 for Main. Converting a frame needs no encoder, so every one is tested.
private let capturedFormats: [MasterProfile] = MasterProfile.allCases.reduce(into: []) { formats, profile in
    if !formats.contains(where: { $0.pixelFormat == profile.pixelFormat }) { formats.append(profile) }
}

/// A frame as the recorder holds it: tagged P3 / sRGB / BT.601, which is how `Fixtures.flat`
/// stores its colour.
private func captured(_ buffer: CVPixelBuffer) -> CVReadOnlyPixelBuffer {
    ColourTags.screenCaptureTenBit.apply(to: buffer)
    nonisolated(unsafe) let tagged = buffer
    return CVReadOnlyPixelBuffer(unsafeBuffer: tagged)
}

@Test func previewSizeIsAtMostTheWidthWithTheShapeKept() {
    #expect(FramePreview.size(width: 5120, height: 2880, maxWidth: 480) == (480, 270))
    #expect(FramePreview.size(width: 3024, height: 1964, maxWidth: 480) == (480, 312))
    #expect(FramePreview.size(width: 1080, height: 1920, maxWidth: 480) == (480, 853))
    // Never enlarged.
    #expect(FramePreview.size(width: 320, height: 180, maxWidth: 480) == (320, 180))
    #expect(FramePreview.size(width: 5120, height: 2, maxWidth: 480) == (480, 1))
    #expect(FramePreview.size(width: 0, height: 0, maxWidth: 480) == (1, 1))
}

@Test(arguments: capturedFormats)
func previewShowsTheFramesColour(profile: MasterProfile) throws {
    // 8-bit 4:2:0 limited range has fewer levels to land on.
    let tolerance = profile.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange ? 2.0 : 3.0
    for patch in patches {
        let frame = captured(Fixtures.flat(red: patch.red, green: patch.green, blue: patch.blue, for: profile,
                                           width: 1280, height: 720))
        let image = try #require(FramePreview.image(of: frame))
        #expect(image.width == 480 && image.height == 270)
        #expect(image.colorSpace?.name == CGColorSpace.displayP3)

        let seen = meanDisplayP3(of: image)
        let wanted = [patch.red, patch.green, patch.blue].map { $0 * 255 }
        for (channel, name) in ["R", "G", "B"].enumerated() {
            #expect(abs(seen[channel] - wanted[channel]) <= tolerance,
                    "\(profile) \(patch.name) \(name): \(seen[channel]), expected \(wanted[channel])")
        }
    }
    let red = patches[1]
    let wrong = readAsBT709(red: red.red, green: red.green, blue: red.blue)
    #expect(abs(wrong[0] - red.red * 255) > 3 * tolerance)
}

@Test(arguments: capturedFormats)
func previewOfASmallFrameIsNotEnlarged(profile: MasterProfile) throws {
    let frame = captured(Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile, width: 320, height: 180))
    let image = try #require(FramePreview.image(of: frame, maxWidth: 480))
    #expect(image.width == 320 && image.height == 180)
    let tall = captured(Fixtures.flat(red: 0.5, green: 0.5, blue: 0.5, for: profile, width: 720, height: 1280))
    let upright = try #require(FramePreview.image(of: tall, maxWidth: 240))
    #expect(upright.width == 240 && upright.height == 427)
}

/// The live path needs the screen, which tests never capture: only the empty case is checked.
@Test func aRecorderThatNeverStartedHasNoPreview() async throws {
    let recorder = ScreenRecorder(folder: SessionFolder(url: try Fixtures.newFolder().appendingPathComponent("session")))
    #expect(await recorder.preview() == nil)
}
