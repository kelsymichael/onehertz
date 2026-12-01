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

    static let width = MenuPanel.width

    static func makeScenes(library: URL) -> [Scene] {
        var scenes: [Scene] = []

        // The real window on the scratch library, as the model builds it.
        let menu = MenuView(model: RecorderModel(root: library, defaults: scratchDefaults()))
        scenes.append(Scene(name: "menu-idle", view: AnyView(menu), labels: menu.panel.labels))

        // The panel with made-up recordings: a list long enough to scroll, one row under
        // the pointer, two displays to choose from.
        let list = madeUpRecordings()
        let displays = [DisplayChoice(id: 1, name: "Built-in Display"), DisplayChoice(id: 2, name: "Studio Display")]
        let ready = StatusCard.Content(
            tone: .ready, title: "Ready to Capture", detail: "\(StatusCard.Content.rate) · \(displays[0].name)",
            isRecording: false, canToggle: true, displays: displays, display: displays[0])
        let releaseSettings = MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true)
        scenes.append(panelScene("menu-list", MenuPanel(
            status: ready, recordings: list, update: UpdateState(status: .upToDate),
            settings: releaseSettings, hovered: list[2].id)))

        // Recording, with a copy of another recording being made and an update waiting.
        let live = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/2026-01-10_08-00-00")),
            summary: nil, bytes: 9_400_000, isInProgress: true, playable: [],
            created: madeUp(day: 10, hour: 8, minute: 0))
        let recording = StatusCard.Content(
            tone: .recording, title: "Recording", detail: "12:34 · 754 frames · 9.4 MB",
            isRecording: true, canToggle: true, displays: displays, display: displays[0])
        let making = list[1].id
        scenes.append(panelScene("menu-recording", MenuPanel(
            status: recording, recordings: [live] + list.prefix(4), primary: .share(speed: .x120, height: 1080),
            exporting: { $0.id == making ? (kind: .share(speed: .x120, height: 1080), fraction: 0.4) : nil },
            update: UpdateState(status: .available(version: "0.4.0")),
            settings: MenuSettings(playSpeed: .x120, loginItem: .off, checksAutomatically: false))))

        // A first launch: nothing recorded, permission missing, one display, a dev build.
        let first = StatusCard.Content(
            tone: .ready, title: "Ready to Capture", detail: "\(StatusCard.Content.rate) · \(displays[0].name)",
            isRecording: false, canToggle: true, displays: [displays[0]], display: displays[0])
        scenes.append(panelScene("menu-empty", MenuPanel(
            status: first,
            notice: RecorderModel.Notice(
                text: "OneHertz needs permission to record the screen. Allow OneHertz in System Settings › Privacy & Security, then quit OneHertz and open it again.",
                needsPermission: true),
            recordings: [], update: UpdateState(status: .check(enabled: true)),
            settings: MenuSettings(playSpeed: .x60, loginItem: .unavailable, checksAutomatically: nil))))

        // Single rows, made-up values with realistic numbers.
        let clean = list[2]
        let share = RecordingLibrary.Copy.Kind.standard
        let rows: [(String, Recording, Double?, Bool)] = [
            ("row-ready", clean, nil, false),
            ("row-hover", clean, nil, true),
            ("row-making-40", clean, 0.4, false),
            ("row-recording", live, nil, true),
            ("row-not-closed", list[7], nil, true),
        ]
        for (name, recording, fraction, hovering) in rows {
            let made = RecordingRow(
                recording: recording, export: fraction.map { (kind: share, fraction: $0) }, hovering: hovering,
                play: { _ in }, reveal: {})
            let framed = made.padding(8).frame(width: width)
            scenes.append(Scene(name: name, view: AnyView(framed), labels: RecordingRow.labels(for: made)))
        }

        // The footer in each update state the scenes above do not show.
        let footers: [(String, UpdateState, MenuSettings)] = [
            ("footer-waiting", UpdateState(status: .waitingForRecording), releaseSettings),
            ("footer-building", UpdateState(status: .building), MenuSettings()),
            ("footer-ready", UpdateState(status: .readyToRestart, help: "Update ready."), MenuSettings()),
            ("footer-failed", UpdateState(status: .failed(message: "The update could not be built."), hasLog: true), MenuSettings()),
        ]
        for (name, update, settings) in footers {
            let footer = MenuFooter(update: update, settings: settings).padding(.horizontal, 16).frame(width: width, height: 40)
            scenes.append(Scene(name: name, view: AnyView(footer), labels: update.labels))
        }
        return scenes
    }

    static func panelScene(_ name: String, _ panel: MenuPanel) -> Scene {
        Scene(name: name, view: AnyView(panel), labels: panel.labels)
    }

    /// A defaults domain of the tool's own that it never writes, so the real app's settings
    /// are neither read nor changed.
    static func scratchDefaults() -> UserDefaults {
        UserDefaults(suiteName: "onehertz.snapshots.scratch") ?? .standard
    }

    static func madeUpRecordings() -> [Recording] {
        let specs: [(day: Int, hour: Int, minute: Int, frames: Int?, bytes: Int)] = [
            (9, 16, 12, 88, 4_200_000),
            (9, 9, 5, 468, 13_000_000),
            (8, 14, 10, 2201, 62_000_000),
            (6, 11, 15, 2861, 114_900_000),
            (5, 16, 29, 3454, 487_000_000),
            (4, 13, 54, 1362, 237_900_000),
            (3, 9, 43, 1729, 95_500_000),
            (3, 9, 41, nil, 1_400_000),
            (2, 7, 3, 3723, 1_210_000_000),
        ]
        return specs.map { spec in
            let created = madeUp(day: spec.day, hour: spec.hour, minute: spec.minute)
            let name = String(format: "2026-01-%02d_%02d-%02d-00", spec.day, spec.hour, spec.minute)
            return Recording(
                folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
                summary: spec.frames.map { summary(frames: $0, seconds: Double($0), bytes: spec.bytes) },
                bytes: spec.bytes, isInProgress: false,
                playable: spec.frames == 2201 ? [.standard] : [], created: created)
        }
    }

    static func madeUp(day: Int, hour: Int, minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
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
            contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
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
