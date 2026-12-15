import AppKit
import OneHertzCore
import SwiftUI

/// The left panel: the library. What the centre column lists (every clip, the made
/// videos), what the library takes on disk, the update status, Preferences and Quit. The
/// gear swaps it for `PreferencesPane`. It shows nothing about the capture, which lives in
/// the window's header (`WorkspaceStrip`), and so reads no value that changes every second.
struct WorkspaceSidebar: View {
    let scope: LibraryScope
    /// How many clips and how many made videos the library holds.
    let clipCount: Int
    /// How many recordings are marked to keep.
    var favoriteCount = 0
    let videoCount: Int
    /// The projects in list order and how many recordings name each, by id.
    var projects: [ProjectList.Project] = []
    var projectCounts: [String: Int] = [:]
    var newProject: () -> Void = {}
    var renameProject: (ProjectList.Project) -> Void = { _ in }
    var removeProject: (ProjectList.Project) -> Void = { _ in }
    let footprint: LibraryFootprint
    let update: UpdateState?
    let settings: MenuSettings
    let showsPreferences: Bool
    let actions: MenuActions
    let choose: (LibraryScope) -> Void
    let setShowsPreferences: (Bool) -> Void

    static let heading = "Library"

    /// A heading's help and what VoiceOver reads as its state.
    static func sectionHelp(_ title: String, collapsed: Bool) -> String { collapsed ? "Show \(title)" : "Hide \(title)" }
    static let openValue = "open"
    static let closedValue = "closed"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let preferencesTitle = "Preferences"
    static let preferencesHelp = "Preferences (⌘,)"
    static let quitHelp = "Quit OneHertz (⌘Q)"

    static func count(_ scope: LibraryScope, clips: Int, videos: Int, favorites: Int = 0) -> Int {
        switch scope {
        case .all: clips
        case .favorites: favorites
        case .madeVideos: videos
        case .project: 0
        }
    }

    /// The scope's row, however it is drawn: the fixed rows and one per project.
    private func isOn(_ project: ProjectList.Project) -> Bool { scope == .project(project.id) }

    var body: some View {
        Group {
            if showsPreferences {
                PreferencesPane(update: update, settings: settings, actions: actions, bindsShortcuts: false) { setShowsPreferences(false) }
                    .padding(14)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        sectionHeading(Self.heading, collapsed: settings.collapsesLibrary) {
                            actions.setCollapsesLibrary(!settings.collapsesLibrary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 2)
                        // Each section's rows are one group, so they come and go as one piece
                        // (`DrawerReveal`): uncovered as far as what is below has moved.
                        if !settings.collapsesLibrary {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(LibraryScope.fixed, id: \.self) { row($0) }
                            }
                            .transition(DrawerReveal.transition)
                        }
                        projectsHeading
                        if !settings.collapsesProjects {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(projects) { projectRow($0) }
                            }
                            .transition(DrawerReveal.transition)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: settings.collapsesLibrary)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: settings.collapsesProjects)
                    }
                    .scrollIndicators(.automatic)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 10) {
                        footprintBlock
                        if let update, update.status.isWorthShowing {
                            UpdateStatusView(update: update, actions: actions.update)
                                .font(.callout)
                                .buttonStyle(.borderless)
                                .lineLimit(1)
                        }
                        footer
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                }
            }
        }
        // No surface of its own: the panel lies on the window's frame (`ChromeFrame`) and
        // runs to the window's left and bottom edges.
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// A section's heading: a button over the whole line that puts the rows under it away
    /// or brings them back, with a chevron before the word.
    private func sectionHeading(_ title: String, collapsed: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 3) {
                DisclosureChevron(isOpen: !collapsed, size: 8.5).opacity(0.75)
                Text(title)
                    .textCase(.uppercase)
                    .font(.paneFont(11, .semibold))
                    .tracking(0.55)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Self.sectionHelp(title, collapsed: collapsed))
        .accessibilityLabel(title)
        .accessibilityValue(collapsed ? Self.closedValue : Self.openValue)
    }

    private var projectsHeading: some View {
        HStack(spacing: 0) {
            sectionHeading(ProjectText.heading, collapsed: settings.collapsesProjects) {
                actions.setCollapsesProjects(!settings.collapsesProjects)
            }
            Button(action: newProject) {
                Image(systemName: "plus").font(.paneFont(11, .semibold)).frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(ProjectText.newTitle)
            .accessibilityLabel(ProjectText.newTitle)
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func projectRow(_ project: ProjectList.Project) -> some View {
        let on = isOn(project)
        return Button { choose(.project(project.id)) } label: {
            HStack(spacing: 8) {
                ProjectDot(colour: project.colour).frame(width: 18)
                Text(project.name)
                    .font(.paneFont(12.5, on ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text("\(projectCounts[project.id] ?? 0)")
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(ControlMetrics.shape.fill(on ? Palette.well : Color.clear))
            .contentShape(ControlMetrics.shape)
        }
        .buttonStyle(.plain)
        .help(LibraryScope.project(project.id).help(in: projects))
        .accessibilityAddTraits(on ? .isSelected : [])
        .contextMenu {
            Button(ProjectText.renameTitle) { renameProject(project) }
            Menu(ProjectText.colourTitle) {
                ForEach(ProjectList.Colour.allCases, id: \.self) { colour in
                    Toggle(ProjectText.colourName(colour), isOn: Binding(
                        get: { project.colour == colour }, set: { _ in actions.recolourProject(project.id, colour) }))
                }
            }
            Divider()
            Button(ProjectText.removeTitle) { removeProject(project) }
        }
    }

    private func row(_ item: LibraryScope) -> some View {
        let isOn = item == scope
        return Button { choose(item) } label: {
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .font(.paneFont(13))
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                Text(item.title)
                    .font(.paneFont(12.5, isOn ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Self.count(item, clips: clipCount, videos: videoCount, favorites: favoriteCount))")
                    .font(.paneFont(11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(ControlMetrics.shape.fill(isOn ? Palette.well : Color.clear))
            .contentShape(ControlMetrics.shape)
        }
        .buttonStyle(.plain)
        .help(item.help(in: projects))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var footprintBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LibraryFootprint.title)
                .font(.paneFont(11, .medium))
                .foregroundStyle(.secondary)
            Text(WorkspaceText.footer(bytes: footprint.total))
                .font(.paneFont(15, .semibold).monospacedDigit())
            Text(footprint.breakdown)
                .font(.paneFont(11).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .help(LibraryFootprint.help)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack {
            Button { setShowsPreferences(true) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape").font(.paneFont(12.5))
                    Text(Self.preferencesTitle).font(.paneFont(11.5, .medium))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(Self.preferencesHelp)
            Spacer()
            Button("Quit") { actions.quit() }
                .buttonStyle(.plain)
                .font(.paneFont(11.5, .medium))
                .foregroundStyle(.secondary)
                .help(Self.quitHelp)
        }
    }

    /// What a person reads in the panel, in order.
    static func labels(
        scope: LibraryScope, clipCount: Int, favoriteCount: Int = 0, videoCount: Int, footprint: LibraryFootprint, update: UpdateState?,
        settings: MenuSettings, showsPreferences: Bool,
        projects: [ProjectList.Project] = [], projectCounts: [String: Int] = [:]
    ) -> [String] {
        if showsPreferences { return PreferencesPane.labels(update: update, settings: settings, bindsShortcuts: false) }
        // A heading is a button; one whose rows are put away says so and lists none.
        var lines = ["heading: \(heading)\(settings.collapsesLibrary ? " (\(closedValue); help: \(sectionHelp(heading, collapsed: true)))" : "")"]
        if !settings.collapsesLibrary {
            lines += LibraryScope.fixed.map {
                "  \($0 == scope ? "[\($0.title)]" : $0.title) \(count($0, clips: clipCount, videos: videoCount, favorites: favoriteCount)) (help: \($0.help(in: projects)))"
            }
        }
        lines.append("heading: \(ProjectText.heading)\(settings.collapsesProjects ? " (\(closedValue); help: \(sectionHelp(ProjectText.heading, collapsed: true)))" : "") (button: +, help: \(ProjectText.newTitle))")
        for project in settings.collapsesProjects ? [] : projects {
            let name = scope == .project(project.id) ? "[\(project.name)]" : project.name
            lines.append("  \(name) \(projectCounts[project.id] ?? 0) (dot: \(ProjectText.colourName(project.colour)); right-click: \(ProjectText.renameTitle), \(ProjectText.colourTitle) (\(ProjectList.Colour.allCases.map { "\(ProjectText.colourName($0))\($0 == project.colour ? " [on]" : "")" }.joined(separator: ", "))), \(ProjectText.removeTitle) (asks first: \(ProjectText.removeMessage)))")
        }
        lines.append("footprint: \(LibraryFootprint.title) \(WorkspaceText.footer(bytes: footprint.total)) · \(footprint.breakdown) (help: \(LibraryFootprint.help))")
        if let update, update.status.isWorthShowing { lines += update.labels }
        lines.append("footer: button: \(preferencesTitle) (help: \(preferencesHelp)); button: Quit (help: \(quitHelp))")
        return lines
    }
}

/// How a section's rows come and go: they stay where they are and are uncovered from the
/// top down, in step with whatever is below them moving away, and covered again from the
/// bottom up. A plain fade showed the rows through the heading that slid over them.
struct DrawerReveal: ViewModifier {
    let shown: Bool

    static let transition = AnyTransition.modifier(active: DrawerReveal(shown: false), identity: DrawerReveal(shown: true))

    func body(content: Content) -> some View {
        content.mask(alignment: .top) {
            Rectangle().scaleEffect(x: 1, y: shown ? 1 : 0, anchor: .top)
        }
    }
}
