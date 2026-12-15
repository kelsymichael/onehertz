import Foundation
import Testing
@testable import OneHertzCore
@testable import OneHertzUI

@MainActor
@Suite struct WorkspaceToolbarTests {
    private func panel(layout: WorkspaceLayout = WorkspaceLayout(), query: String = "", sort: ClipSort = .newest) -> WorkspacePanel {
        WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: [], update: nil,
            settings: MenuSettings(sort: sort), layout: layout, initial: .init(query: query))
    }

    @Test func theWindowListsEveryControlWithItsShortcut() {
        let labels = panel().labels.joined(separator: "\n")
        for word in ["⌘B", "⌘F", "⇧⌘B", "Filter clips…", "Finder", "grid, list", "Newest First", "OneHertz"] {
            #expect(labels.contains(word), "missing \(word)")
        }
        #expect(!labels.contains("Clear Filter"))
        #expect(panel(query: "notes").labels.joined().contains("Clear Filter"))
    }

    /// What acts on the clips is over the clips, not in the window's toolbar: the filter
    /// field, the sort and grid or list are listed under "== clips", after the header line.
    @Test func theFilterTheSortAndTheLayoutAreInTheClipsHeader() throws {
        let lines = panel().labels
        let toolbar = try #require(lines.firstIndex(of: "== toolbar"))
        let capture = try #require(lines.firstIndex { $0.hasPrefix("== capture") })
        let clips = try #require(lines.firstIndex(of: "== clips"))
        let bar = lines[toolbar..<capture].joined(separator: "\n")
        #expect(bar.contains("Sidebar") && bar.contains("OneHertz") && bar.contains("Finder") && bar.contains("Inspector"))
        #expect(!bar.contains("filter field") && !bar.contains("sort menu") && !bar.contains("switch:"))
        let under = Array(lines[(clips + 1)...])
        #expect(under.first == "header: CLIPS")
        let field = try #require(under.firstIndex { $0.hasPrefix("filter field (⌘F") })
        let sort = try #require(under.firstIndex { $0.hasPrefix("sort menu:") })
        let layout = try #require(under.firstIndex { $0.hasPrefix("switch: [grid]") })
        #expect(field == 1 && field < sort && sort < layout)
        // Made videos are not clips: none of the three is offered over them.
        let videos = WorkspacePanel(
            capture: CaptureState(phase: .ready), recordings: [], update: nil, settings: MenuSettings(),
            initial: .init(scope: .madeVideos)).labels.joined(separator: "\n")
        #expect(videos.contains("== made videos"))
        #expect(!videos.contains("filter field") && !videos.contains("sort menu") && !videos.contains("switch:"))
    }

    /// A filter is for clips. Over the made videos no field shows one or clears it, so
    /// none is in force there: a video's row and its inspector still find every clip. It
    /// is back, with its field, when the clips are.
    @Test func noFilterIsInForceOverTheMadeVideos() {
        func recording(_ name: String) -> Recording {
            Recording(
                folder: SessionFolder(url: URL(fileURLWithPath: "/made-up/\(name)")),
                summary: ScreenRecorder.Summary(frames: 600, repeatedFrames: 0, droppedFrames: 0, seconds: 600, bytes: 1000),
                bytes: 1000, isInProgress: false, playable: [], created: Date(timeIntervalSinceReferenceDate: 800_000_000))
        }
        let recordings = [recording("2026-12-10_09-00-00"), recording("2026-12-10_10-00-00")]
        func listed(_ scope: LibraryScope, filters: ClipFilters = ClipFilters()) -> Int {
            WorkspacePanel(
                capture: CaptureState(phase: .ready), recordings: recordings, update: nil, settings: MenuSettings(),
                initial: .init(query: "no clip says this", filters: filters, scope: scope)).sections.flatMap(\.clips).count
        }
        #expect(listed(.all) == 0)
        #expect(listed(.madeVideos) == 2)
        var chips = ClipFilters()
        chips.toggle(app: "An App No Clip Used")
        #expect(listed(.madeVideos, filters: chips) == 2)
    }

    /// The labels say what the header draws at the column's width: no count where it is
    /// not shown, and the three menus marked where they are icons.
    @Test func theHeadersLabelsFollowTheColumnsWidth() {
        func lines(_ width: CGFloat) -> [String] {
            ClipsHeader.labels(title: "Clips", summary: "3 clips · 1 GB", query: "", layout: .grid, sort: .newest, width: width)
        }
        let wide = lines(ClipsHeader.Fit.labelsFrom)
        #expect(wide.first == "header: CLIPS · 3 clips · 1 GB" && wide.contains { $0.contains("shows: Newest") })
        #expect(!wide.contains { $0.contains("[an icon]") })
        let icons = lines(ClipsHeader.Fit.labelsFrom - 1)
        #expect(icons.first == "header: CLIPS · 3 clips · 1 GB" && icons.contains { $0.contains("shows: an icon") })
        #expect(icons.filter { $0.hasSuffix("[an icon]") }.map { $0.prefix(12) } == ["menu: Filter", "menu: View ("])
        #expect(lines(ClipsHeader.Fit.summaryFrom - 1).first == "header: CLIPS")
    }

    @Test func theSortMenuShowsTheChosenOrder() {
        let labels = panel(sort: .largest).labels.joined(separator: "\n")
        #expect(labels.contains("[Largest First]") && labels.contains("shows: Largest"))
    }

    @Test func theWindowGoesDownToItsCentreColumnWhateverIsWanted() {
        #expect(WorkspacePanel.minimumWidth == WorkspaceMetrics.centreMinimumWidth)
        let all = WorkspaceMetrics.sidebarWidth + WorkspaceMetrics.centreMinimumWidth + WorkspaceMetrics.inspectorWidth
        #expect(WorkspaceLayout().fittingWidth == all)
        #expect(WorkspaceLayout(showsSidebar: false, showsInspector: false).fittingWidth == WorkspaceMetrics.centreMinimumWidth)
        #expect(WorkspaceLayout(showsInspector: false).fittingWidth == all - WorkspaceMetrics.inspectorWidth)
    }
}
