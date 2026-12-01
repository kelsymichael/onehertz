import AppKit
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import OneHertzCore
import OneHertzUI
import SwiftUI

// A developer tool. A menu-bar-only app cannot be seen by screen-control tools and an open
// SwiftUI Menu cannot be drawn offscreen, so this renders the app's own views into image
// files and prints the text a person would read. Usage:
//
//   swift run OneHertzSnapshots <new folder>
//
// It makes the folder (an existing one is an error) with full/ (PNGs), look/ (small JPEG
// review copies), library/ (a scratch recording library of synthetic movies) and
// labels.txt. It never plays, records, opens anything or reads the real library.
@main
@MainActor
enum Snapshots {
    struct Scene {
        let name: String
        let view: AnyView
        /// What a person would read in this scene.
        let labels: [String]
    }

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else {
            fputs("usage: OneHertzSnapshots <new folder>\n", stderr)
            exit(64)
        }
        let out = URL(fileURLWithPath: arguments[1]).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: out.path) else {
            fputs("\(out.path) already exists. Give a folder name that does not exist yet; nothing was changed.\n", stderr)
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await run(into: out)
                exit(0)
            } catch {
                fputs("failed: \(error)\n", stderr)
                exit(1)
            }
        }
        app.run()
    }

    static func run(into out: URL) async throws {
        let manager = FileManager.default
        try manager.createDirectory(at: out, withIntermediateDirectories: false)
        let full = out.appendingPathComponent("full")
        let look = out.appendingPathComponent("look")
        let library = out.appendingPathComponent("library")
        for folder in [full, look, library] {
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        }

        try await makeLibrary(in: library)
        let scenes = makeScenes(library: library)

        var labels = ""
        for scene in scenes {
            labels += "== \(scene.name)\n" + scene.labels.joined(separator: "\n") + "\n\n"
            for (appearanceName, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let stem = "\(scene.name)-\(appearanceName)"
                let rep = try await render(scene.view, appearance: appearance)
                let png = full.appendingPathComponent("\(stem).png")
                try rep.representation(using: .png, properties: [:])!.write(to: png, options: .withoutOverwriting)
                print("wrote full/\(stem).png \(rep.pixelsWide)x\(rep.pixelsHigh)")
                let jpeg = look.appendingPathComponent("\(stem).jpg")
                try reviewCopy(of: rep).write(to: jpeg, options: .withoutOverwriting)
                print("wrote look/\(stem).jpg")
            }
        }
        try Data(labels.utf8).write(to: out.appendingPathComponent("labels.txt"), options: .withoutOverwriting)
        print("wrote labels.txt")
    }

    // MARK: Scenes

    static let rowWidth: CGFloat = 340

    static func makeScenes(library: URL) -> [Scene] {
        let model = RecorderModel(root: library)
        var scenes: [Scene] = []

        // The whole menu, on the scratch library. Its rows are read the way MenuView builds them.
        var menuLabels = MenuView(model: model).labels
        for recording in RecordingLibrary.recordings(in: library) {
            menuLabels += rowLabels(for: row(recording, export: nil))
        }
        scenes.append(Scene(name: "menu-idle", view: AnyView(MenuView(model: model)), labels: menuLabels))

        // Single rows, made-up values with realistic numbers.
        let clean = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/2026-01-02_03-04-05")),
            summary: summary(frames: 2201, seconds: 2201, bytes: 62_000_000),
            bytes: 62_000_000, isInProgress: false, playable: [], created: madeUpDate)
        let share = RecordingLibrary.Copy.Kind.standard
        let rows: [(String, Recording, Double?)] = [
            ("row-ready", clean, nil),
            ("row-making-0", clean, 0),
            ("row-making-40", clean, 0.4),
            ("row-making-99", clean, 0.99),
            ("row-recording", Recording(
                folder: clean.folder, summary: nil, bytes: 9_000_000, isInProgress: true, playable: [], created: madeUpDate), nil),
            ("row-not-closed", Recording(
                folder: clean.folder, summary: nil, bytes: 62_000_000, isInProgress: false, playable: [], created: madeUpDate), nil),
        ]
        for (name, recording, fraction) in rows {
            let made = row(recording, export: fraction.map { (kind: share, fraction: $0) })
            let framed = made
                .padding(14)
                .frame(width: rowWidth)
            scenes.append(Scene(name: name, view: AnyView(framed), labels: rowLabels(for: made)))
        }
        return scenes
    }

    static func row(_ recording: Recording, export: (kind: RecordingLibrary.Copy.Kind, fraction: Double)?) -> RecordingRow {
        // The closures do nothing: the tool never plays or reveals.
        RecordingRow(recording: recording, export: export, play: { _ in }, reveal: {})
    }

    static func rowLabels(for row: RecordingRow) -> [String] {
        var lines = ["title: \(row.title)", "detail: \(row.detail)"]
        if !row.recording.isInProgress {
            if row.export != nil {
                lines.append("play button: making a copy; help: \(row.help(for: .standard))")
            } else {
                lines.append("play button: play; help: \(row.help(for: .standard))")
            }
            lines.append("more button help: \(RecordingRow.moreHelp)")
            lines.append("copy menu:")
            for section in row.copyMenu.sections {
                lines.append("  \(section.title)")
                for item in section.items {
                    lines.append("    \(item.title)  (help: \(row.help(for: item.kind)))")
                }
            }
        }
        lines.append("reveal button help: \(RecordingRow.revealHelp)")
        return lines
    }

    static var madeUpDate: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 3, minute: 4, second: 5))!
    }

    /// Decoded, because the summary's own initialiser is internal to core.
    static func summary(frames: Int, seconds: Double, bytes: Int) -> ScreenRecorder.Summary {
        let json = #"{"frames":\#(frames),"repeatedFrames":0,"droppedFrames":0,"seconds":\#(seconds),"bytes":\#(bytes)}"#
        return try! JSONDecoder().decode(ScreenRecorder.Summary.self, from: Data(json.utf8))
    }

    // MARK: Rendering

    enum SnapshotError: Error { case noBitmap, noImage }

    static func render(_ view: AnyView, appearance name: NSAppearance.Name) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(named: name)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: rowWidth, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        // Let SwiftUI lay out and the model's first refresh land.
        try? await Task.sleep(for: .milliseconds(150))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw SnapshotError.noBitmap }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// A JPEG (quality 0.7) whose longest side is at most 512 px.
    static func reviewCopy(of rep: NSBitmapImageRep) throws -> Data {
        guard let image = rep.cgImage else { throw SnapshotError.noImage }
        let longest = Double(max(image.width, image.height))
        let scale = min(1, 512 / longest)
        let width = max(1, Int((Double(image.width) * scale).rounded(.down)))
        let height = max(1, Int((Double(image.height) * scale).rounded(.down)))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw SnapshotError.noImage }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
        else { throw SnapshotError.noImage }
        return data
    }

    // MARK: The scratch library

    /// Two small synthetic recordings: one closed cleanly (with a summary that matches what was
    /// written), one with no summary. Dates are made up and set on the files, so the menu
    /// shows the same days every run and the second one is not taken for a live recording.
    static func makeLibrary(in root: URL) async throws {
        let specs: [(name: String, frames: Int, closed: Bool, started: DateComponents)] = [
            ("2026-01-02_03-04-05", 6, true, DateComponents(year: 2026, month: 1, day: 2, hour: 3, minute: 4, second: 5)),
            ("2026-01-02_03-14-05", 4, false, DateComponents(year: 2026, month: 1, day: 2, hour: 3, minute: 14, second: 5)),
        ]
        for spec in specs {
            let folder = SessionFolder(url: root.appendingPathComponent(spec.name))
            try folder.create()
            let written = try await writeMaster(at: folder.master, frames: spec.frames)
            let started = Calendar.current.date(from: spec.started)!
            let size = (try FileManager.default.attributesOfItem(atPath: folder.master.path)[.size] as? Int) ?? 0
            if spec.closed {
                try folder.writeNew(summary(frames: written, seconds: Double(written), bytes: size), to: folder.summary)
            }
            try FileManager.default.setAttributes(
                [.creationDate: started, .modificationDate: started.addingTimeInterval(Double(spec.frames))],
                ofItemAtPath: folder.master.path)
        }
    }

    /// Writes a master of `frames` small frames, one per second, and returns how many it took.
    static func writeMaster(at url: URL, frames: Int) async throws -> Int {
        let (width, height) = (320, 180)
        let profile = MasterProfile.best(width: width, height: height)
        let writer = try MasterWriter(url: url, settings: .init(width: width, height: height, profile: profile))
        for index in 0..<frames {
            let time = CMTime(seconds: Double(index), preferredTimescale: MasterWriter.timeScale)
            var appended = false
            for _ in 0..<2000 where !appended {
                appended = try writer.append(frame(index, profile: profile, width: width, height: height), at: time)
                if !appended { try await Task.sleep(for: .milliseconds(2)) }
            }
            guard appended else { throw OneHertzError.writerFailed("frame \(index) was never accepted") }
        }
        try await writer.finish()
        return writer.frameCount
    }

    /// A frame in the profile's pixel format with a pattern that moves with `index`.
    nonisolated static func frame(_ index: Int, profile: MasterProfile, width: Int, height: Int) -> sending CVPixelBuffer {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, profile.pixelFormat, attributes, &created)
        let buffer = created!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let tenBit = profile.pixelFormat == kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            for row in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                let line = base + row * rowBytes
                if tenBit {
                    let values = line.assumingMemoryBound(to: UInt16.self)
                    for column in 0..<(rowBytes / 2) {
                        values[column] = UInt16(((column + row + index * 37 + plane * 300) % 1024) << 6)
                    }
                } else {
                    let values = line.assumingMemoryBound(to: UInt8.self)
                    for column in 0..<rowBytes {
                        values[column] = UInt8(16 + (column + row + index * 37 + plane * 90) % 200)
                    }
                }
            }
        }
        return buffer
    }
}
