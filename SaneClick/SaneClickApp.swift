import SaneUI
import SwiftUI

extension Notification.Name {
    static let openSettings = Notification.Name("openSettings")
    static let openSettingsTab = Notification.Name("openSettingsTab")
    static let openMainWindow = Notification.Name("openMainWindow")
}

private enum CrossProcessNotifications {
    static let openMainWindow = NSNotification.Name("com.saneclick.openMainWindow")
}

enum WelcomeGateState {
    static let hasSeenWelcomeKey = "hasSeenWelcome"
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"

    static func hasSeenWelcome(defaults: UserDefaults = AppPreferences.defaults) -> Bool {
        if let explicitValue = defaults.object(forKey: hasSeenWelcomeKey) as? Bool {
            return explicitValue
        }
        return defaults.bool(forKey: hasCompletedOnboardingKey)
    }

    static func initialPresentation(defaults: UserDefaults = AppPreferences.defaults) -> Bool {
        !hasSeenWelcome(defaults: defaults)
    }

    static func markSeen(defaults: UserDefaults = AppPreferences.defaults) {
        defaults.set(true, forKey: hasSeenWelcomeKey)
        defaults.set(true, forKey: hasCompletedOnboardingKey)
    }

    static func reconcile(isPresented: Bool, defaults: UserDefaults = AppPreferences.defaults) -> Bool {
        hasSeenWelcome(defaults: defaults) ? false : isPresented
    }

    @discardableResult
    static func purgeRestoredSheetState(defaults: UserDefaults = AppPreferences.defaults) -> Int {
        let staleKeys = defaults.dictionaryRepresentation().keys.filter { key in
            key.contains("SheetPresentationModifier") &&
                (key.contains("WelcomeView") || key.contains("WelcomeGateView"))
        }
        staleKeys.forEach { defaults.removeObject(forKey: $0) }
        return staleKeys.count
    }
}

@MainActor
final class SettingsActionStorage {
    static let shared = SettingsActionStorage()
    var openSettings: (() -> Void)?
    private var pendingTab: SettingsView.Tab?

    func capture(_ action: OpenSettingsAction) {
        openSettings = {
            action()
        }
    }

    func showSettings(tab: SettingsView.Tab? = nil) {
        if let tab {
            pendingTab = tab
        }

        if let openSettings {
            openSettings()
        } else {
            NotificationCenter.default.post(name: .openSettings, object: nil)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }

        if let tab {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .openSettingsTab, object: tab)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func consumePendingTab() -> SettingsView.Tab? {
        let tab = pendingTab
        pendingTab = nil
        return tab
    }
}

@MainActor
final class WindowActionStorage {
    static let shared = WindowActionStorage()
    var openWindow: ((String) -> Void)?
    weak var mainWindow: NSWindow?

    func capture(_ action: OpenWindowAction) {
        openWindow = { id in
            action(id: id)
        }
    }

    func captureMainWindow(_ window: NSWindow?) {
        guard let window, window.canBecomeMain, !window.isSheet else { return }
        mainWindow = window
    }

    func showMainWindow() {
        let window = mainWindow ?? NSApp.windows.first(where: {
            $0.canBecomeMain &&
                $0.contentView != nil &&
                ($0.identifier?.rawValue.contains("main") == true || !$0.title.isEmpty)
        })

        if let window {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            mainWindow = window
        } else {
            openWindow?("main")
        }

        NSApp.activate(ignoringOtherApps: true)
    }
}

/// macOS refuses Quit while a sheet is open unless the sheet says otherwise, so Command-Q did nothing there.
@MainActor
final class QuitWhileSheetOpen: NSObject {
    static let shared = QuitWhileSheetOpen()

    func install() {
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidUpdate(_:)),
            name: NSWindow.didUpdateNotification,
            object: nil
        )
    }

    // Clearing this once as the sheet opens is not enough: macOS switches it back on
    // a couple of seconds later for a confirmation question.
    @objc private func windowDidUpdate(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window.isSheet, window.preventsApplicationTerminationWhenModal else { return }
        window.preventsApplicationTerminationWhenModal = false
    }
}

@MainActor
class SaneClickAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        guard SaneClickTestSession.current == nil else { return }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        QuitWhileSheetOpen.shared.install()
        #if !APP_STORE && !SETAPP
            SaneClickDirectSupport.install()
        #endif
        // Setapp installs and moves its own apps, so only the direct build offers to move.
        #if !DEBUG && !APP_STORE && !SETAPP
            if SaneAppMover.moveToApplicationsFolderIfNeeded(prompt: SaneClickInstallPrompt.standard) { return }
        #endif
        SetappIntegration.showReleaseNotesIfNeeded()

        DistributedNotificationCenter.default().addObserver(
            forName: CrossProcessNotifications.openMainWindow,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                WindowActionStorage.shared.showMainWindow()
            }
        }

        // Present a result window when an action with the "Show result" output
        // mode finishes. ScriptExecutor is a singleton (not a view), so it posts
        // this notification and the host presents the window, reusing the same
        // TestOutputView the editor's test run uses.
        NotificationCenter.default.addObserver(
            forName: ScriptExecutor.showResultNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let result = notification.userInfo?["result"] as? ScriptExecutionResult else { return }
            Task { @MainActor in
                ResultWindowPresenter.shared.present(result)
            }
        }
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        UnsavedActionEdits.shared.terminateReply()
    }

    func applicationDockMenu(_: NSApplication) -> NSMenu? {
        SetappIntegration.appMenuOpened()
        return SaneClickContextMenu.make(
            target: self,
            openAction: #selector(openMainWindow),
            settingsAction: #selector(openSettings),
            licenseAction: #selector(openLicense),
            checkForUpdatesAction: directUpdateAction,
            configureCheckForUpdates: directUpdateConfigurator,
            aboutAction: #selector(openAbout),
            restartFinderAction: directRestartFinderAction,
            toggleDockIconAction: #selector(toggleDockIcon),
            quitAction: #selector(quitApp)
        )
    }

    @MainActor @objc private func openMainWindow() {
        WindowActionStorage.shared.showMainWindow()
    }

    #if !APP_STORE && !SETAPP
        private var directUpdateAction: Selector? {
            #selector(checkForUpdates)
        }

        private var directUpdateConfigurator: ((NSMenuItem) -> Void)? {
            { item in
                let updateService = UpdateService.shared
                item.isEnabled = updateService.isUpdateChannelEnabled
                item.toolTip = updateService.isUpdateChannelEnabled ? nil : updateService.updateUnavailableStatus
            }
        }

        @MainActor @objc private func checkForUpdates() {
            UpdateService.shared.checkForUpdates()
        }
    #else
        // App Store and Setapp deliver updates themselves: no Check for Updates item.
        private var directUpdateAction: Selector? {
            nil
        }

        private var directUpdateConfigurator: ((NSMenuItem) -> Void)? {
            nil
        }
    #endif

    #if !APP_STORE
        private var directRestartFinderAction: Selector? {
            #selector(restartFinder)
        }

        @MainActor @objc private func restartFinder() {
            Task { await FinderControl.restartFinder() }
        }
    #else
        private var directRestartFinderAction: Selector? {
            nil
        }
    #endif

    @MainActor @objc private func openSettings() {
        SettingsActionStorage.shared.showSettings()
    }

    @MainActor @objc private func openLicense() {
        SettingsActionStorage.shared.showSettings(tab: .license)
    }

    @MainActor @objc private func openAbout() {
        SettingsActionStorage.shared.showSettings(tab: .about)
    }

    @MainActor @objc private func toggleDockIcon() {
        let newValue = !AppPreferences.showDockIcon
        let state = AppVisibilityCoordinator.setDockIconVisible(newValue)
        if state.showDockIcon {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @MainActor @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let openWindow = WindowActionStorage.shared.openWindow {
                openWindow("main")
            } else {
                WindowActionStorage.shared.showMainWindow()
            }
        }
        return true
    }
}

@main
struct SaneClickApp: App {
    @NSApplicationDelegateAdaptor(SaneClickAppDelegate.self) private var appDelegate
    @State private var scriptStore = ScriptStore.shared
    @State private var monitoredFolderService = MonitoredFolderService.shared
    #if APP_STORE
        @State private var licenseService = LicenseService(
            appName: "SaneClick",
            purchaseBackend: .appStore(productID: "com.saneclick.app.pro.actions.v4"),
            keychain: KeychainService(service: "com.saneclick.SaneClick"),
            userDefaults: AppPreferences.defaults
        )
    #elseif SETAPP
        /// Setapp manages access and updates: every action is unlocked, with no trial,
        /// licence key or purchase. Its keychain items stay apart from the direct build's.
        /// checkCachedLicense() runs here so the service is unlocked from the first frame,
        /// even when Settings opens from the menu bar before the main window ever appears.
        @State private var licenseService: LicenseService = {
            let service = LicenseService(
                appName: "SaneClick",
                purchaseBackend: .setapp,
                keychain: KeychainService(service: "com.saneclick.SaneClick-setapp"),
                userDefaults: AppPreferences.defaults
            )
            service.checkCachedLicense()
            return service
        }()
    #else
        @State private var licenseService = LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            keychain: KeychainService(service: "com.saneclick.SaneClick"),
            directCopy: LicenseService.DirectCopy.saneClick,
            proTrial: .init(storageKeyPrefix: "saneclick.pro_trial"),
            userDefaults: AppPreferences.defaults
        )
    #endif
    #if DEBUG && !APP_STORE && !SETAPP
        var directLicenseServiceForTesting: LicenseService { licenseService }
    #endif
    @State private var showWelcomeGate: Bool
    // Built once at launch when the welcome gate can show: make() runs blocking
    // pluginkit/pgrep checks, which must never execute inside Scene/body evaluation
    // (runloop re-entrancy crashes the AttributeGraph). No graph exists yet during
    // App init. Returning users get a cheap placeholder the sheet never reads.
    private let welcomePermissionConfig: WelcomeGatePermissionConfig =
        SaneClickTestSession.current == nil && WelcomeGateState.initialPresentation()
            ? SaneClickWelcomePermission.make()
            : WelcomeGatePermissionConfig(title: "Finder Extension", bullets: [])

    init() {
        if SaneClickTestSession.current != nil {
            _showWelcomeGate = State(initialValue: false)
            return
        }
        if WelcomeGateState.hasSeenWelcome() {
            WelcomeGateState.purgeRestoredSheetState()
        }
        _showWelcomeGate = State(initialValue: WelcomeGateState.initialPresentation())
        AppPreferences.registerDefaults()
        MonitoredFolders.seedInitialDefaultFoldersIfNeeded()

        // Menu bar icon + Dock visibility
        DispatchQueue.main.async {
            Task { @MainActor in
                AppVisibilityCoordinator.applyInitialVisibility()
            }
        }

        // Initialize ScriptExecutor to register notification listener for extension requests
        _ = ScriptExecutor.shared
        Task { @MainActor in
            ScriptStore.shared.loadIfNeeded()
        }
        if ProcessInfo.processInfo.arguments.contains("--saneclick-execution-requested") {
            ScriptExecutor.shared.processPendingExecutionAfterLaunchRequest()
        }
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            if SaneClickTestSession.current != nil {
                EmptyView()
            } else if licenseService.hasExpiredProTrial {
                LicenseGateView(
                    licenseService: licenseService,
                    appIcon: "cursorarrow.click.2",
                    expiredDetail: "Finder actions are off. Buy once to turn them back on.",
                    sinceTrialUpdates: [
                        "First launch and Settings stay stable",
                        "Sidebar counts match how many actions are on",
                        "Cancel unsaved custom-action edits",
                        "Finder folder guidance stays visible"
                    ]
                )
                    .modifier(MainWindowConnections())
                    .preferredColorScheme(.dark)
                    .onAppear {
                        licenseService.checkCachedLicense()
                    }
            } else if shouldAttachWelcomeGate {
                mainWindowContent
                    .sheet(isPresented: welcomeGateBinding) {
                        WelcomeGateView(
                            appName: "SaneClick",
                            appIcon: "cursorarrow.click.2",
                            freeFeatures: SaneClickWelcomeCopy.freeFeatures,
                            proFeatures: SaneClickWelcomeCopy.proFeatures,
                            freeTierPrice: SaneClickWelcomeCopy.basicPrice,
                            proTierPriceOverride: SaneClickWelcomeCopy.proPrice,
                            permissionConfig: welcomePermissionConfig,
                            licenseService: licenseService,
                            // Access can turn on just after launch, which would close the welcome unread.
                            autoDismissOnPro: false
                        )
                        .preferredColorScheme(.dark)
                    }
            } else {
                mainWindowContent
            }
        }
        // .windowStyle(.hiddenTitleBar) // Temporarily disabled to test file picker
        .defaultSize(width: 1040, height: 720)
        .commands {
            AppCommands()
        }

        Settings {
            SettingsView(licenseService: licenseService)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark)
        }
    }

    private var shouldAttachWelcomeGate: Bool {
        showWelcomeGate || !WelcomeGateState.hasSeenWelcome()
    }

    private var welcomeGateBinding: Binding<Bool> {
        Binding(
            get: { showWelcomeGate },
            set: { showing in
                showWelcomeGate = showing
                if !showing {
                    WelcomeGateState.markSeen()
                }
            }
        )
    }

    private var mainWindowContent: some View {
        ContentView(licenseService: licenseService)
            .environment(scriptStore)
            .environment(monitoredFolderService)
            .modifier(MainWindowConnections())
            .preferredColorScheme(.dark)
            .onAppear {
                if WelcomeGateState.hasSeenWelcome() {
                    WelcomeGateState.purgeRestoredSheetState()
                }
                showWelcomeGate = WelcomeGateState.reconcile(isPresented: showWelcomeGate)
                licenseService.checkCachedLicense()
                SetappIntegration.mainWindowOpened()
                let hasSeenWelcome = WelcomeGateState.hasSeenWelcome()
                let isFirstLaunch = !hasSeenWelcome
                if isFirstLaunch, SaneBackgroundAppDefaults.launchAtLogin {
                    SaneLoginItemPolicy.scheduleDefaultLaunchAtLoginPrompt(appName: "SaneClick")
                }
            }
    }
}

/// Connects the menu bar, Dock and Finder to the main window. Every view that can fill
/// that window needs it, the purchase screen included, or Settings and License do nothing.
struct MainWindowConnections: ViewModifier {
    func body(content: Content) -> some View {
        content
            .modifier(SettingsLauncher())
            .modifier(SettingsActionCapture())
            .modifier(WindowActionCapture())
            .background(MainWindowCaptureView())
    }
}

struct SettingsLauncher: ViewModifier {
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .openSettings)) { _ in
                openSettings()
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

struct SettingsActionCapture: ViewModifier {
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content
            .onAppear {
                SettingsActionStorage.shared.capture(openSettings)
            }
    }
}

struct WindowActionCapture: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .onAppear {
                WindowActionStorage.shared.capture(openWindow)
            }
    }
}

struct MainWindowCaptureView: NSViewRepresentable {
    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            WindowActionStorage.shared.captureMainWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context _: Context) {
        DispatchQueue.main.async {
            WindowActionStorage.shared.captureMainWindow(nsView.window)
        }
    }
}

enum SaneClickWelcomePermission {
    @MainActor
    static func make(
        statusProvider: @escaping () -> ExtensionStatus = { ExtensionStatusService.checkStatus() },
        openSettings: @escaping () -> Void = {
            guard let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") else { return }
            NSWorkspace.shared.open(url)
        }
    ) -> WelcomeGatePermissionConfig {
        let initialStatus = statusProvider()
        #if APP_STORE
            let setupHint = "Open Settings > General > Monitored Folders and add a folder. Right-click a file inside that folder."
        #else
            let setupHint = "If actions do not appear, use Restart Finder in Settings > General."
        #endif
        return WelcomeGatePermissionConfig(
            title: "Finder Extension",
            bullets: [
                (
                    "cursorarrow.click.2",
                    "Enable SaneClick in macOS Finder Extensions settings so its actions can appear when you right-click."
                ),
                (
                    "arrow.clockwise",
                    "Actions appear only when Finder responds. Choose Try in Finder after setup to check."
                ),
                (
                    "arrow.triangle.2.circlepath",
                    setupHint
                )
            ],
            grantedMessage: "Access enabled. Use Try in Finder to check the menu. " + setupHint,
            actionLabel: SaneClickSettingsCopy.openSettingsButtonTitle,
            actionHint: "Enable SaneClick under Finder extensions, then return here. " + setupHint,
            initiallyGranted: initialStatus.isUsable,
            refreshGranted: { statusProvider().isUsable },
            action: openSettings
        )
    }
}

enum SaneClickWelcomeCopy {
    // App Store basics are free forever (ActionCatalog.isAvailableInBasic); direct
    // builds stop all actions when the trial ends, so the direct label must not
    // promise a permanent free tier.
    static let basicPrice: String = {
        #if APP_STORE
            "Free"
        #elseif SETAPP
            "Included with Setapp"
        #else
            "Free for 14 days"
        #endif
    }()
    static let proPrice: String = {
        #if APP_STORE
            "One-time purchase"
        #elseif SETAPP
            "Included with Setapp"
        #else
            "14 days free. No credit card required."
        #endif
    }()

    /// A Setapp customer has an account and a membership.
    static let accountLine: String = {
        #if SETAPP
            "Included with your Setapp membership"
        #else
            "No account or signup needed"
        #endif
    }()

    static let freeFeatures: [(String, String)] = {
        #if APP_STORE
            [
                ("star.fill", "\(AppStoreActionCatalog.basicActions.count) core Finder actions"),
                ("doc.on.doc.fill", "Copy paths, names, and file info"),
                ("terminal.fill", "Open in Terminal and create text files"),
                ("wand.and.stars", "Reveal, duplicate, clean, and make files executable")
            ]
        #else
            let basicCount = ScriptLibrary.availableScripts(for: .universal).count
            return [
                ("star.fill", "\(basicCount) core Finder actions"),
                ("cursorarrow.click.2", "Run the essentials from any Finder right-click"),
                ("terminal.fill", "Copy, reveal, duplicate, and open folders in Terminal"),
                ("checkmark.shield", accountLine)
            ]
        #endif
    }()

    static let proFeatures: [(String, String)] = {
        #if APP_STORE
            [
                ("checkmark", "Full access includes:"),
                ("folder.badge.plus", "\(AppStoreActionCatalog.proActions.count) more built-in Finder actions"),
                ("folder.badge.gearshape", "Batch rename and organization tools"),
                ("number.square.fill", "MD5 + SHA256 hashing"),
                ("arrow.clockwise", "Restore purchases on your Macs")
            ]
        #elseif SETAPP
            let totalCount = ScriptLibrary.availableAllScripts.count
            return [
                ("checkmark", "Everything is included with Setapp"),
                ("folder.badge.plus", "\(totalCount) built-in Finder actions"),
                ("square.stack.3d.up.fill", "Developer, media, advanced, and organization tools"),
                ("square.and.pencil", "Build your own custom Finder scripts"),
                ("square.and.arrow.up.on.square", "Import and export your library")
            ]
        #else
            let totalCount = ScriptLibrary.availableAllScripts.count
            return [
                ("checkmark", "Try everything for 14 days"),
                ("folder.badge.plus", "\(totalCount) built-in Finder actions"),
                ("square.stack.3d.up.fill", "Developer, media, advanced, and organization tools"),
                ("square.and.pencil", "Build your own custom Finder scripts"),
                ("square.and.arrow.up.on.square", "Import and export your library")
            ]
        #endif
    }()
}

struct AppCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appTermination) {
            Button("Quit SaneClick") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }

        #if !APP_STORE && !SETAPP
            CommandGroup(after: .appInfo) {
                Button(SaneStandardMenu.checkForUpdatesTitle) {
                    UpdateService.shared.checkForUpdates()
                }
                .disabled(!UpdateService.shared.isUpdateChannelEnabled)
                .help(UpdateService.shared.isUpdateChannelEnabled ? "" : UpdateService.shared.updateUnavailableStatus)
            }
        #endif
        #if !APP_STORE
            CommandGroup(after: .newItem) {
                Button("Import Actions...") {
                    MainWindowRequest.shared.send(.importScriptsRequested)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Export All Actions...") {
                    MainWindowRequest.shared.send(.exportAllScriptsRequested)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        #endif
    }
}

extension Notification.Name {
    static let importScriptsRequested = Notification.Name("importScriptsRequested")
    static let exportAllScriptsRequested = Notification.Name("exportAllScriptsRequested")
}

/// Carries a File menu choice to the main window, opening the window first if it is closed.
@MainActor
final class MainWindowRequest {
    static let shared = MainWindowRequest()

    private var pending: Notification.Name?

    func send(
        _ name: Notification.Name,
        showWindow: () -> Void = { WindowActionStorage.shared.showMainWindow() }
    ) {
        pending = name
        showWindow()
        NotificationCenter.default.post(name: name, object: nil)
        // A window that was closed takes it when it appears. If none does, forget it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.pending = nil }
    }

    /// True once for each request, so two open windows never both answer.
    func take(_ name: Notification.Name) -> Bool {
        guard pending == name else { return false }
        pending = nil
        return true
    }
}

/// Presents the result of a "Show result" action in a small, dismissible window,
/// reusing the editor's `TestOutputView`. A single reusable window is kept so
/// repeated actions don't stack windows.
@MainActor
final class ResultWindowPresenter {
    static let shared = ResultWindowPresenter()

    private var window: NSWindow?

    func present(_ result: ScriptExecutionResult) {
        // Reuse an existing window if the user already has one open (so we don't
        // yank a window they moved); only size and center on first creation.
        let isNewWindow = window == nil
        let window = window ?? makeWindow()

        let view = TestOutputView(
            scriptName: result.scriptName,
            output: result.output.isEmpty ? "(No output)" : result.output,
            error: result.success ? nil : (result.error ?? "Action failed"),
            onClose: { [weak window] in window?.performClose(nil) },
            completedTitle: "Action Completed",
            failedTitle: "Action Failed"
        )

        let hosting = NSHostingController(rootView: view.preferredColorScheme(.dark))

        window.title = result.scriptName
        window.contentViewController = hosting
        if isNewWindow {
            window.setContentSize(NSSize(width: 500, height: 350))
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        return window
    }
}
