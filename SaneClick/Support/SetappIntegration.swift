import Foundation

#if SETAPP
    import Setapp
#endif

/// The Setapp build's hooks into the Setapp framework. Every body is empty unless the
/// target compiles with the SETAPP flag (the SaneClickSetapp target only), so the direct
/// and App Store builds behave exactly as before.
@MainActor
enum SetappIntegration {
    #if SETAPP
        private static var releaseNotesChecked = false
    #endif

    /// Lets Setapp show this version's release notes, once per launch, after an update.
    static func showReleaseNotesIfNeeded() {
        #if SETAPP
            guard !releaseNotesChecked else { return }
            releaseNotesChecked = true
            SetappManager.shared.showReleaseNotesWindowIfNeeded()
        #endif
    }

    /// The person opened SaneClick's main window, the place where actions are chosen.
    static func mainWindowOpened() {
        #if SETAPP
            SetappManager.shared.reportUsageEvent(.userInteraction)
            showReleaseNotesIfNeeded()
        #endif
    }

    /// The person ran a SaneClick action from Finder's right-click menu: the core use of the app.
    static func finderActionRequested() {
        #if SETAPP
            SetappManager.shared.reportUsageEvent(.userInteraction)
        #endif
    }

    /// The person opened SaneClick's menu bar or Dock menu.
    static func appMenuOpened() {
        #if SETAPP
            SetappManager.shared.reportUsageEvent(.userInteraction)
        #endif
    }
}
