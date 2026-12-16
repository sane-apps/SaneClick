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

    static func restartFinder() async {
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
            let accepted = finder?.terminate() ?? true
            var reopened = false
            if accepted {
                reopened = await reopenAfterExit(
                    exited: { finder?.isTerminated ?? true },
                    reopen: {
                        let workspace = NSWorkspace.shared
                        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder") else { return false }
                        do {
                            _ = try await workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                            return true
                        } catch {
                            return false
                        }
                    }
                )
            }
            if !reopened {
                let help = NSAlert()
                help.messageText = "Finder didn’t restart"
                help.informativeText = "Hold Option and right-click Finder in the Dock, then choose Relaunch."
                help.runModal()
            }
        #endif
    }

    static func reopenAfterExit(
        attempts: Int = 50,
        exited: () -> Bool,
        reopen: () async -> Bool
    ) async -> Bool {
        for _ in 0 ..< attempts {
            if exited() { return await reopen() }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
