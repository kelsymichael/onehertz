import AppKit
import OneHertzCore
import SwiftUI

/// The words of projects: the sidebar's section, the menus that put clips in one, and the
/// marks on a clip. A clip names at most one project by id; a project no longer in the list
/// shows as none.
enum ProjectText {
    static let heading = "Projects"
    static let newTitle = "New Project…"
    static let newHelp = "Make a project to put clips in"
    static let renameTitle = "Rename…"
    static let colourTitle = "Colour"
    static let removeTitle = "Remove Project"
    static let removeHelp = "Take the project off the list; its clips are kept"
    static let caption = "Project"
    static let none = "None"
    static let mixed = "Mixed"
    static let emptyTitle = "No clips in this project yet"
    static let emptyText = "Select a clip and choose this project in the inspector's Project menu, or right-click the clip."
    static let removeMessage = "Its clips are kept. They only lose the project."
    static let namePrompt = "e.g. Q1 Design Sprint"

    static func colourName(_ colour: ProjectList.Colour) -> String {
        switch colour {
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .grey: "Grey"
        }
    }

    static func removeTitle(for project: ProjectList.Project) -> String { "Remove “\(project.name)”?" }

    /// What a group of recordings have in common.
    enum Shared: Equatable {
        case none
        case one(String)
        case mixed
    }

    /// The project a recording is in, if it is still on the list.
    static func project(of recording: Recording, in projects: [ProjectList.Project]) -> ProjectList.Project? {
        guard let id = recording.notes?.project else { return nil }
        return projects.first { $0.id == id }
    }

    static func shared(_ recordings: [Recording], in projects: [ProjectList.Project]) -> Shared {
        let ids = Set(recordings.map { project(of: $0, in: projects)?.id })
        guard ids.count == 1, let only = ids.first else { return ids.isEmpty ? .none : .mixed }
        return only.map(Shared.one) ?? .none
    }

    /// How many recordings name each project, by project id.
    static func counts(_ recordings: [Recording], in projects: [ProjectList.Project]) -> [String: Int] {
        let known = Set(projects.map(\.id))
        var found: [String: Int] = [:]
        for recording in recordings {
            if let id = recording.notes?.project, known.contains(id) { found[id, default: 0] += 1 }
        }
        return found
    }

    /// What the picker shows: the project's name, "None" or "Mixed".
    static func pickerTitle(_ shared: Shared, in projects: [ProjectList.Project]) -> String {
        switch shared {
        case .none: none
        case .mixed: mixed
        case .one(let id): projects.first { $0.id == id }?.name ?? none
        }
    }

    /// The choices of a Project menu as words, the current one marked.
    static func choicesLabel(_ shared: Shared, in projects: [ProjectList.Project]) -> String {
        var items = ["\(none)\(shared == .none ? " [on]" : "")"]
        items += projects.map { "\($0.name)\(shared == .one($0.id) ? " [on]" : "")" }
        items.append(newTitle)
        return items.joined(separator: ", ")
    }

    /// The right-click menu's submenu, for the labels.
    static func menuLabel(_ clip: Clip, in projects: [ProjectList.Project]) -> String {
        "\(caption) (\(choicesLabel(shared([clip.recording], in: projects), in: projects)))"
    }

    /// The mark in a clip's line: "[project: Website]", nothing for none.
    static func markLabel(_ clip: Clip, in projects: [ProjectList.Project]) -> String? {
        project(of: clip.recording, in: projects).map { "[project: \($0.name)]" }
    }
}

/// The projects on the list and how to start a new one for some recordings: set once by the
/// window and read by the menus and marks, so no card or row carries them as a parameter.
struct ProjectContext {
    var projects: [ProjectList.Project] = []
    /// Opens the New Project sheet; the project made is given to these recordings.
    var create: @MainActor ([Recording]) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var projectContext = ProjectContext()
}

/// A project's colour as a dot.
struct ProjectDot: View {
    let colour: ProjectList.Colour
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(Palette.project(colour)).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A small dot and the project's name, after a clip's other tags.
struct ProjectTag: View {
    let project: ProjectList.Project
    var showsName = true

    var body: some View {
        HStack(spacing: 4) {
            ProjectDot(colour: project.colour, size: 7)
            if showsName {
                Text(project.name).lineLimit(1).truncationMode(.tail)
            }
        }
        .foregroundStyle(.secondary)
        .help("Project: \(project.name)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Project \(project.name)")
    }
}

/// The items that put recordings in a project: None, each project (the current one ticked),
/// then New Project…. Used inside a menu or a submenu.
struct ProjectMenuItems: View {
    let targets: [Recording]
    let actions: MenuActions
    @Environment(\.projectContext) private var context

    var body: some View {
        let shared = ProjectText.shared(targets, in: context.projects)
        Toggle(ProjectText.none, isOn: Binding(get: { shared == .none }, set: { _ in actions.setProject(targets, nil) }))
        ForEach(context.projects) { project in
            Toggle(project.name, isOn: Binding(get: { shared == .one(project.id) }, set: { _ in actions.setProject(targets, project.id) }))
        }
        Divider()
        Button(ProjectText.newTitle) { context.create(targets) }
    }
}

/// "Project" over a menu showing the current project (dot and name), "None" or "Mixed".
struct ProjectPicker: View {
    let targets: [Recording]
    let actions: MenuActions
    var isDisabled = false
    @Environment(\.projectContext) private var context

    var body: some View {
        let shared = ProjectText.shared(targets, in: context.projects)
        VStack(alignment: .leading, spacing: 4) {
            Text(ProjectText.caption).font(.paneFont(10)).foregroundStyle(Palette.caption)
            Menu {
                ProjectMenuItems(targets: targets, actions: actions)
            } label: {
                MenuFace(fills: true) {
                    if case .one(let id) = shared, let project = context.projects.first(where: { $0.id == id }) {
                        ProjectDot(colour: project.colour)
                    }
                    Text(ProjectText.pickerTitle(shared, in: context.projects)).truncationMode(.tail)
                }
            }
            .controlMenu()
            .disabled(isDisabled)
        }
    }
}
