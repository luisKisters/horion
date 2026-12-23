import Foundation
import Observation
import HorionKit

/// First launch: sign in with Google, then one "You're set" card. `AppModel.onboarding` says which of the two shows, from what is
/// true now (is there an account?), so there is no "done" flag that could be wrong.
@MainActor @Observable
final class Onboarding {
    /// A sign-in was started here: the ready card follows it.
    var welcomes = false
    /// Google was chosen on the screen that asks for the calendars of this Mac. Their setting stays as it is.
    var prefersGoogle = false
    /// The Google accounts macOS knows (`lookForAccounts`: looking asks for the Calendar permission).
    var found: [String] = []
    /// Why nothing was found and what to do now.
    var note: String?
    var looking = false
    /// The found account the arrow keys are on. Nil: the main button.
    var index: Int?
    var opensAtLogin = true
}

enum OnboardingStep: Equatable { case signIn, ready }

extension AppModel {

    /// Nil: the calendar shows. Runs on demo data have no onboarding, unless they ask for it (`--onboarding`).
    var onboarding: OnboardingStep? {
        guard composite != nil, !options.demo || options.onboarding else { return nil }
        // with the calendars of this Mac on, a missing permission is `AccessEmptyState`'s business
        if services.google.accounts.isEmpty { return usesMacCalendars && !services.onboarding.prefersGoogle ? nil : .signIn }
        return services.onboarding.welcomes ? .ready : nil
    }

    func onboardingSignIn(as address: String? = nil) {
        services.onboarding.welcomes = true
        services.google.connect(loginHint: address)
    }

    /// Horion may not see the calendars of this Mac: Google is the other way in.
    func continueWithGoogle() {
        services.onboarding.prefersGoogle = true
        onboardingSignIn()
    }

    /// "Look for accounts on this Mac": macOS asks for the Calendar permission once. Only the addresses are read.
    func lookForAccounts() {
        let o = services.onboarding
        guard let base = composite?.base, !o.looking else { return }
        o.looking = true; o.note = nil
        Task {
            if base.authorization == .notDetermined { await base.requestAccess() }
            o.looking = false
            guard base.authorization == .authorized else {
                o.note = "Horion may not look into Calendar on this Mac. You can still continue with Google."
                return
            }
            o.found = CalendarSources.googleAddresses(base.accounts)
            if o.found.isEmpty { o.note = "There is no Google account on this Mac. Continue with Google and sign in there." }
        }
    }

    func finishOnboarding() {
        if !options.demo { LoginItem.set(services.onboarding.opensAtLogin) }
        services.onboarding.welcomes = false; services.onboarding.prefersGoogle = false
    }

    /// Every key while onboarding shows. True: used, or kept from the calendar underneath. ⌘ keys go to the menus, Tab and Space
    /// to the focused control.
    func onboardingKey(_ k: KeyInput) -> Bool {
        let o = services.onboarding, g = services.google
        guard let step = onboarding, !k.command else { return false }
        switch k.keyCode {
        case ShortcutResolver.keyTab, 49: return false
        case ShortcutResolver.keyReturn, ShortcutResolver.keyEnter:
            if step == .ready { finishOnboarding() } else if g.config.clientID == nil { setMacCalendars(true) }
            else if !g.connecting { onboardingSignIn(as: o.index.map { o.found[$0] }) }
        case ShortcutResolver.keyEscape:
            if step == .ready { finishOnboarding() } else if g.connecting { g.cancelConnect() }
        case ShortcutResolver.keyDown, ShortcutResolver.keyUp:
            // the found accounts stand above the main button
            let n = o.found.count
            guard step == .signIn, !g.connecting, n > 0 else { break }
            let next = (o.index ?? n) + (k.keyCode == ShortcutResolver.keyDown ? 1 : -1)
            o.index = next >= n ? nil : max(0, next)
        default: break
        }
        return true
    }
}
