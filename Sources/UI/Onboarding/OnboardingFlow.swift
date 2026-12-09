import Foundation

/// The onboarding screens, in order. One thing per screen.
///
/// Raw values are persisted (`OnboardingLaunch.resumeStepDefaultsKey`), so
/// they never change. 4 was a Shortcuts screen, since removed: the default
/// shortcut stays and Settings changes it.
enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome = 0
    /// "Which languages do you speak?", only for some users: see
    /// `OnboardingSpeechSetup.asksLanguages`.
    case languages = 1
    case microphone = 2
    case accessibility = 3
    case tryIt = 5
    case ready = 6

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .languages: return "Languages"
        case .microphone: return "Microphone"
        case .accessibility: return "Accessibility"
        case .tryIt: return "Try it"
        case .ready: return "Ready"
        }
    }

    /// The SF Symbol shown large at the top of the screen.
    var symbol: String {
        switch self {
        case .welcome: return "waveform"
        case .languages: return "character.bubble"
        case .microphone: return "mic.fill"
        case .accessibility: return "accessibility"
        case .tryIt: return "text.cursor"
        case .ready: return "flag.checkered"
        }
    }

    /// The permission the screen asks for, if any.
    var permission: GuidedPermission? {
        switch self {
        case .microphone: return .microphone
        case .accessibility: return .accessibility
        default: return nil
        }
    }

    var isFirst: Bool { self == Self.allCases.first }
    var isLast: Bool { self == Self.allCases.last }
}

/// The steps one run of onboarding shows, in order. Most users skip the
/// language step.
struct OnboardingPlan: Equatable {
    let steps: [OnboardingStep]

    init(asksLanguages: Bool) {
        steps = OnboardingStep.allCases.filter { $0 != .languages || asksLanguages }
    }

    /// Without the language step.
    static let standard = OnboardingPlan(asksLanguages: false)

    var asksLanguages: Bool { steps.contains(.languages) }

    /// Position in the plan; a step the plan leaves out sits where it would
    /// have been, so navigating from it still goes the right way.
    private func position(of step: OnboardingStep) -> Double {
        if let index = steps.firstIndex(of: step) { return Double(index) }
        let before = steps.filter { $0.rawValue < step.rawValue }.count
        return Double(before) - 0.5
    }

    func next(after step: OnboardingStep) -> OnboardingStep? {
        let here = position(of: step)
        return steps.first { position(of: $0) > here }
    }

    func previous(before step: OnboardingStep) -> OnboardingStep? {
        let here = position(of: step)
        return steps.last { position(of: $0) < here }
    }

    /// Fraction for the progress bar: the welcome screen shows a sliver,
    /// the last screen a full bar.
    func progress(of step: OnboardingStep) -> Double {
        guard steps.count > 1 else { return 1 }
        return min(max((position(of: step) + 1) / Double(steps.count), 0), 1)
    }

    /// "Step 2 of 6" for VoiceOver.
    func number(of step: OnboardingStep) -> Int {
        Int(position(of: step).rounded(.up)) + 1
    }

    /// Whether `step` comes after `other` in this plan.
    func isAfter(_ step: OnboardingStep, _ other: OnboardingStep) -> Bool {
        position(of: step) > position(of: other)
    }
}

/// Step sequencing, kept free of SwiftUI so it can be unit tested.
enum OnboardingFlow {
    static func next(after step: OnboardingStep, in plan: OnboardingPlan = .standard) -> OnboardingStep? {
        plan.next(after: step)
    }

    static func previous(before step: OnboardingStep, in plan: OnboardingPlan = .standard) -> OnboardingStep? {
        plan.previous(before: step)
    }

    /// Fraction for the progress bar: the welcome screen shows a sliver,
    /// the last screen a full bar.
    static func progress(of step: OnboardingStep, in plan: OnboardingPlan = .standard) -> Double {
        plan.progress(of: step)
    }

    /// Where a fresh grant moves the window: only off the step that asked
    /// for that permission, never from somewhere else.
    static func stepAfterGrant(
        of permission: GuidedPermission,
        showing step: OnboardingStep,
        in plan: OnboardingPlan = .standard
    ) -> OnboardingStep? {
        guard step.permission == permission else { return nil }
        return next(after: step, in: plan)
    }

    /// The first step whose permission is still missing, for the "fix it"
    /// links on later screens.
    static func firstMissingPermissionStep(microphone: Bool, accessibility: Bool) -> OnboardingStep? {
        if !microphone { return .microphone }
        if !accessibility { return .accessibility }
        return nil
    }

    /// Where "Start Using Whispur" lands: the Dictation page and its Next
    /// steps when setup is complete, Get started when something is left.
    static func settingsTabAfterSetup(allSet: Bool) -> SettingsTab {
        allSet ? .dictation : .getStarted
    }

    /// Where onboarding picks up after "Restart Whispur": past the
    /// accessibility step it restarted for, or the later step it was on.
    static func resumeStep(afterRestartFrom step: OnboardingStep) -> OnboardingStep {
        let pastAccessibility = next(after: .accessibility, in: .standard) ?? .accessibility
        return step.rawValue > pastAccessibility.rawValue ? step : pastAccessibility
    }
}

/// Whether onboarding opens at launch, and on which step. Pure, so the
/// first-run, resume-after-restart and replay cases are unit tested.
enum OnboardingLaunch {
    /// The step to resume on after a restart Whispur asked for. Read and
    /// cleared at the next launch.
    static let resumeStepDefaultsKey = "whispur.onboarding.resumeStep"
    /// `open -a Whispur --args --reset-onboarding` runs setup again from the
    /// welcome screen; settings and permissions stay as they are.
    static let replayArgument = "--reset-onboarding"
    /// The removed Shortcuts screen's raw value. A resume stored by an
    /// older build lands on the screen that followed it.
    static let retiredShortcutsRawValue = 4

    static func isReplayRequested(arguments: [String]) -> Bool {
        arguments.contains(replayArgument)
    }

    static func initialStep(onboardingCompleted: Bool, resumeStepRaw: Int?, replayRequested: Bool) -> OnboardingStep? {
        if replayRequested { return .welcome }
        if resumeStepRaw == retiredShortcutsRawValue { return .tryIt }
        if let resumeStepRaw, let step = OnboardingStep(rawValue: resumeStepRaw) { return step }
        return onboardingCompleted ? nil : .welcome
    }
}

/// What stops the "Try it" step from working, in the order to fix it.
enum TryItBlocker: Equatable {
    case microphone
    case accessibility
    /// Accessibility is granted but only takes effect after a restart.
    case restart
    /// Accessibility is granted and the shortcut is still being hooked up.
    case finishing
    /// Apple's speech recognition fills in for Parakeet while its model
    /// downloads, and isn't allowed yet. Asked here rather than mid-way
    /// through the first dictation.
    case speechRecognition
    case shortcut
    case speechProvider

    /// The onboarding step that fixes it, nil when Settings does (or, while
    /// finishing, nothing but a moment's wait).
    var step: OnboardingStep? {
        switch self {
        case .microphone: return .microphone
        case .accessibility: return .accessibility
        case .restart, .finishing, .speechRecognition, .shortcut, .speechProvider: return nil
        }
    }

    /// The Settings page that fixes it, when one does.
    var settingsTab: SettingsTab? {
        switch self {
        case .shortcut: return .dictation
        case .speechProvider: return .providers
        case .microphone, .accessibility, .restart, .finishing, .speechRecognition: return nil
        }
    }

    static func first(
        microphone: Bool,
        accessibility: Bool,
        needsRestart: Bool = false,
        finishing: Bool = false,
        needsSpeechRecognition: Bool = false,
        hasShortcut: Bool,
        speechConfigured: Bool
    ) -> TryItBlocker? {
        if !microphone { return .microphone }
        if !accessibility { return .accessibility }
        if needsRestart { return .restart }
        if finishing { return .finishing }
        if needsSpeechRecognition { return .speechRecognition }
        if !hasShortcut { return .shortcut }
        if !speechConfigured { return .speechProvider }
        return nil
    }
}

/// What the Ready screen says. "You're all set" only once the shortcut is
/// really listening: the tap is in (`.on`, not just granted) and it has
/// heard a key, or Try it already proved it end to end.
enum OnboardingReadiness: Equatable {
    case missingPermission(OnboardingStep)
    case needsRestart
    /// Granted; the tap isn't in yet.
    case finishing
    case speechProvider
    /// Everything reports fine, but the shortcut has never reached Whispur.
    case untested
    case allSet

    static func resolve(
        microphone: Bool,
        accessibility: AccessibilityStatus,
        speechConfigured: Bool,
        shortcutHeard: Bool
    ) -> OnboardingReadiness {
        if let missing = OnboardingFlow.firstMissingPermissionStep(microphone: microphone, accessibility: accessibility.isGranted) {
            return .missingPermission(missing)
        }
        switch accessibility {
        case .needsRestart: return .needsRestart
        case .finishing: return .finishing
        case .off, .on: break
        }
        if !speechConfigured { return .speechProvider }
        return shortcutHeard ? .allSet : .untested
    }
}
