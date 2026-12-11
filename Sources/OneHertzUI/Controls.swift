import AppKit
import OneHertzCore
import SwiftUI

// The one family every control in the window and the menu-bar panel is drawn from: a
// segmented control, buttons of a few kinds on one surface, a menu's face, a disclosure
// chevron and a capsule. Radius 8 for controls (12 for cards, a capsule for chips), two
// heights, one stroke.

/// A control's height: 28 pt in bars, headers and rows; 34 pt for a pane's main action.
enum ControlHeight {
    case regular, large

    var points: CGFloat { self == .large ? 34 : 28 }
    /// The size of a control's words.
    var textSize: CGFloat { self == .large ? 13 : 11.5 }
}

enum ControlMetrics {
    /// A control's corner.
    static let radius: CGFloat = 8
    /// A segment inside a segmented control's track, 2 pt in from it.
    static let segmentRadius: CGFloat = 6
    static let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
}

/// What a control is for, which decides its fill, edge and text colour.
enum ControlKind {
    /// The one main action of a pane or bar: the accent colour (Export, Play, OK).
    case prominent
    /// An ordinary button or menu: the control fill with a hairline edge.
    case standard
    /// A second action beside a prominent one: the quiet well, no edge.
    case quiet
    /// No surface until it is on or pressed: toolbar and header icons and menus.
    case bare
    /// Record: the window's opposite. Stop: red. Resume: orange.
    case record, stop, attention
}

/// The surface under every button and menu face of the family.
struct ControlSurface: ViewModifier {
    var kind: ControlKind = .standard
    var height: ControlHeight = .regular
    /// Takes the whole width it is given.
    var fills = false
    /// A fixed width, for a control that is only an icon.
    var width: CGFloat?
    /// A toggle that is on.
    var isOn = false
    /// In place of the kind's own text colour.
    var tint: Color?
    var padding: CGFloat = 10
    var isPressed = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .font(.paneFont(height.textSize, weight))
            .lineLimit(1)
            .foregroundStyle(tint ?? foreground)
            .padding(.horizontal, width == nil ? padding : 0)
            .frame(width: width)
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: height.points)
            .background(ControlMetrics.shape.fill(fill))
            .overlay(ControlMetrics.shape.strokeBorder(kind == .standard ? Palette.controlEdge : Color.clear))
            .opacity(isPressed ? 0.8 : isEnabled ? 1 : 0.5)
            .contentShape(ControlMetrics.shape)
    }

    private var weight: NSFont.Weight {
        switch kind {
        case .record, .stop, .attention: .semibold
        default: .medium
        }
    }

    private var foreground: Color {
        switch kind {
        case .prominent, .stop, .attention: .white
        case .record: Palette.onPrimary
        case .standard, .quiet: .primary.opacity(0.85)
        case .bare: isOn ? .primary : .secondary
        }
    }

    private var fill: Color {
        switch kind {
        case .prominent: .accentColor
        case .standard: isOn ? Palette.well : Palette.control
        case .quiet: isOn || isPressed ? Palette.wellOn : Palette.well
        case .bare: isOn || isPressed ? Palette.well : .clear
        case .record: .primary
        case .stop: .red
        case .attention: .orange
        }
    }
}

/// A button of the family: `.buttonStyle(.control(.prominent, height: .large, fills: true))`.
struct ControlButtonStyle: ButtonStyle {
    var kind: ControlKind = .standard
    var height: ControlHeight = .regular
    var fills = false
    var width: CGFloat?
    var isOn = false
    var tint: Color?
    var padding: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ControlSurface(
            kind: kind, height: height, fills: fills, width: width, isOn: isOn, tint: tint, padding: padding,
            isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == ControlButtonStyle {
    static func control(
        _ kind: ControlKind = .standard, height: ControlHeight = .regular, fills: Bool = false, width: CGFloat? = nil,
        isOn: Bool = false, tint: Color? = nil, padding: CGFloat = 10
    ) -> ControlButtonStyle {
        ControlButtonStyle(kind: kind, height: height, fills: fills, width: width, isOn: isOn, tint: tint, padding: padding)
    }

    /// Only an icon, as wide as it is tall.
    static func controlIcon(
        _ kind: ControlKind = .standard, height: ControlHeight = .regular, isOn: Bool = false, tint: Color? = nil
    ) -> ControlButtonStyle {
        ControlButtonStyle(kind: kind, height: height, width: height.points, isOn: isOn, tint: tint)
    }
}

/// A symbol and words, either or both, as a control's label.
struct ControlLabel: View {
    var title: String?
    var symbol: String?

    init(_ title: String? = nil, symbol: String? = nil) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol) }
            if let title { Text(title).lineLimit(1) }
        }
    }
}

/// The face of a menu: what it shows, then the family's one chevron. A SwiftUI menu takes no
/// button style of the app's own, so the face is drawn as the menu's label and the menu is
/// made plain with `controlMenu()`.
struct MenuFace<Content: View>: View {
    var kind: ControlKind = .standard
    var height: ControlHeight = .regular
    var fills = false
    var width: CGFloat?
    var tint: Color?
    var padding: CGFloat = 10
    /// Off for a face that is only an icon.
    var showsChevron = true
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 5) {
            content
            if fills { Spacer(minLength: 0) }
            if showsChevron { MenuChevron() }
        }
        .modifier(ControlSurface(
            kind: kind, height: height, fills: fills, width: width,
            tint: tint ?? (kind == .bare ? .primary.opacity(0.85) : nil), padding: padding))
    }
}

/// The chevron every menu of the family ends with.
struct MenuChevron: View {
    var body: some View {
        Image(systemName: "chevron.down")
            .font(.paneFont(8, .bold))
            .opacity(0.6)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A menu whose label is drawn as it is (a `MenuFace`), with no indicator of the system's.
    func controlMenu() -> some View {
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }

    /// A capsule on a heading: the One Video button and the videos menu.
    func capsuleControl(iconOnly: Bool = false) -> some View {
        font(.paneFont(11, .medium))
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, iconOnly ? 7 : 9)
            .padding(.vertical, 3)
            .chrome(in: Capsule(), interactive: true)
            .contentShape(Capsule())
            .fixedSize()
    }
}

/// The chevron before a heading or line that opens and closes what is under it: it points
/// right when closed and turns down when open.
struct DisclosureChevron: View {
    let isOpen: Bool
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.paneFont(size, .bold))
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .frame(width: 12)
            .accessibilityHidden(true)
    }
}

/// One choice of a few, in the look of the grid/list switch: a quiet track with the chosen
/// segment raised on it.
struct SegmentedControl<Value: Hashable>: View {
    struct Item {
        let value: Value
        var title: String?
        var symbol: String?
        /// A tick after the words (a copy at this speed exists).
        var isMarked = false
        /// What VoiceOver and the tooltip say; the title when nil.
        var help: String?
    }

    /// What the control chooses, for VoiceOver.
    let title: String
    let items: [Item]
    let selection: Value
    /// Segments share the whole width.
    var fills = false
    let choose: @MainActor (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { segment(items[$0]) }
        }
        .padding(2)
        .background(ControlMetrics.shape.fill(Palette.well))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func segment(_ item: Item) -> some View {
        let isOn = item.value == selection
        let shape = RoundedRectangle(cornerRadius: ControlMetrics.segmentRadius, style: .continuous)
        return Button { choose(item.value) } label: {
            HStack(spacing: 3) {
                if let symbol = item.symbol { Image(systemName: symbol).font(.paneFont(11, .semibold)) }
                if let title = item.title { Text(title).lineLimit(1).fixedSize() }
                if item.isMarked { Image(systemName: "checkmark").font(.paneFont(8, .bold)).opacity(0.7) }
            }
            .font(.paneFont(ControlHeight.regular.textSize, .medium).monospacedDigit())
            .padding(.horizontal, item.title == nil ? 0 : 8)
            .frame(minWidth: 26)
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: ControlHeight.regular.points - 4)
            .background(
                shape.fill(isOn ? Palette.wellSelection : Color.clear)
                    .shadow(color: .black.opacity(isOn ? 0.12 : 0), radius: 1, y: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? Color.primary : Color.secondary)
        .help(item.help ?? item.title ?? "")
        .accessibilityLabel(item.help ?? item.title ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The share speed as a segmented control: in the selection bar and both inspectors.
struct SpeedSegments: View {
    let speed: ShareExporter.Speed
    var fills = false
    /// The speeds a copy exists at, each ticked.
    var made: Set<ShareExporter.Speed> = []
    let set: @MainActor (ShareExporter.Speed) -> Void

    var body: some View {
        SegmentedControl(
            title: MenuSettings.speedTitle,
            items: ShareExporter.Speed.allCases.map { speed in
                let name = WorkspaceText.speedName(speed)
                return .init(
                    value: speed, title: name, isMarked: made.contains(speed),
                    help: "\(name), \(WorkspaceText.speedText(speed))" + (made.contains(speed) ? ", copy made" : ""))
            },
            selection: speed, fills: fills, choose: set)
    }
}
