import AppKit

/// Knows whether an action editor holds changes that Quit would throw away.
@MainActor
final class UnsavedActionEdits {
    static let shared = UnsavedActionEdits()

    private var editors = Set<UUID>()

    var hasUnsavedChanges: Bool { !editors.isEmpty }

    func update(_ editor: UUID, hasChanges: Bool) {
        if hasChanges {
            editors.insert(editor)
        } else {
            editors.remove(editor)
        }
    }

    /// Quit goes ahead unless there are unsaved changes and the customer chooses to keep editing.
    func terminateReply(confirmQuit: @MainActor () -> Bool = { UnsavedActionEdits.askToQuit() }) -> NSApplication.TerminateReply {
        !hasUnsavedChanges || confirmQuit() ? .terminateNow : .terminateCancel
    }

    private static func askToQuit() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Quit without saving this action?"
        alert.informativeText = "The changes in the action editor have not been saved."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Quit Without Saving")
        return alert.runModal() == .alertSecondButtonReturn
    }
}
