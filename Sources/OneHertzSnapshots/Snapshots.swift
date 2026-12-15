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
        /// Waits until the scene has what it shows, such as pictures read in the background.
        var ready: (@MainActor () async -> Void)? = nil
        /// The labels once `ready` has run, for a scene whose text changes as it loads.
        var readyLabels: (@MainActor () -> [String])? = nil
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
            await scene.ready?()
            labels += "== \(scene.name)\n" + (scene.readyLabels?() ?? scene.labels).joined(separator: "\n") + "\n\n"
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

        // The real window on the scratch library, as the model builds it: pictures and
        // context come from the two synthetic recordings once they are read.
        let model = RecorderModel(root: library, defaults: scratchDefaults())
        let menu = MenuView(model: model)
        scenes.append(Scene(name: "menu-idle", view: AnyView(menu), labels: [], ready: {
            // A clip's picture and context are read in the background once it is in view;
            // offscreen, ask for them directly.
            for recording in model.recordings { model.want(recording) }
            for _ in 0..<100 {
                if let closed = model.recordings.first(where: { $0.summary != nil }),
                   model.details(for: closed).picture != nil, model.details(for: closed).context != nil { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }, readyLabels: { menu.panel.labels }))

        // The panel with made-up recordings: enough clips to scroll, one under the pointer,
        // two displays to choose from, pictures and context for each.
        // Two of them carry notes: a favorite with the person's title, and a favorite without one.
        var noted = madeUpRecordings()
        // Three made-up projects; four of the clips are in one.
        let projects = [
            ProjectList.Project(id: "snapshot-menu-bar", name: "Menu bar", colour: .green),
            ProjectList.Project(id: "snapshot-website", name: "Website", colour: .purple),
            ProjectList.Project(id: "snapshot-experiments", name: "Experiments", colour: .orange),
        ]
        noted[1] = noted[1].with(notes: ClipNotes(title: "Menu bar pass", favorite: true, project: projects[0].id))
        noted[2] = noted[2].with(notes: ClipNotes(project: projects[0].id))
        noted[3] = noted[3].with(notes: ClipNotes(favorite: true, project: projects[1].id))
        noted[4] = noted[4].with(notes: ClipNotes(project: projects[0].id))
        let list = noted
        let displays = [DisplayChoice(id: 1, name: "Built-in Display"), DisplayChoice(id: 2, name: "Studio Display")]
        let ready = CaptureState(phase: .ready, displays: displays, display: displays[0])
        let details = madeUpDetails(for: list)
        let releaseSettings = MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true)
        // "Today" is the day of the newest made-up recording, so the headings read the same every run.
        let today = madeUp(day: 9, hour: 18, minute: 0)
        scenes.append(panelScene("panel-grid", MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: releaseSettings, hovered: list[1].id, now: today)))
        scenes.append(panelScene("panel-list", MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true, layout: .list),
            hovered: list[2].id, now: today)))

        // The window, dragged larger: the clips take the room, in more columns.
        let wide = MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: releaseSettings, host: .window, now: today)
        scenes.append(Scene(name: "window-large", view: AnyView(wide.frame(width: 900, height: 640)), labels: wide.labels))

        // The list sorted by length: the longest recording first.
        scenes.append(panelScene("panel-list-longest", MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true, layout: .list, sort: .longest), now: today)))

        // The overview's details open above the clips, in the menu-bar panel and in a larger
        // window, on the made-up recordings, with "today" fixed to the day of the newest one.
        let apps = [
            SessionContext.App(name: "Xcode", seconds: 14_800), SessionContext.App(name: "Figma", seconds: 9_300),
            SessionContext.App(name: "Safari", seconds: 4_100), SessionContext.App(name: "Terminal", seconds: 3_454),
            SessionContext.App(name: "Blender", seconds: 2_861), SessionContext.App(name: "Notes", seconds: 1_729),
            SessionContext.App(name: "Linear", seconds: 1_362),
        ]
        let overview = MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true, showsOverview: true), apps: apps, now: today)
        scenes.append(panelScene("panel-overview", overview))
        let overviewWindow = MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: MenuSettings(playSpeed: .x60, loginItem: .on, checksAutomatically: true, showsOverview: true),
            host: .window, apps: nil, now: today)
        scenes.append(Scene(
            name: "window-overview-reading", view: AnyView(overviewWindow.frame(width: 900, height: 640)), labels: overviewWindow.labels))

        // Recording, with a copy of another recording being made and an update waiting.
        let live = Recording(
            folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/2026-01-10_08-00-00")),
            summary: nil, bytes: 9_400_000, isInProgress: true, playable: [],
            created: madeUp(day: 10, hour: 8, minute: 0))
        let recording = CaptureState(
            phase: .recording, elapsed: 349, frames: 349, bytes: 9_400_000, displays: displays, display: displays[0])
        let liveNow = madeUp(day: 10, hour: 8, minute: 6)
        let making = list[1].id
        let preview = madeUpPicture(seed: 7)
        let withLive: (Recording) -> ClipDetails = { $0.isInProgress ? ClipDetails(picture: preview) : details($0) }
        scenes.append(panelScene("panel-recording", MenuPanel(
            capture: recording, preview: preview, recordings: [live] + list.prefix(5), details: withLive,
            primary: .share(speed: .x120, height: 1080),
            exporting: { $0.id == making ? (kind: .share(speed: .x120, height: 1080), fraction: 0.4) : nil },
            update: UpdateState(status: .available(version: "0.6.0")),
            settings: MenuSettings(playSpeed: .x120, loginItem: .off, checksAutomatically: false), now: liveNow)))
        // Paused: the same recording, capture stopped, the clock standing still.
        var paused = recording
        paused.phase = .paused
        scenes.append(panelScene("panel-paused", MenuPanel(
            capture: paused, recordings: [live] + list.prefix(5), details: details,
            primary: .share(speed: .x120, height: 1080), update: UpdateState(status: .upToDate),
            settings: MenuSettings(playSpeed: .x120, loginItem: .off, checksAutomatically: false), now: liveNow)))
        scenes.append(panelScene("panel-recording-list", MenuPanel(
            capture: recording, preview: preview, recordings: [live] + list.prefix(5), details: withLive,
            primary: .share(speed: .x120, height: 1080),
            exporting: { $0.id == making ? (kind: .share(speed: .x120, height: 1080), fraction: 0.4) : nil },
            update: UpdateState(status: .available(version: "0.6.0")),
            settings: MenuSettings(playSpeed: .x120, loginItem: .off, checksAutomatically: false, layout: .list), now: liveNow)))

        // Preferences, behind the gear.
        // (here in the Dock and the menu bar; the workspace's Preferences scene has the menu
        // bar alone, whose checkbox cannot be turned off.)
        var inBoth = releaseSettings
        inBoth.presence = Presence(showsInDock: true, showsInMenuBar: true)
        scenes.append(panelScene("panel-preferences", MenuPanel(
            capture: ready, recordings: list, details: details, update: UpdateState(status: .upToDate),
            settings: inBoth, showsPreferences: true)))

        // A first launch: nothing recorded, permission missing, one display, a dev build.
        let first = CaptureState(phase: .ready, displays: [displays[0]], display: displays[0])
        scenes.append(panelScene("panel-empty", MenuPanel(
            capture: first,
            notice: RecorderModel.Notice(
                text: "OneHertz needs permission to record the screen. Allow OneHertz in System Settings › Privacy & Security, then quit OneHertz and open it again.",
                needsPermission: true),
            recordings: [], update: UpdateState(status: .check(enabled: true)),
            settings: MenuSettings(playSpeed: .x60, loginItem: .unavailable, checksAutomatically: nil))))

        // The menu-bar item in each state, as the status item shows it.
        let badges = [
            MenuBarBadge(dot: .ready, text: MenuBarBadge.readyText, spoken: "OneHertz, ready"),
            MenuBarBadge(dot: .starting, text: "0:00", spoken: "OneHertz, starting"),
            MenuBarBadge(dot: .recording, text: "0:04", spoken: "OneHertz, recording, 0:04"),
            MenuBarBadge(dot: .recording, text: "12:34", spoken: "OneHertz, recording, 12:34"),
            MenuBarBadge(dot: .paused, text: "12:34", spoken: "OneHertz, paused at 12:34"),
            MenuBarBadge(dot: .recording, text: "1:02:03", spoken: "OneHertz, recording, 1:02:03"),
            MenuBarBadge(dot: .attention, text: MenuBarBadge.readyText, spoken: "OneHertz, needs attention"),
            MenuBarBadge(dot: .update, text: MenuBarBadge.readyText, spoken: "OneHertz, update ready"),
        ]
        let strip = VStack(alignment: .leading, spacing: 8) {
            ForEach(badges.indices, id: \.self) { Image(nsImage: badges[$0].image) }
        }
        .padding(12)
        .frame(width: width, alignment: .leading)
        scenes.append(Scene(
            name: "menu-bar-item", view: AnyView(strip),
            labels: badges.map { "item: \($0.text); VoiceOver: \($0.spoken)" }))

        // The workspace window in its three layouts, the second clip selected: every column,
        // the inspector hidden (the selection bar under the clips), the library panel hidden too.
        // The capture controls are in the header of each.
        let workspaceSettings = MenuSettings(playSpeed: .x120, loginItem: .on, checksAutomatically: true)
        let layouts: [(String, WorkspaceLayout)] = [
            ("workspace-all", WorkspaceLayout(showsSidebar: true, showsInspector: true)),
            ("workspace-bar", WorkspaceLayout(showsSidebar: true, showsInspector: false)),
            ("workspace-strip", WorkspaceLayout(showsSidebar: false, showsInspector: false)),
        ]
        func workspaceScene(
            _ name: String, layout: WorkspaceLayout = WorkspaceLayout(), capture: CaptureState = ready,
            recordings: [Recording] = list, details: @escaping (Recording) -> ClipDetails = details,
            settings: MenuSettings = workspaceSettings, initial: WorkspacePanel.Initial = WorkspacePanel.Initial(selected: list[1].id),
            notice: RecorderModel.Notice? = nil, preview: CGImage? = nil, now: Date = today,
            width: CGFloat = WorkspaceMetrics.defaultWidth, height: CGFloat = WorkspaceMetrics.defaultHeight,
            exporting: @escaping (Recording) -> (kind: RecordingLibrary.Copy.Kind, fraction: Double)? = { _ in nil },
            apps: [SessionContext.App]? = nil, session: SessionExport? = nil, sessions: [SessionCopy] = [],
            projects: [ProjectList.Project] = projects
        ) {
            var initial = initial
            initial.width = width
            let workspace = WorkspacePanel(
                capture: capture, preview: preview, livePicture: preview.map { image in { _ in image } }, notice: notice,
                recordings: recordings, details: details,
                exporting: exporting, update: UpdateState(status: .upToDate),
                settings: settings, layout: layout, initial: initial, projects: projects, apps: apps, session: session, sessions: sessions, now: now)
            scenes.append(Scene(
                name: name,
                view: AnyView(workspace.frame(width: width, height: height)),
                labels: workspace.labels))
        }
        for (name, layout) in layouts { workspaceScene(name, layout: layout) }

        // The states around the three layouts: nothing selected, a filter that matches, one
        // that matches nothing, a recording in progress, Preferences, a first launch, the list.
        workspaceScene("workspace-none", initial: WorkspacePanel.Initial())
        // Every day open, each with its timeline; and the same in the smallest window, where a closed day's row steps down.
        workspaceScene("workspace-days-open", initial: WorkspacePanel.Initial(selected: list[1].id, opensEveryDay: true))
        workspaceScene("workspace-days-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), initial: WorkspacePanel.Initial(), width: 440, height: 700)
        // The View menu's options: earlier days folded into rows, a day's short clips shown after its cards, no timelines.
        var collapsedSettings = workspaceSettings
        collapsedSettings.collapsesEarlierDays = true
        workspaceScene("workspace-days-collapsed", settings: collapsedSettings, initial: WorkspacePanel.Initial())
        workspaceScene("workspace-short-shown", initial: WorkspacePanel.Initial(unfoldsEveryDay: true))
        var noTimelineSettings = workspaceSettings
        noTimelineSettings.showsDayTimeline = false
        workspaceScene("workspace-no-timeline", settings: noTimelineSettings, initial: WorkspacePanel.Initial())
        workspaceScene("workspace-unfolded", initial: WorkspacePanel.Initial(selected: list[1].id, unfoldsEveryDay: true))
        workspaceScene("workspace-none-bar", layout: WorkspaceLayout(showsInspector: false), initial: WorkspacePanel.Initial())
        workspaceScene("workspace-filter", initial: WorkspacePanel.Initial(selected: list[1].id, query: "figma"))
        workspaceScene("workspace-filter-none", initial: WorkspacePanel.Initial(query: "zzz"))
        // A click on Figma in "Apps in front" turns on its chip: its row marked, the chip
        // under the header, and every clip that used Figma, the ones another app led included.
        let figma = ClipFilters(apps: ["Figma"])
        workspaceScene("workspace-app-filter", initial: WorkspacePanel.Initial(filters: figma), apps: apps)
        workspaceScene(
            "workspace-app-filter-strip", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false),
            initial: WorkspacePanel.Initial(filters: figma), apps: apps)
        // Two apps and a state: any of the apps, with a copy; "Clear All" appears.
        workspaceScene(
            "workspace-chips-three", initial: WorkspacePanel.Initial(filters: ClipFilters(apps: ["Figma", "Xcode"], states: [.hasCopy])),
            apps: apps)
        // Chips and the text field together.
        workspaceScene(
            "workspace-chips-and-text", initial: WorkspacePanel.Initial(query: "design", filters: ClipFilters(apps: ["Figma"])), apps: apps)
        // Chips that match nothing together.
        workspaceScene(
            "workspace-chips-none", initial: WorkspacePanel.Initial(filters: ClipFilters(apps: ["Blender", "Notes"], states: [.notClosed, .hasCopy])),
            apps: apps)
        // The narrowest column: the chips scroll sideways rather than squeeze.
        workspaceScene(
            "workspace-chips-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false),
            initial: WorkspacePanel.Initial(filters: ClipFilters(apps: ["Figma", "Xcode"], states: [.hasCopy, .notClosed])),
            width: 440, apps: apps)
        // The other chip kinds: a day and a length; a display and agent input; six chips at 440.
        let displayNames = ["Built-in Display", "Studio Display"]
        let withDisplays: (Recording) -> ClipDetails = { recording in
            var made = details(recording)
            let index = list.firstIndex { $0.id == recording.id } ?? 0
            made.displayName = displayNames[index % 2]
            if index % 2 == 0, let hands = made.hands {
                let end = hands.frames
                made.hands = Hands(spans: hands.spans + [Hands.Span(kind: .agent, frames: end..<(end + 90))], offApps: hands.offApps)
            }
            return made
        }
        workspaceScene(
            "workspace-chips-day-length",
            initial: WorkspacePanel.Initial(filters: ClipFilters(days: [.today, .yesterday], lengths: [.medium])))
        workspaceScene(
            "workspace-chips-display-agent", details: withDisplays,
            initial: WorkspacePanel.Initial(filters: ClipFilters(displays: ["Built-in Display"], agentInput: true)))
        workspaceScene(
            "workspace-chips-six-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), details: withDisplays,
            initial: WorkspacePanel.Initial(filters: ClipFilters(
                apps: ["Figma"], states: [.hasCopy], days: [.lastWeek], lengths: [.over], displays: ["Built-in Display"], agentInput: true)),
            width: 440, apps: apps)
        workspaceScene(
            // The recording's clip has no picture of its own: the card, the row and the inspector draw
            // the live preview through `livePicture`, as the app does.
            "workspace-recording", capture: recording, recordings: [live] + list.prefix(5),
            details: { $0.isInProgress ? ClipDetails() : details($0) },
            settings: MenuSettings(playSpeed: .x120, loginItem: .off, checksAutomatically: false),
            initial: WorkspacePanel.Initial(selected: live.id), preview: preview, now: liveNow,
            exporting: { $0.id == making ? (kind: .share(speed: .x120, height: 1080), fraction: 0.4) : nil })
        workspaceScene(
            "workspace-paused", capture: paused, recordings: [live] + list.prefix(5), initial: WorkspacePanel.Initial(selected: live.id),
            now: liveNow)
        workspaceScene(
            "workspace-paused-strip", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), capture: paused,
            recordings: [live] + list.prefix(5), initial: WorkspacePanel.Initial(selected: live.id), now: liveNow)
        // One video being made of a day's clips: its heading says how far it has got, and the
        // other days' buttons wait.
        let newestDay = Calendar.current.startOfDay(for: list[0].created ?? today)
        let together = list.filter { $0.created.map { Calendar.current.startOfDay(for: $0) == newestDay } ?? false }
        workspaceScene(
            "workspace-session", initial: WorkspacePanel.Initial(),
            session: SessionExport(recordings: Set(together.map(\.id)), fraction: 0.4))
        var listSettings = workspaceSettings
        listSettings.layout = .list
        // Videos already made, at the head of the day of their first clip: one that is the
        // newest day's clips at the window's speed (its heading says "Open One Video"), and an
        // older file with no sidecar (only what its name gives). Grid, list, and the narrowest column.
        func madeVideo(_ clips: [Recording], speed: ShareExporter.Speed, made: Date, sidecar: Bool = true) -> SessionCopy {
            let ordered = clips.sorted { ($0.created ?? .distantPast, $0.name) < ($1.created ?? .distantPast, $1.name) }
            let name = RecordingLibrary.sessionName(
                first: ordered[0].name, clips: ordered.count, speed: speed, height: RecordingLibrary.Copy.Kind.standardHeight)
            let seconds = clips.reduce(0.0) { $0 + ($1.summary?.seconds ?? 0) }
            let record = SessionRecord(
                sources: ordered.map(\.name), speed: speed.rawValue, height: RecordingLibrary.Copy.Kind.standardHeight, made: made,
                videoSeconds: seconds / Double(speed.rawValue), recordedSeconds: seconds)
            return SessionCopy(
                url: URL(fileURLWithPath: "/made-up/Sessions/\(name)"), bytes: 4_000_000, record: sidecar ? record : nil,
                nameFacts: .init(first: ordered[0].name, clips: ordered.count, height: RecordingLibrary.Copy.Kind.standardHeight, speed: speed.rawValue),
                made: sidecar ? made : nil)
        }
        let madeVideos = [
            madeVideo(together, speed: .x120, made: today),
            madeVideo(Array(together.prefix(2)), speed: .x60, made: today.addingTimeInterval(-3600), sidecar: false),
        ]
        workspaceScene("workspace-videos", initial: WorkspacePanel.Initial(), sessions: madeVideos)
        // A made video selected: the inspector is about it, with both of its times.
        workspaceScene("workspace-video-selected", initial: WorkspacePanel.Initial(selectedSession: madeVideos[0].id), sessions: madeVideos)
        workspaceScene("workspace-videos-list", settings: listSettings, initial: WorkspacePanel.Initial(), sessions: madeVideos)
        // The library panel's "Made Videos": the videos alone in the centre, one selected;
        // the same with none made; and in the smallest window.
        workspaceScene(
            "workspace-made-videos", initial: WorkspacePanel.Initial(selectedSession: madeVideos[0].id, scope: .madeVideos),
            sessions: madeVideos)
        workspaceScene("workspace-made-videos-none", initial: WorkspacePanel.Initial(scope: .madeVideos))
        workspaceScene(
            "workspace-made-videos-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false),
            initial: WorkspacePanel.Initial(scope: .madeVideos), width: 440, height: 600, sessions: madeVideos)
        workspaceScene(
            "workspace-videos-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false),
            initial: WorkspacePanel.Initial(), width: 440, height: 700, sessions: madeVideos)
        workspaceScene("workspace-preferences", initial: WorkspacePanel.Initial(selected: list[1].id, showsPreferences: true))
        workspaceScene(
            "workspace-empty", capture: first, recordings: [], initial: WorkspacePanel.Initial(),
            notice: RecorderModel.Notice(
                text: "OneHertz needs permission to record the screen. Allow OneHertz in System Settings › Privacy & Security, then quit OneHertz and open it again.",
                needsPermission: true))
        workspaceScene("workspace-list", settings: listSettings, initial: WorkspacePanel.Initial(selected: list[1].id, hovered: list[2].id))
        // The list layout is a table: every clip a row, narrowest centre column, sorted by length.
        workspaceScene(
            "workspace-table-w440", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), settings: listSettings,
            initial: WorkspacePanel.Initial(selected: list[1].id), width: 440, height: 700)
        workspaceScene(
            "workspace-table-sorted", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false),
            settings: MenuSettings(playSpeed: .x120, loginItem: .on, checksAutomatically: true, layout: .list, sort: .longest),
            initial: WorkspacePanel.Initial(selected: list[1].id, hovered: list[2].id), width: 900, height: 700)

        // Favorites: the library panel's second row, the clips narrowed to the ones marked to
        // keep (grid and table), none marked yet, and a favorite selected with its title field.
        workspaceScene("workspace-favorites", initial: WorkspacePanel.Initial(scope: .favorites))
        workspaceScene(
            "workspace-favorites-empty", recordings: list.map { $0.with(notes: nil) }, initial: WorkspacePanel.Initial(scope: .favorites))
        workspaceScene("workspace-favorite-inspector", initial: WorkspacePanel.Initial(selected: list[1].id))
        workspaceScene("workspace-favorites-table", settings: listSettings, initial: WorkspacePanel.Initial(scope: .favorites))

        // Projects: the library panel's section, one project's clips (grid and table), a project
        // with no clip, and a clip in a project selected with its Project menu. The sheet for
        // a new or a renamed project is drawn alone; a presented sheet cannot be drawn offscreen.
        workspaceScene("workspace-project", initial: WorkspacePanel.Initial(scope: .project(projects[0].id)))
        workspaceScene("workspace-project-empty", initial: WorkspacePanel.Initial(scope: .project(projects[2].id)))
        workspaceScene("workspace-project-inspector", initial: WorkspacePanel.Initial(selected: list[1].id, scope: .project(projects[0].id)))
        // The library panel's sections put away: Projects alone, then both.
        var projectsAway = workspaceSettings
        projectsAway.collapsesProjects = true
        workspaceScene("workspace-sidebar-projects-closed", settings: projectsAway, initial: WorkspacePanel.Initial())
        var bothAway = projectsAway
        bothAway.collapsesLibrary = true
        workspaceScene("workspace-sidebar-closed", settings: bothAway, initial: WorkspacePanel.Initial())
        workspaceScene("workspace-project-table", settings: listSettings, initial: WorkspacePanel.Initial(scope: .project(projects[0].id)))
        scenes.append(Scene(
            name: "project-sheet", view: AnyView(ProjectSheet(mode: .new, confirm: { _, _ in }, cancel: {}).background(Color(nsColor: .windowBackgroundColor))),
            labels: ProjectSheet.labels(mode: .new)))
        scenes.append(Scene(
            name: "project-sheet-rename",
            view: AnyView(ProjectSheet(mode: .edit(projects[1]), confirm: { _, _ in }, cancel: {}).background(Color(nsColor: .windowBackgroundColor))),
            labels: ProjectSheet.labels(mode: .edit(projects[1]))))

        // The first-run window: each page, and the permissions page in each state.
        func welcomeScene(_ name: String, _ state: OnboardingState, settings: MenuSettings = MenuSettings()) {
            let panel = OnboardingPanel(state: state, settings: settings, tick: 9)
            scenes.append(Scene(name: name, view: AnyView(panel), labels: panel.labels))
        }
        welcomeScene("welcome", OnboardingState())
        welcomeScene("welcome-permissions", OnboardingState(step: .permissions))
        welcomeScene("welcome-permissions-waiting", OnboardingState(step: .permissions, screen: .waiting, notifications: .denied))
        welcomeScene("welcome-permissions-reopen", OnboardingState(step: .permissions, screen: .reopen, notifications: .allowed))
        welcomeScene("welcome-permissions-allowed", OnboardingState(step: .permissions, screen: .granted, notifications: .allowed))
        welcomeScene("welcome-setup", OnboardingState(step: .setup, screen: .granted, notifications: .allowed), settings: MenuSettings(loginItem: .off))
        welcomeScene(
            "welcome-setup-dock", OnboardingState(step: .setup, screen: .granted, notifications: .allowed),
            settings: MenuSettings(loginItem: .on, appearance: .dark, presence: Presence(showsInDock: true, showsInMenuBar: false)))

        // Several clips selected by hand: the inspector's summary and "Export as One Video",
        // the bar that stands in for it (at the smallest window too), a selection with a
        // recording in progress (left out), and the video being made.
        let several = WorkspacePanel.Initial(selectedSeveral: [list[1].id, list[2].id, list[4].id])
        workspaceScene("workspace-several", initial: several)
        // Six clips: the strip's segments by length, and the list's pictures.
        workspaceScene("workspace-several-six", initial: WorkspacePanel.Initial(selectedSeveral: list.prefix(7).dropFirst().map(\.id)))
        workspaceScene("workspace-several-bar", layout: WorkspaceLayout(showsSidebar: true, showsInspector: false), initial: several)
        workspaceScene(
            "workspace-several-min", layout: WorkspaceLayout(showsSidebar: false, showsInspector: false), initial: several,
            width: WorkspaceMetrics.centreMinimumWidth, height: 600)
        workspaceScene(
            "workspace-several-live", capture: recording, recordings: [live] + list.prefix(5), details: withLive,
            initial: WorkspacePanel.Initial(selectedSeveral: [live.id, list[1].id, list[2].id]), preview: preview, now: liveNow)
        workspaceScene(
            "workspace-several-making", initial: several,
            session: SessionExport(recordings: [list[1].id, list[2].id, list[4].id], fraction: 0.4))

        // The window at awkward widths, a clip selected, 600 pt tall: no sidebar and no
        // inspector (toolbar, strip and bar all at their narrowest at the minimum), the
        // inspector hidden with the sidebar shown, and every column at the minimum.
        let compact = WorkspaceLayout(showsSidebar: false, showsInspector: false)
        let minimum = WorkspaceMetrics.centreMinimumWidth
        for width in [minimum, 480, 540, 640, 760] {
            workspaceScene("workspace-w\(Int(width))", layout: compact, width: width, height: 600)
        }
        let barOnly = WorkspaceLayout(showsSidebar: true, showsInspector: false)
        let barMinimum = WorkspaceMetrics.sidebarWidth + minimum
        workspaceScene("workspace-bar-min", layout: barOnly, width: barMinimum, height: 600)
        workspaceScene("workspace-bar-900", layout: barOnly, width: 900, height: 600)
        workspaceScene("workspace-all-min", width: WorkspaceMetrics.everyColumnWidth, height: 600)
        // Every column wanted in a window with no room for them: one point under each
        // breakpoint, the inspector gives way to the bar, then the library panel goes.
        workspaceScene("workspace-fit-bar", width: WorkspaceMetrics.everyColumnWidth - 1, height: 600)
        workspaceScene("workspace-fit-strip", width: barMinimum - 1, height: 600)
        // The header: the capture controls in the toolbar's row at the width that takes them
        // and a row of their own one point under it, at rest, recording and paused; and a
        // recording in the smallest window, where the row is at its narrowest.
        let oneRow = WorkspaceMetrics.oneRowHeaderWidth
        for (name, state) in [("ready", ready), ("recording", recording), ("paused", paused)] {
            workspaceScene("workspace-header-one-row-\(name)", capture: state, width: oneRow, height: 600)
            workspaceScene("workspace-header-two-rows-\(name)", capture: state, width: oneRow - 1, height: 600)
            workspaceScene("workspace-header-w440-\(name)", layout: compact, capture: state, width: minimum, height: 600)
        }
        // The clips header at the widths where it steps down: every word, the icons one point
        // under that, and the count gone one point under the next (the sidebar hidden, so
        // the centre column is the window less the inspector, then the window).
        let noSidebar = WorkspaceLayout(showsSidebar: false, showsInspector: true)
        let words = WorkspaceMetrics.clipsHeaderWordsWidth
        workspaceScene("workspace-clips-header-words", layout: noSidebar, width: words + WorkspaceMetrics.inspectorWidth, height: 600)
        workspaceScene("workspace-clips-header-icons", layout: noSidebar, width: words - 1 + WorkspaceMetrics.inspectorWidth, height: 600)
        workspaceScene("workspace-clips-header-no-count", layout: compact, width: WorkspaceMetrics.clipsHeaderCountWidth - 1, height: 600)
        // The "Stats & Display" popover's content, which is solid and so can be drawn: at
        // rest with a display to choose and an app's filter on, while the logs are still
        // being read, and during a recording (the preview at its head, the display fixed).
        func popoverScene(
            _ name: String, capture: CaptureState, apps: [SessionContext.App]?, filtered: Set<String> = [], preview: CGImage? = nil,
            now: Date = today
        ) {
            let stats = UsageStats(recordings: list, now: now, calendar: .current)
            let popover = CaptureDetails(
                state: capture, stats: stats, apps: apps, calendar: .current, filteredApp: filtered, setFilter: { _ in }, preview: preview)
            scenes.append(Scene(
                name: name, view: AnyView(popover),
                labels: CaptureDetails.labels(
                    state: capture, stats: stats, apps: apps, calendar: .current, preview: preview != nil, filteredApp: filtered)))
        }
        popoverScene("stats-popover", capture: ready, apps: apps, filtered: ["Figma"])
        popoverScene("stats-popover-reading", capture: ready, apps: nil)
        popoverScene("stats-popover-recording", capture: recording, apps: apps, preview: preview, now: liveNow)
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
            // Two short test clips on the newest day: the day folds them into one row.
            (9, 12, 30, 4, 300_000),
            (9, 12, 28, 2, 200_000),
        ]
        return specs.map { spec in
            let created = madeUp(day: spec.day, hour: spec.hour, minute: spec.minute)
            let name = String(format: "2026-01-%02d_%02d-%02d-00", spec.day, spec.hour, spec.minute)
            return Recording(
                folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
                summary: spec.frames.map { summary(frames: $0, seconds: Double($0), bytes: spec.bytes) },
                bytes: spec.bytes, isInProgress: false,
                playable: spec.frames == 2201 ? [.standard]
                    : spec.frames == 468 ? [.standard, .share(speed: .x120, height: 1080), .original(framesPerSecond: 60)]
                    : [],
                created: created)
        }
    }

    /// A picture and a context line for each made-up recording, the one that was not closed
    /// cleanly without either.
    static func madeUpDetails(for recordings: [Recording]) -> (Recording) -> ClipDetails {
        let contexts = [
            "Xcode · RecorderModel.swift", "Figma · Menubar UI", "Safari · Release notes", "Blender · Viewport",
            "Terminal · swift test", "Linear · Roadmap", "Notes · Ideas", nil, "Keynote · Review",
        ]
        var table: [Recording.ID: ClipDetails] = [:]
        for (index, recording) in recordings.enumerated() {
            let context = contexts[index % contexts.count]
            // The apps a clip used: the one that led it and, for every third, Figma as well.
            let lead = context.flatMap { $0.components(separatedBy: " · ").first }
            let used = (lead.map { [$0] } ?? []) + (index % 3 == 0 && lead != nil && lead != "Figma" ? ["Figma"] : [])
            table[recording.id] = ClipDetails(
                picture: context == nil ? nil : madeUpPicture(seed: index), context: context, apps: used,
                hands: context == nil ? nil : madeUpHands(frames: recording.summary?.frames ?? 0, seed: index))
        }
        return { table[$0.id] ?? ClipDetails() }
    }

    /// Made-up hands for a recording of `frames` frames: typing, a stretch left to a chat
    /// app, typing again and, for every other one, some time away.
    static func madeUpHands(frames: Int, seed: Int) -> Hands? {
        guard frames >= 40 else { return nil }
        let cuts = [0, frames * 3 / 10, frames * (5 + seed % 3) / 10, frames * 9 / 10, frames]
        let kinds: [Hands.Kind] = [.on, .off, .on, seed % 2 == 0 ? .away : .on]
        var spans: [Hands.Span] = []
        for (index, kind) in kinds.enumerated() where cuts[index] < cuts[index + 1] {
            if let last = spans.last, last.kind == kind {
                spans[spans.count - 1].frames = last.frames.lowerBound..<cuts[index + 1]
            } else {
                spans.append(Hands.Span(kind: kind, frames: cuts[index]..<cuts[index + 1]))
            }
        }
        return Hands(spans: spans, offApps: seed % 3 == 0 ? ["Chat", "Terminal"] : ["Chat"])
    }

    /// A made-up screen: a wallpaper gradient with a couple of windows on it.
    static func madeUpPicture(seed: Int) -> CGImage {
        let (width, height) = (400, 225)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let hues: [(CGFloat, CGFloat, CGFloat)] = [
            (0.16, 0.27, 0.55), (0.42, 0.2, 0.52), (0.1, 0.42, 0.38), (0.55, 0.3, 0.12), (0.12, 0.3, 0.5),
            (0.2, 0.2, 0.24), (0.5, 0.15, 0.3), (0.3, 0.22, 0.55),
        ]
        let (r, g, b) = hues[seed % hues.count]
        let colours = [CGColor(srgbRed: r, green: g, blue: b, alpha: 1), CGColor(srgbRed: r * 0.3, green: g * 0.3, blue: b * 0.4, alpha: 1)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        // A menu bar, a big window and a small one.
        context.setFillColor(CGColor(gray: 0, alpha: 0.35))
        context.fill(CGRect(x: 0, y: height - 8, width: width, height: 8))
        let big = CGRect(x: 26 + seed % 3 * 10, y: 22, width: 250, height: 168)
        context.setFillColor(CGColor(gray: 0.12, alpha: 0.92))
        context.addPath(CGPath(roundedRect: big, cornerWidth: 8, cornerHeight: 8, transform: nil))
        context.fillPath()
        context.setFillColor(CGColor(gray: 1, alpha: 0.12))
        context.fill(CGRect(x: big.minX + 10, y: big.minY + 10, width: 46, height: big.height - 34))
        for line in 0..<6 {
            let alpha = line % 3 == 0 ? 0.55 : 0.25
            context.setFillColor(CGColor(srgbRed: 0.4 + CGFloat(line) * 0.08, green: 0.7, blue: 0.95, alpha: alpha))
            context.fill(CGRect(x: big.minX + 68, y: big.maxY - 40 - CGFloat(line) * 18, width: CGFloat(60 + (seed * 13 + line * 29) % 110), height: 6))
        }
        let small = CGRect(x: 292, y: 70 + seed % 4 * 12, width: 88, height: 96)
        context.setFillColor(CGColor(gray: 0.95, alpha: 0.9))
        context.addPath(CGPath(roundedRect: small, cornerWidth: 6, cornerHeight: 6, transform: nil))
        context.fillPath()
        return context.makeImage()!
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
        let host = NSHostingView(
            // Glass does not draw offscreen: chrome shows its flat stand-in.
            rootView: view.environment(\.flatChrome, true).background(Color(nsColor: .windowBackgroundColor)))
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
                // A made-up context log: an editor in front, then a browser.
                let lines = (0..<written).map { second in
                    second < 4
                        ? #"{"app":"com.example.editor","appName":"Editor","idle":1,"title":"Notes.txt"}"#
                        : #"{"app":"com.example.browser","appName":"Browser","idle":1,"title":"Docs"}"#
                }
                try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: folder.context, options: .withoutOverwriting)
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
