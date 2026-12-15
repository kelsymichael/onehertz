import AppKit
import OneHertzCore
import SwiftUI

/// What the first-run window's buttons do. Every one does nothing unless set, so a tool can
/// draw the pages without asking macOS for anything.
package struct OnboardingActions {
    package var go: @MainActor (OnboardingStep) -> Void = { _ in }
    package var finish: @MainActor () -> Void = {}
    /// Asks macOS for Screen Recording the first time, opens System Settings after that.
    package var askForScreen: @MainActor () -> Void = {}
    package var reopen: @MainActor () -> Void = {}
    package var askForNotifications: @MainActor () -> Void = {}
    package var openNotificationSettings: @MainActor () -> Void = {}
    package var setAppearance: @MainActor (AppearanceChoice) -> Void = { _ in }
    package var setShowsInDock: @MainActor (Bool) -> Void = { _ in }
    package var setShowsInMenuBar: @MainActor (Bool) -> Void = { _ in }
    package var setOpensAtLogin: @MainActor (Bool) -> Void = { _ in }

    package init() {}
}

package enum OnboardingMetrics {
    package static let width: CGFloat = 680
    package static let height: CGFloat = 600
    static let footerHeight: CGFloat = 64
    static let margin: CGFloat = 44
}

/// The first-run window: what OneHertz is, the two permissions and why, then appearance and
/// where the app shows. It reads `RecorderModel` and hands plain values to `OnboardingPanel`.
package struct OnboardingView: View {
    private let model: RecorderModel

    package init(model: RecorderModel = .shared) {
        self.model = model
    }

    package var body: some View {
        OnboardingPanel(
            state: model.onboardingState, settings: model.settings,
            icon: NSApplication.shared.applicationIconImage, actions: actions
        )
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { model.refresh() }
        // The person allows things in System Settings while this window shows.
        .task {
            while !Task.isCancelled {
                model.checkAccess()
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
            }
        }
    }

    private var actions: OnboardingActions {
        var actions = OnboardingActions()
        actions.go = { model.setOnboardingStep($0) }
        actions.finish = { model.finishOnboarding() }
        actions.askForScreen = { model.askForScreenAccess() }
        actions.reopen = { model.reopen() }
        actions.askForNotifications = { model.askForNotifications() }
        actions.openNotificationSettings = { model.openNotificationSettings() }
        actions.setAppearance = { model.appearance = $0 }
        actions.setShowsInDock = { model.setShowsInDock($0) }
        actions.setShowsInMenuBar = { model.setShowsInMenuBar($0) }
        actions.setOpensAtLogin = { model.setOpensAtLogin($0) }
        return actions
    }
}

/// The first-run window's pages from plain values.
package struct OnboardingPanel: View {
    let state: OnboardingState
    let settings: MenuSettings
    /// The app's icon; a drawn mark stands in when there is none (a tool).
    let icon: NSImage?
    /// The seconds the welcome page's strip shows; nil counts them from when it appears.
    let tick: Int?
    let actions: OnboardingActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    package init(
        state: OnboardingState, settings: MenuSettings, icon: NSImage? = nil, tick: Int? = nil,
        actions: OnboardingActions = OnboardingActions()
    ) {
        self.state = state
        self.settings = settings
        self.icon = icon
        self.tick = tick
        self.actions = actions
    }

    package var labels: [String] { Onboarding.labels(state, settings: settings) }

    package var body: some View {
        VStack(spacing: 0) {
            // Every page is laid out once and stays; the ones not shown wait a window's width
            // to the left (earlier) or right (later). A page change moves each part of a page
            // by itself (`staged`), so a press on the way turns it round from where it is.
            ZStack(alignment: .top) {
                ForEach(OnboardingStep.allCases, id: \.self) { step in
                    let place = step.index - state.step.index
                    page(step)
                        .padding(.horizontal, OnboardingMetrics.margin)
                        .padding(.top, 52)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .environment(\.pagePlace, place)
                        .allowsHitTesting(place == 0)
                        .accessibilityHidden(place != 0)
                }
            }
            .clipped()
            footer
        }
        .animation(Motion.page(reduceMotion: reduceMotion), value: state.step)
        .frame(width: OnboardingMetrics.width, height: OnboardingMetrics.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private func page(_ step: OnboardingStep) -> some View {
        switch step {
        case .welcome: WelcomePage(icon: icon, tick: tick)
        case .permissions: PermissionsPage(state: state, actions: actions)
        case .setup: SetupPage(settings: settings, actions: actions)
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.self) { step in
                    Capsule()
                        .fill(step == state.step ? Color.accentColor : Color.primary.opacity(0.16))
                        .frame(width: step == state.step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(OnboardingStep.allCases.firstIndex(of: state.step)! + 1) of \(OnboardingStep.allCases.count)")
            HStack {
                if let previous = state.step.previous {
                    Button(Onboarding.backTitle) { actions.go(previous) }
                        .buttonStyle(.control(.quiet, height: .large, padding: 16))
                        .transition(.opacity.combined(with: .offset(x: -10)))
                }
                Spacer()
                Button(state.step.continueTitle) {
                    if let next = state.step.next { actions.go(next) } else { actions.finish() }
                }
                .buttonStyle(.control(.prominent, height: .large, padding: 18))
                .keyboardShortcut(.defaultAction)
                .geometryGroup()
            }
        }
        .padding(.horizontal, 24)
        .frame(height: OnboardingMetrics.footerHeight)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}

extension EnvironmentValues {
    /// How many pages a page is from the one shown: 0 for it, under 0 before it, over after.
    @Entry var pagePlace = 0
}

/// A part of a page that moves with its page: at rest when the page is shown, a window's
/// width away when it is not. Parts follow one another by `order`, so a page comes in as
/// layers and not as one sheet. Nothing moves with Reduce Motion.
private struct Staged: ViewModifier {
    let order: Int
    @Environment(\.pagePlace) private var place
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: CGFloat(place) * OnboardingMetrics.width)
            // A page that leaves goes nearly as one; the one that comes in is the layered one.
            .animation(Motion.page(reduceMotion: reduceMotion, order: order, leaving: place != 0), value: place)
    }
}

/// A part of the welcome page the first time it shows: it fades in and rises into place.
private struct Arriving: ViewModifier {
    let order: Int
    let arrived: Bool

    func body(content: Content) -> some View {
        content
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived ? 0 : 16)
            .animation(Motion.page.delay(0.12 + Double(order) * 0.08), value: arrived)
    }
}

private extension View {
    func staged(_ order: Int) -> some View { modifier(Staged(order: order)) }
}

/// A page's heading: a title and one line under it.
private struct PageHeading: View {
    let title: String
    let line: String?

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.paneFont(24, .bold))
            if let line {
                Text(line).font(.paneFont(13.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Welcome

private struct WelcomePage: View {
    let icon: NSImage?
    let tick: Int?
    /// The seconds counted while the page is shown and the window is in front.
    @State private var counted = 1
    /// Whether the page has shown itself once: a tool's picture starts there.
    @State private var arrived: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pagePlace) private var place
    @Environment(\.controlActiveState) private var activity

    init(icon: NSImage?, tick: Int?) {
        self.icon = icon
        self.tick = tick
        _arrived = State(initialValue: tick != nil)
    }

    private var seconds: Int { tick ?? (reduceMotion ? SecondsStrip.still : counted) }
    private var isShown: Bool { arrived || reduceMotion }
    /// Nothing counts on another page, in a window that is not in front, or for a tool.
    private var isCounting: Bool { tick == nil && !reduceMotion && place == 0 && activity != .inactive }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // A glow of the recording's red behind the icon, which beats once a second.
                Circle()
                    .fill(RadialGradient(colors: [Color.red.opacity(0.16), .clear], center: .center, startRadius: 10, endRadius: 150))
                    .frame(width: 300, height: 300)
                    .keyframeAnimator(initialValue: 0.0, trigger: seconds) { glow, beat in
                        glow.scaleEffect(1 + 0.1 * beat).opacity(1 + 0.6 * beat)
                    } keyframes: { _ in
                        CubicKeyframe(1, duration: 0.16)
                        CubicKeyframe(0, duration: 0.74)
                    }
                    .frame(width: 96, height: 96)
                    .allowsHitTesting(false)
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().interpolation(.high).frame(width: 96, height: 96)
                    } else {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.blank)
                            .frame(width: 84, height: 84)
                            .overlay(Circle().fill(.red).frame(width: 26, height: 26))
                            .frame(width: 96, height: 96)
                    }
                }
                .scaleEffect(isShown ? 1 : 0.72)
                .animation(.spring(duration: 0.7, bounce: 0.4), value: arrived)
            }
            .opacity(isShown ? 1 : 0)
            .animation(.easeOut(duration: 0.3), value: arrived)
            .staged(0)
            .accessibilityHidden(true)
            PageHeading(title: Onboarding.welcomeTitle, line: Onboarding.welcomeLine)
                .padding(.top, 18)
                .modifier(Arriving(order: 0, arrived: isShown))
                .staged(1)
            SecondsStrip(seconds: seconds)
                .padding(.top, 30)
                .modifier(Arriving(order: 1, arrived: isShown))
                .staged(2)
            HStack(alignment: .top, spacing: 14) {
                ForEach(Onboarding.points.indices, id: \.self) { index in
                    PointCard(point: Onboarding.points[index], tint: PointCard.tints[index % PointCard.tints.count])
                    .modifier(Arriving(order: 2 + index, arrived: isShown))
                    .staged(3 + index)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 30)
        }
        // The page is short: it sits in the middle of the room above the footer.
        .frame(maxHeight: .infinity)
        .padding(.bottom, 24)
        .onAppear { arrived = true }
        .task(id: isCounting) {
            guard isCounting else { return }
            while true {
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(20))
                if Task.isCancelled { return }
                counted += 1
            }
        }
    }
}

/// One of the welcome page's three cards: the point's symbol on a tile of the card's own
/// colour, its fact in a tag, then the words. The card itself never moves: under the pointer
/// its edge takes the colour and its shadow deepens, eased. The hover is the card's own state.
private struct PointCard: View {
    let point: (symbol: String, title: String, line: String, fact: String)
    let tint: Color
    @State private var pointerIsOver = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let tints: [Color] = [.red, .blue, .green]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: point.symbol)
                    .font(.paneFont(15, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.gradient))
                    .shadow(color: tint.opacity(0.3), radius: 4, y: 2)
                Spacer(minLength: 0)
                Text(point.fact)
                    .font(.paneMonoFont(10.5, .semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(Capsule().fill(tint.opacity(0.12)))
                    .accessibilityHidden(true)
            }
            Text(point.title).font(.paneFont(13, .semibold)).padding(.top, 12)
            Text(point.line)
                .font(.paneFont(12))
                .foregroundStyle(.secondary)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            shape.fill(Palette.card)
                // A wash of the card's colour that is gone by the middle.
                .overlay(shape.fill(LinearGradient(colors: [tint.opacity(0.09), tint.opacity(0)], startPoint: .top, endPoint: .center)))
                .shadow(color: .black.opacity(pointerIsOver ? 0.09 : 0.04), radius: pointerIsOver ? 8 : 2, y: pointerIsOver ? 3 : 1))
        .overlay(shape.strokeBorder(pointerIsOver ? AnyShapeStyle(tint.opacity(0.35)) : AnyShapeStyle(Palette.edge)))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: pointerIsOver)
        .onHover { pointerIsOver = $0 }
        .accessibilityElement(children: .combine)
    }
}

/// What the recorder does, drawn: a row of frames that gains one each second, the newest in
/// the recording's red, and the clock a recording shows. A frame springs to its size as it
/// is saved and the dot by the clock sends out a ring: one beat a second.
private struct SecondsStrip: View {
    let seconds: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let frames = 24
    static let still = 9

    private struct Ring {
        var scale = 1.0
        var opacity = 0.0
    }

    var body: some View {
        // The row fills, then starts again; the clock keeps counting.
        let filled = (seconds - 1) % Self.frames + 1
        return VStack(spacing: 9) {
            HStack(spacing: 4) {
                ForEach(0..<Self.frames, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(index + 1 == filled ? Color.red : index < filled ? Color.primary.opacity(0.28) : Palette.well)
                        .frame(width: 19, height: 13)
                        .scaleEffect(index < filled ? 1 : 0.72)
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.5), value: filled)
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 7, height: 7)
                    .background(
                        Circle().stroke(Color.red, lineWidth: 1)
                            .keyframeAnimator(initialValue: Ring(), trigger: seconds) { ring, value in
                                ring.scaleEffect(value.scale).opacity(value.opacity)
                            } keyframes: { _ in
                                KeyframeTrack(\.scale) {
                                    MoveKeyframe(1)
                                    CubicKeyframe(3, duration: 0.7)
                                }
                                KeyframeTrack(\.opacity) {
                                    MoveKeyframe(0.6)
                                    CubicKeyframe(0, duration: 0.7)
                                }
                            })
                Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                    .font(.paneMonoFont(12, .medium))
                    .contentTransition(.numericText())
                Text("·").foregroundStyle(.tertiary)
                Text(seconds == 1 ? "1 frame" : "\(seconds) frames")
                    .font(.paneMonoFont(12))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: seconds)
        }
        .accessibilityElement()
        .accessibilityLabel("One frame is saved every second")
    }
}

// MARK: Permissions

private struct PermissionsPage: View {
    let state: OnboardingState
    let actions: OnboardingActions

    var body: some View {
        VStack(spacing: 0) {
            PageHeading(title: Onboarding.permissionsTitle, line: Onboarding.permissionsLine).staged(0)
            VStack(spacing: 12) {
                PermissionCard(
                    symbol: "rectangle.inset.filled.badge.record", tint: .red, title: Onboarding.screenTitle,
                    tag: Onboarding.screenTag, isRequired: true, line: Onboarding.screenLine,
                    isAllowed: state.screen == .granted
                ) { screenControls }
                .staged(1)
                PermissionCard(
                    symbol: "bell.badge.fill", tint: .orange, title: Onboarding.notificationsTitle,
                    tag: Onboarding.notificationsTag, isRequired: false, line: Onboarding.notificationsLine,
                    isAllowed: state.notifications == .allowed
                ) { notificationControls }
                .staged(2)
            }
            .padding(.top, 26)
            VStack(spacing: 4) {
                Label(Onboarding.nothingElse, systemImage: "checkmark.shield")
                if state.screen != .granted { Text(Onboarding.later) }
            }
            .font(.paneFont(11.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 18)
            .staged(3)
        }
    }

    @ViewBuilder private var screenControls: some View {
        switch state.screen {
        case .granted:
            EmptyView()
        case .notAsked:
            Button(Onboarding.allowTitle) { actions.askForScreen() }.buttonStyle(.control(.prominent))
        case .waiting:
            note(Onboarding.waitingLine)
            HStack(spacing: 8) {
                Button(Onboarding.settingsTitle) { actions.askForScreen() }.buttonStyle(.control(.prominent))
                if state.canReopen { Button(Onboarding.reopenTitle) { actions.reopen() }.buttonStyle(.control()) }
            }
        case .reopen:
            note(Onboarding.reopenLine)
            if state.canReopen { Button(Onboarding.reopenTitle) { actions.reopen() }.buttonStyle(.control(.prominent)) }
        }
    }

    @ViewBuilder private var notificationControls: some View {
        switch state.notifications {
        case .allowed:
            EmptyView()
        case .notAsked:
            Button(Onboarding.allowTitle) { actions.askForNotifications() }.buttonStyle(.control(.prominent))
        case .denied:
            note(Onboarding.deniedLine)
            Button(Onboarding.settingsTitle) { actions.openNotificationSettings() }.buttonStyle(.control())
        case .unavailable:
            note(Onboarding.unavailableLine)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.paneFont(11.5, .medium))
            .foregroundStyle(Palette.warningText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One permission: what it is, whether macOS needs it for the app to work, why, and what is
/// left to do about it.
private struct PermissionCard<Controls: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let tag: String
    let isRequired: Bool
    let line: String
    let isAllowed: Bool
    @ViewBuilder let controls: Controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(0.14))
                .frame(width: 40, height: 40)
                .overlay(Image(systemName: symbol).font(.paneFont(17, .medium)).foregroundStyle(tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(title).font(.paneFont(14, .semibold))
                    Text(tag)
                        .font(.paneFont(10.5, .medium))
                        .foregroundStyle(isRequired ? Color.primary.opacity(0.8) : .secondary)
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(Palette.well))
                    Spacer(minLength: 8)
                    if isAllowed {
                        // The moment a permission is given: the tick springs in.
                        Label(Onboarding.allowedTitle, systemImage: "checkmark.circle.fill")
                            .font(.paneFont(12, .medium))
                            .foregroundStyle(.green)
                            .transition(.scale(scale: 0.4, anchor: .trailing).combined(with: .opacity))
                    }
                }
                .frame(minHeight: 20)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.45), value: isAllowed)
                Text(line)
                    .font(.paneFont(12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                controls
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge))
    }
}

// MARK: Setup

private struct SetupPage: View {
    let settings: MenuSettings
    let actions: OnboardingActions

    var body: some View {
        VStack(spacing: 0) {
            PageHeading(title: Onboarding.setupTitle, line: Onboarding.setupLead).staged(0)
            VStack(alignment: .leading, spacing: 10) {
                caption(MenuSettings.appearanceTitle)
                HStack(spacing: 14) {
                    ForEach(AppearanceChoice.allCases, id: \.self) { choice in
                        AppearanceTile(choice: choice, isOn: choice == settings.appearance) { actions.setAppearance(choice) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(MenuSettings.appearanceTitle)
            }
            .padding(.top, 22)
            .staged(1)
            VStack(alignment: .leading, spacing: 10) {
                caption(Onboarding.whereTitle)
                VStack(spacing: 0) {
                    row(
                        symbol: "menubar.rectangle", title: Presence.menuBarTitle, line: Onboarding.menuBarLine,
                        isOn: settings.presence.showsInMenuBar, isLocked: settings.presence.menuBarIsLocked,
                        set: actions.setShowsInMenuBar)
                    Rectangle().fill(Palette.line).frame(height: 1).padding(.leading, 50)
                    row(
                        symbol: "dock.rectangle", title: Presence.dockTitle, line: Onboarding.dockLine,
                        isOn: settings.presence.showsInDock, isLocked: settings.presence.dockIsLocked,
                        set: actions.setShowsInDock)
                    if settings.loginItem != .unavailable {
                        Rectangle().fill(Palette.line).frame(height: 1).padding(.leading, 50)
                        row(
                            symbol: "power", title: MenuSettings.loginTitle, line: nil,
                            isOn: settings.loginItem != .off, isLocked: false, set: actions.setOpensAtLogin)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.edge))
                if settings.presence.hasLockedOne {
                    Text(Presence.lastOneNote).font(.paneFont(11.5)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 22)
            .staged(2)
            Spacer(minLength: 8)
            Text(Onboarding.setupLine)
                .font(.paneFont(11.5))
                .foregroundStyle(.secondary)
                .padding(.bottom, 14)
                .staged(3)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.paneFont(12, .semibold)).foregroundStyle(.secondary)
    }

    private func row(
        symbol: String, title: String, line: String?, isOn: Bool, isLocked: Bool, set: @escaping @MainActor (Bool) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.paneFont(15, .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.paneFont(13, .medium))
                if let line { Text(line).font(.paneFont(11.5)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: Binding(get: { isOn }, set: { set($0) }))
                .toggleStyle(.paneSwitch)
                .disabled(isLocked)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: line == nil ? 42 : 52)
    }
}

/// One appearance as a small drawing of the window, ringed when chosen. Auto is the light
/// window and the dark one, cut corner to corner.
private struct AppearanceTile: View {
    let choice: AppearanceChoice
    let isOn: Bool
    let choose: @MainActor () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                drawing
                    .frame(height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.edge))
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(isOn ? Color.accentColor : Color.clear, lineWidth: 2.5)
                            .animation(.easeOut(duration: 0.16), value: isOn))
                Text(choice.title)
                    .font(.paneFont(12.5, isOn ? .semibold : .medium))
                    .foregroundStyle(isOn ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(choice.title)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private var drawing: some View {
        switch choice {
        case .light: MiniWindow(isDark: false)
        case .dark: MiniWindow(isDark: true)
        case .system: MiniWindow(isDark: false).overlay(MiniWindow(isDark: true).clipShape(LowerCorner()))
        }
    }
}

/// The half of a rectangle under the line from its bottom-left corner to its top-right.
private struct LowerCorner: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The workspace in a few rectangles, in fixed colours: it shows an appearance, so it does
/// not follow the window's.
private struct MiniWindow: View {
    let isDark: Bool

    var body: some View {
        let canvas = isDark ? Color(white: 0.12) : Color.white
        let chrome = isDark ? Color(white: 0.2) : Color(red: 0.93, green: 0.935, blue: 0.95)
        let card = isDark ? Color(white: 0.26) : Color(red: 0.86, green: 0.87, blue: 0.9)
        let ink = isDark ? Color(white: 0.5) : Color(white: 0.68)
        GeometryReader { proxy in
            let side = proxy.size.width * 0.26
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { _ in Circle().fill(ink.opacity(0.7)).frame(width: 4, height: 4) }
                    }
                    .padding(.bottom, 4)
                    ForEach(0..<4, id: \.self) { index in
                        Capsule().fill(index == 0 ? Color.accentColor.opacity(0.85) : ink.opacity(0.6))
                            .frame(width: side * (index == 2 ? 0.5 : 0.68), height: 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(7)
                .frame(width: side, alignment: .leading)
                .frame(maxHeight: .infinity)
                .background(chrome)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(.red).frame(width: 6, height: 6)
                        Capsule().fill(ink.opacity(0.6)).frame(width: 34, height: 4)
                    }
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 6) {
                            ForEach(0..<3, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(card)
                            }
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(canvas)
            }
        }
        .accessibilityHidden(true)
    }
}
