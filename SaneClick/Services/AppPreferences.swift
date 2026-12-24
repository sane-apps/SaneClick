import Foundation
import SaneUI

struct AppVisibilityState: Equatable {
    let showMenuBarIcon: Bool
    let showDockIcon: Bool
}

enum ActionCatalog {
    /// The built-in action this saved action is a copy of, including copies of earlier versions.
    static func libraryScript(for script: Script) -> ScriptLibrary.LibraryScript? {
        ScriptLibrary.allScripts.first { isLibraryRecord(script, matching: $0) }
    }

    static func libraryScripts(in category: ScriptLibrary.ScriptCategory, from scripts: [Script]) -> [Script] {
        let categoryScripts = ScriptLibrary.availableScripts(for: category)
        return uniqueScriptsByName(
            scripts.filter { script in
                categoryScripts.contains { isLibraryRecord(script, matching: $0) }
            }
        )
    }

    static func customScripts(from scripts: [Script]) -> [Script] {
        scripts
            .filter { libraryScript(for: $0) == nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func isAvailableInBasic(_ script: Script) -> Bool {
        libraryScript(for: script)?.category == .universal
    }

    static func isLibraryRecord(_ script: Script, matching libraryScript: ScriptLibrary.LibraryScript) -> Bool {
        if script.name == libraryScript.name,
           script.type == libraryScript.type,
           script.content == libraryScript.content {
            return true
        }
        return LegacyLibraryCopies.matches(script, libraryScript)
    }

    private static func uniqueScriptsByName(_ scripts: [Script]) -> [Script] {
        var byName: [String: Script] = [:]
        var orderedNames: [String] = []

        for script in scripts {
            let key = script.name.lowercased()
            if byName[key] == nil {
                orderedNames.append(key)
                byName[key] = script
            } else if script.isEnabled == true, byName[key]?.isEnabled == false {
                byName[key] = script
            }
        }

        return orderedNames.compactMap { byName[$0] }
    }
}

enum AppPreferences {
    static var defaults: UserDefaults { SaneClickTestSession.current?.app ?? .standard }

    static let showMenuBarIconKey = "showMenuBarIcon"
    static let showDockIconKey = "showDockIcon"
    static let showActionNotificationsKey = "showActionNotifications"
    static let defaultShowDockIcon = SaneBackgroundAppDefaults.showDockIcon

    static func registerDefaults() {
        AppPreferences.defaults.register(defaults: [showMenuBarIconKey: true, showDockIconKey: defaultShowDockIcon, showActionNotificationsKey: true])
        SaneClickSharedDefaults.registerDefaults()
    }

    static var showMenuBarIcon: Bool {
        AppPreferences.defaults.object(forKey: showMenuBarIconKey) as? Bool ?? true
    }

    static var showDockIcon: Bool {
        AppPreferences.defaults.object(forKey: showDockIconKey) as? Bool ?? defaultShowDockIcon
    }

    static func visibilityState(settingMenuBarIcon newValue: Bool, currentDockIcon: Bool) -> AppVisibilityState {
        AppVisibilityState(
            showMenuBarIcon: newValue,
            showDockIcon: newValue ? currentDockIcon : true
        )
    }

    static func visibilityState(settingDockIcon newValue: Bool, currentMenuBarIcon: Bool) -> AppVisibilityState {
        AppVisibilityState(
            showMenuBarIcon: newValue ? currentMenuBarIcon : true,
            showDockIcon: newValue
        )
    }

    @discardableResult
    static func setMenuBarIconVisible(_ newValue: Bool) -> AppVisibilityState {
        let state = visibilityState(settingMenuBarIcon: newValue, currentDockIcon: showDockIcon)
        persistVisibility(state)
        return state
    }

    @discardableResult
    static func setDockIconVisible(_ newValue: Bool) -> AppVisibilityState {
        let state = visibilityState(settingDockIcon: newValue, currentMenuBarIcon: showMenuBarIcon)
        persistVisibility(state)
        return state
    }

    @discardableResult
    static func repairHiddenEntryPoints() -> AppVisibilityState {
        let state = AppVisibilityState(
            showMenuBarIcon: showMenuBarIcon || !showDockIcon,
            showDockIcon: showDockIcon
        )
        persistVisibility(state)
        return state
    }

    private static func persistVisibility(_ state: AppVisibilityState) {
        AppPreferences.defaults.set(state.showMenuBarIcon, forKey: showMenuBarIconKey)
        AppPreferences.defaults.set(state.showDockIcon, forKey: showDockIconKey)
    }
}

@MainActor
enum AppVisibilityCoordinator {
    @discardableResult
    static func setMenuBarIconVisible(_ newValue: Bool) -> AppVisibilityState {
        let state = AppPreferences.setMenuBarIconVisible(newValue)
        apply(state)
        return state
    }

    @discardableResult
    static func setDockIconVisible(_ newValue: Bool) -> AppVisibilityState {
        let state = AppPreferences.setDockIconVisible(newValue)
        apply(state)
        return state
    }

    static func applyInitialVisibility() {
        let state = AppPreferences.repairHiddenEntryPoints()
        MenuBarController.shared.setEnabled(state.showMenuBarIcon)
        SaneActivationPolicy.applyInitialPolicy(showDockIcon: state.showDockIcon)
    }

    private static func apply(_ state: AppVisibilityState) {
        MenuBarController.shared.setEnabled(state.showMenuBarIcon)
        SaneActivationPolicy.applyPolicy(showDockIcon: state.showDockIcon)
    }
}
