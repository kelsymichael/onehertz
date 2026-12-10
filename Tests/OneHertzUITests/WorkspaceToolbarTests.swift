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

    @Test func theToolbarListsEveryControlWithItsShortcut() {
        let labels = panel().labels.joined(separator: "\n")
        for word in ["⌘B", "⌘F", "⇧⌘B", "Filter clips…", "Finder", "grid, list", "Newest First", "OneHertz"] {
            #expect(labels.contains(word), "missing \(word)")
        }
        #expect(!labels.contains("Clear Filter"))
        #expect(panel(query: "notes").labels.joined().contains("Clear Filter"))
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
