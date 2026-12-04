import Testing
@testable import OneHertzUI

/// The window is something to open on purpose: the menu-bar panel has the button for it,
/// and the window itself does not.
@MainActor
@Suite struct WindowTests {
    private func panel(_ host: MenuPanel.Host) -> MenuPanel {
        MenuPanel(capture: CaptureState(phase: .ready), recordings: [], update: nil, settings: MenuSettings(), host: host)
    }

    @Test func onlyTheMenuBarPanelOffersToOpenTheWindow() {
        #expect(panel(.menu).labels.contains { $0.contains("button: Open Window") })
        #expect(!panel(.window).labels.contains { $0.contains("Open Window") })
    }
}
