import Foundation
import Testing
@testable import OneHertzUI

/// The first-run window: when it opens, what it says about each permission, and that it
/// only writes its own keys.
@MainActor
@Suite struct OnboardingTests {
    private func scratchDefaults() -> UserDefaults {
        UserDefaults(suiteName: "onboarding-tests-\(UUID().uuidString)")!
    }

    private func model(_ defaults: UserDefaults, screen: Bool = false) -> RecorderModel {
        let model = RecorderModel(root: URL(fileURLWithPath: "/made-up/library"), defaults: defaults, alerts: NoAlerts())
        model.screenProbe = { screen }
        model.screenRequest = {}
        return model
    }

    @Test func itOpensForANewPersonAndNotForOneAlreadyRecording() {
        #expect(Onboarding.isNeeded(done: false, hasScreenAccess: false, hasRecordings: false))
        #expect(Onboarding.isNeeded(done: false, hasScreenAccess: true, hasRecordings: false))
        #expect(Onboarding.isNeeded(done: false, hasScreenAccess: false, hasRecordings: true))
        #expect(!Onboarding.isNeeded(done: false, hasScreenAccess: true, hasRecordings: true))
        #expect(!Onboarding.isNeeded(done: true, hasScreenAccess: false, hasRecordings: false))
        #expect(Onboarding.isNeeded(done: true, hasScreenAccess: true, hasRecordings: true, environment: [Onboarding.environmentKey: "1"]))
    }

    @Test func screenAccessIsWhatMacOSSaidAtLaunchAndSaysNow() {
        #expect(ScreenAccess.resolve(atLaunch: false, now: false, asked: false) == .notAsked)
        #expect(ScreenAccess.resolve(atLaunch: false, now: false, asked: true) == .waiting)
        // Allowed while the app runs: macOS applies it to the next launch.
        #expect(ScreenAccess.resolve(atLaunch: false, now: true, asked: true) == .reopen)
        #expect(ScreenAccess.resolve(atLaunch: true, now: true, asked: false) == .granted)
    }

    @Test func askingOnceThenSystemSettings() {
        let defaults = scratchDefaults()
        let model = model(defaults)
        var asked = 0
        model.screenRequest = { asked += 1 }
        #expect(model.needsOnboarding(environment: [:]))
        model.checkAccess()
        #expect(model.screenAccess == .notAsked)
        model.askForScreenAccess()
        #expect(asked == 1)
        #expect(model.screenAccess == .waiting)
        // A relaunch without the grant still knows macOS has been asked.
        let again = self.model(defaults)
        again.checkAccess()
        #expect(again.screenAccess == .waiting)
        // With it, the page says allowed.
        let allowed = self.model(defaults, screen: true)
        allowed.checkAccess()
        #expect(allowed.screenAccess == .granted)
    }

    @Test func theStepIsKeptAcrossAReopenAndFinishingEndsIt() {
        let defaults = scratchDefaults()
        let first = model(defaults)
        first.setOnboardingStep(.permissions)
        let second = model(defaults)
        #expect(second.onboardingStep == .permissions)
        var finished = 0
        second.onOnboardingFinished = { finished += 1 }
        second.finishOnboarding()
        #expect(finished == 1)
        let third = model(defaults)
        #expect(third.onboardingStep == .welcome)
        #expect(!third.needsOnboarding(environment: [:]))
        #expect(third.needsOnboarding(environment: [Onboarding.environmentKey: "1"]))
    }

    @Test func thePagesSayWhatEachPermissionIsFor() {
        let settings = MenuSettings()
        let fresh = Onboarding.labels(OnboardingState(step: .permissions), settings: settings)
        #expect(fresh.contains { $0.hasPrefix("permission: Screen Recording [Required]") })
        #expect(fresh.contains { $0.hasPrefix("permission: Notifications [Recommended]") })
        #expect(fresh.filter { $0 == "  button: Allow…" }.count == 2)
        #expect(fresh.contains("text: \(Onboarding.later)"))
        let waiting = Onboarding.labels(OnboardingState(step: .permissions, screen: .waiting, notifications: .denied), settings: settings)
        #expect(waiting.contains("  button: Open System Settings; button: Quit & Reopen"))
        let noBundle = Onboarding.labels(OnboardingState(step: .permissions, screen: .waiting, canReopen: false), settings: settings)
        #expect(!noBundle.contains { $0.contains("Quit & Reopen") })
        let allowed = Onboarding.labels(OnboardingState(step: .permissions, screen: .granted, notifications: .allowed), settings: settings)
        #expect(allowed.filter { $0 == "  status: Allowed" }.count == 2)
        #expect(!allowed.contains("text: \(Onboarding.later)"))
        // Continue is never held back: a person can allow things later.
        for step in OnboardingStep.allCases {
            #expect(Onboarding.labels(OnboardingState(step: step), settings: settings).last == "button: \(step.continueTitle) (Return)")
        }
    }

    @Test func theLastPageHasAppearanceAndWhereTheAppShows() {
        let labels = Onboarding.labels(
            OnboardingState(step: .setup), settings: MenuSettings(loginItem: .off, appearance: .dark))
        #expect(labels.contains("Appearance: Auto Light [Dark]"))
        #expect(labels.contains { $0.hasPrefix("[x] Show in menu bar (locked)") })
        #expect(labels.contains { $0.hasPrefix("[ ] Show in Dock") })
        #expect(labels.contains("[ ] Open at Login"))
        #expect(labels.contains("text: \(Presence.lastOneNote)"))
        #expect(labels.last == "button: Open OneHertz (Return)")
        #expect(labels.contains("text: \(Onboarding.setupLead)"))
    }

    @Test func aPageChangeMovesNothingWithReduceMotion() {
        #expect(Motion.page(reduceMotion: true, order: 3) == nil)
        #expect(Motion.page(reduceMotion: false, order: 3) != nil)
        #expect(Motion.page(reduceMotion: true, order: 3, leaving: true) == nil)
        // Pages are placed by their order: earlier ones to the left of the one shown.
        #expect(OnboardingStep.allCases.map(\.index) == [0, 1, 2])
    }
}
