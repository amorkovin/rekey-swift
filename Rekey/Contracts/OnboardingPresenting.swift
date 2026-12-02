import Foundation

/// The first-run wizard. Implemented in `UI/Onboarding`. Spec 03 §6, spec 02 §6.5.
///
/// A single fixed-size window (720×520) with three steps: welcome, connect a provider, Accessibility.
/// Finishing sets `onboardingDone`. Closing the window early also sets it when the active provider
/// already has a key, or when a key check running at that moment saves one; otherwise the wizard
/// reappears on the next launch.
@MainActor
protocol OnboardingPresenting: AnyObject {
    /// Shows the window from step 1 (or brings the existing one forward) and activates Rekey.
    func show()
}
