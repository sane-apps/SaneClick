import AppKit
import Foundation
@testable import SaneClick
import Testing

@MainActor
struct SettingsMenuRegressionTests {
    @Test("Command-comma belongs to exactly one Settings menu item")
    func commandCommaHasSingleSettingsOwner() throws {
        let mainMenu = try #require(NSApplication.shared.mainMenu)
        let items = mainMenu.items.flatMap { $0.submenu?.items ?? [] }
        let commandCommaItems = items.filter {
            $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == [.command]
        }

        #expect(commandCommaItems.count == 1)
    }
}
