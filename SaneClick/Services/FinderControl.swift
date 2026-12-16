import AppKit

@MainActor
enum FinderControl {
    static var repairLabel: String {
        #if APP_STORE
            "How to Relaunch"
        #else
            SaneClickSettingsCopy.restartFinderButtonTitle
        #endif
    }

    static func manageExtension() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
            NSWorkspace.shared.open(url)
        }
    }

    static func restartFinder() {
        let alert = NSAlert()
        alert.messageText = "Relaunch Finder?"
        let warning = "Finish any file transfers first. Finder windows may close briefly."
        #if APP_STORE
            alert.informativeText = warning + " Hold Option and right-click Finder in the Dock, then choose Relaunch. Return here to check again."
            alert.addButton(withTitle: "Got It")
            alert.runModal()
        #else
            alert.informativeText = warning
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Restart Finder")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            // Ask just the user's Finder to quit normally, never force quit.
            let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
            if finder?.terminate() != true {
                let help = NSAlert()
                help.messageText = "Finder didn’t restart"
                help.informativeText = "Hold Option and right-click Finder in the Dock, then choose Relaunch."
                help.runModal()
            }
        #endif
    }
}
