import OneHertzCore
import SwiftUI

/// The sheet for a new project or a project's name and colour: a name field, seven colour
/// dots, Cancel and the confirm button. Return confirms and Escape cancels, handled here (the
/// window's own Escape reads only its own window's key presses).
package struct ProjectSheet: View {
    package enum Mode: Equatable {
        case new
        case edit(ProjectList.Project)

        package var title: String {
            switch self {
            case .new: "New Project"
            case .edit: "Rename Project"
            }
        }

        package var confirmTitle: String {
            switch self {
            case .new: "Create Project"
            case .edit: "Save"
            }
        }
    }

    let mode: Mode
    /// Called with the cleaned name and the colour.
    let confirm: (String, ProjectList.Colour) -> Void
    let cancel: () -> Void

    @State private var name: String
    @State private var colour: ProjectList.Colour
    @FocusState private var nameFocused: Bool

    static let nameCaption = "Name"
    static let colourCaption = "Colour"
    static let cancelTitle = "Cancel"
    static let newColour = ProjectList.Colour.blue

    package init(
        mode: Mode, name: String? = nil, colour: ProjectList.Colour? = nil,
        confirm: @escaping (String, ProjectList.Colour) -> Void, cancel: @escaping () -> Void
    ) {
        self.mode = mode
        self.confirm = confirm
        self.cancel = cancel
        switch mode {
        case .new:
            _name = State(initialValue: name ?? "")
            _colour = State(initialValue: colour ?? Self.newColour)
        case .edit(let project):
            _name = State(initialValue: name ?? project.name)
            _colour = State(initialValue: colour ?? project.colour)
        }
    }

    /// The name as the project would keep it; nil while it is blank.
    static func cleaned(_ name: String) -> String? { ProjectList.cleaned(name: name) }

    /// Whether the confirm button is on: the cleaned name is not empty.
    static func canConfirm(name: String) -> Bool { cleaned(name) != nil }

    private func submit() {
        guard let cleaned = Self.cleaned(name) else { return }
        confirm(cleaned, colour)
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(mode.title).font(.paneFont(15, .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.nameCaption).font(.paneFont(11)).foregroundStyle(.secondary)
                TextField(ProjectText.namePrompt, text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .onSubmit { submit() }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.colourCaption).font(.paneFont(11)).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(ProjectList.Colour.allCases, id: \.self) { swatch($0) }
                }
            }
            HStack {
                Spacer()
                Button(Self.cancelTitle, action: cancel)
                    .buttonStyle(.control())
                    .keyboardShortcut(.cancelAction)
                Button(mode.confirmTitle) { submit() }
                    .buttonStyle(.control(.prominent))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!Self.canConfirm(name: name))
            }
        }
        .padding(20)
        .frame(width: 320)
        .onAppear { nameFocused = true }
    }

    private func swatch(_ item: ProjectList.Colour) -> some View {
        let isOn = item == colour
        return Button { colour = item } label: {
            ProjectDot(colour: item, size: 18)
                .padding(3)
                .overlay(Circle().strokeBorder(isOn ? Color.primary.opacity(0.7) : Color.clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(ProjectText.colourName(item))
        .accessibilityLabel(ProjectText.colourName(item))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// What a person reads in the sheet, in order.
    package static func labels(mode: Mode, name: String = "", colour: ProjectList.Colour? = nil) -> [String] {
        let shown: String
        let chosen: ProjectList.Colour
        switch mode {
        case .new: (shown, chosen) = (name, colour ?? newColour)
        case .edit(let project): (shown, chosen) = (name.isEmpty ? project.name : name, colour ?? project.colour)
        }
        let colours = ProjectList.Colour.allCases.map { "\(ProjectText.colourName($0))\($0 == chosen ? " [on]" : "")" }
        return [
            "title: \(mode.title)",
            "\(nameCaption) field: \"\(shown)\" (placeholder: \(ProjectText.namePrompt))",
            "\(colourCaption): \(colours.joined(separator: ", "))",
            "button: \(cancelTitle) (Escape)",
            "button: \(mode.confirmTitle) (Return)\(canConfirm(name: shown) ? "" : " (disabled)")",
        ]
    }
}
