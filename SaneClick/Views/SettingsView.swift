import SaneUI
import SwiftUI

struct SettingsView: View {
    enum Tab: String, SaneSettingsTab {
        case general = "General"
        case visibility = "Visibility"
        #if !APP_STORE && !SETAPP
            case updates = "Updates"
        #endif
        case license = "License"
        case about = "About"

        static var allCases: [Tab] {
            #if APP_STORE || SETAPP
                [.general, .visibility, .license, .about]
            #else
                [.general, .visibility, .updates, .license, .about]
            #endif
        }

        var title: String {
            switch self {
            case .general: SaneSettingsStrings.generalTabTitle
            case .visibility: SaneClickSettingsCopy.visibilityTabTitle
            #if !APP_STORE && !SETAPP
                case .updates: SaneSettingsStrings.softwareUpdatesSectionTitle
            #endif
            case .license: SaneSettingsStrings.licenseTabTitle
            case .about: SaneSettingsStrings.aboutTabTitle
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .visibility: "menubar.rectangle"
            #if !APP_STORE && !SETAPP
                case .updates: "arrow.triangle.2.circlepath"
            #endif
            case .license: "key.fill"
            case .about: "info.circle"
            }
        }

        var iconColor: Color {
            switch self {
            case .general: SaneSettingsIconSemantic.general.color
            case .visibility: SaneSettingsIconSemantic.general.color
            #if !APP_STORE && !SETAPP
                case .updates: .saneAccent
            #endif
            case .license: SaneSettingsIconSemantic.license.color
            case .about: SaneSettingsIconSemantic.about.color
            }
        }
    }

    var licenseService: LicenseService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MonitoredFolderService.self) private var monitoredFolderService
    #if !APP_STORE && !SETAPP
        @StateObject private var updateService = UpdateService.shared
        @State private var automaticallyChecksForUpdates = UpdateService.shared.automaticallyChecksForUpdates
        @State private var updateCheckFrequency = UpdateService.shared.updateCheckFrequency
    #endif
    @AppStorage(AppPreferences.showActionNotificationsKey) private var showActionNotifications = true
    @AppStorage(AppPreferences.showMenuBarIconKey) private var showMenuBarIcon = true
    @AppStorage(AppPreferences.showDockIconKey) private var showDockIcon = SaneBackgroundAppDefaults.showDockIcon
    @AppStorage(
        SaneClickSharedDefaults.showOpenMainWindowMenuItemKey,
        store: SaneClickSharedDefaults.userDefaults
    ) private var showOpenMainWindowMenuItem = true
    @AppStorage(
        SaneClickSharedDefaults.foldersInRightClickMenuKey,
        store: SaneClickSharedDefaults.userDefaults
    ) private var foldersInRightClickMenu = true
    // Never call the blocking extension check here: @State initial values evaluate
    // lazily inside graph updates, and waitUntilExit pumps the runloop into a
    // re-entrant update (AttributeGraph precondition crash). The onAppear /
    // scene-phase refresh below corrects this placeholder off-evaluation.
    @State private var extensionStatus: ExtensionStatus = .disabled
    @State private var isCheckingStatus = true
    @State private var hasLoadedStatus = false
    @State private var selectedTab: Tab?

    init(licenseService: LicenseService, initialTab: Tab? = .general) {
        self.licenseService = licenseService
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        SaneSettingsContainer(defaultTab: .general, selection: $selectedTab, windowSizing: .embedded) { tab in
            switch tab {
            case .general:
                generalTab
            case .visibility:
                visibilityTab
            #if !APP_STORE && !SETAPP
                case .updates:
                    updatesTab
            #endif
            case .license:
                licenseTab
            case .about:
                aboutTab
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minWidth: 820, idealWidth: 860, minHeight: 560, idealHeight: 600)
        .background(Color.saneNavy.opacity(0.3))
        .onAppear {
            applyPendingSettingsTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSettingsTab)) { notification in
            guard let tab = notification.object as? Tab else { return }
            selectedTab = tab
        }
    }

    // MARK: - License Tab

    private var licenseTab: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                LicenseSettingsView(licenseService: licenseService, style: .panel)
                    .frame(maxWidth: 420, alignment: .leading)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - General Tab

    private var generalTab: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                CompactSection(SaneClickSettingsCopy.rightClickMenuSectionTitle, icon: "cursorarrow.click.2", iconColor: SaneSettingsIconSemantic.content.color) {
                    CompactRow(SaneSettingsStrings.statusLabel, icon: displayedStatusIcon, iconColor: displayedStatusColor) {
                        StatusBadge(displayedStatusText, color: displayedStatusColor)
                    }

                    CompactDivider()

                    CompactRow(SaneClickSettingsCopy.extensionControlsLabel, icon: "slider.horizontal.3", iconColor: .white) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                openSystemSettingsButton
                                refreshStatusButton
                                if extensionStatus == .enabledNotRunning || extensionStatus == .unconfirmed {
                                    restartFinderButton
                                }
                            }

                            VStack(alignment: .trailing, spacing: 8) {
                                openSystemSettingsButton
                                refreshStatusButton
                                if extensionStatus == .enabledNotRunning || extensionStatus == .unconfirmed {
                                    restartFinderButton
                                }
                            }
                        }
                    }

                    CompactDivider()

                    CompactToggle(
                        label: SaneClickSettingsCopy.foldersInRightClickMenuLabel,
                        icon: "folder",
                        iconColor: .white,
                        isOn: $foldersInRightClickMenu
                    )
                    .help(SaneClickSettingsCopy.foldersInRightClickMenuHelp)

                    CompactDivider()

                    CompactToggle(
                        label: SaneClickSettingsCopy.showOpenMainWindowMenuItemLabel,
                        icon: "gearshape",
                        iconColor: .white,
                        isOn: $showOpenMainWindowMenuItem
                    )
                    .help(SaneClickSettingsCopy.showOpenMainWindowMenuItemHelp)
                }

                CompactSection(SaneClickSettingsCopy.monitoredFoldersSectionTitle, icon: "folder.badge.gearshape", iconColor: SaneSettingsIconSemantic.content.color) {
                    readableHint(SaneClickSettingsCopy.monitoredFoldersHint)
                    CompactDivider()

                    if !monitoredFolderService.folders.isEmpty {
                        let folders = monitoredFolderService.folders
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 12) {
                                    Text(folder.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)

                                    Spacer(minLength: 12)

                                    Button(SaneClickSettingsCopy.removeButtonTitle) {
                                        monitoredFolderService.removeFolder(folder)
                                    }
                                    .buttonStyle(SaneActionButtonStyle(destructive: true, compact: true))
                                }

                                Text(folder.path)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)

                            if index < folders.count - 1 {
                                CompactDivider()
                            }
                        }
                    }

                    if !monitoredFolderService.folders.isEmpty {
                        CompactDivider()
                    }

                    CompactRow(SaneSettingsStrings.actionsLabel, icon: "plus.circle.fill", iconColor: .saneAccent) {
                        Button(SaneClickSettingsCopy.addFolderButtonTitle) {
                            monitoredFolderService.addFolders()
                        }
                        .buttonStyle(SaneActionButtonStyle())
                    }

                    if let lastError = monitoredFolderService.lastError {
                        CompactDivider()
                        readableHint(lastError)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            monitoredFolderService.refresh()
            refreshExtensionStatus()
            #if !APP_STORE && !SETAPP
                automaticallyChecksForUpdates = updateService.automaticallyChecksForUpdates
                updateCheckFrequency = updateService.updateCheckFrequency
            #endif
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if ExtensionStatusService.shouldRefreshStatusOnScenePhaseChange(oldPhase: oldPhase, newPhase: newPhase) {
                refreshExtensionStatus()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshExtensionStatus()
        }
    }

    private var visibilityTab: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 16) {
                CompactSection(SaneClickSettingsCopy.appBehaviorSectionTitle, icon: "switch.2", iconColor: SaneSettingsIconSemantic.general.color) {
                    SaneLoginItemToggle()
                    CompactDivider()
                    SaneDockIconToggle(showDockIcon: showDockIconBinding)
                    CompactDivider()
                    CompactToggle(
                        label: SaneClickSettingsCopy.showMenuBarIconLabel,
                        icon: "menubar.rectangle",
                        iconColor: .white,
                        isOn: showMenuBarIconBinding
                    )
                    .help(SaneClickSettingsCopy.showMenuBarIconHelp)
                    CompactDivider()
                    CompactToggle(
                        label: SaneClickSettingsCopy.showActionConfirmationsLabel,
                        icon: "bell.badge.fill",
                        iconColor: .white,
                        isOn: $showActionNotifications
                    )
                    .help(SaneClickSettingsCopy.showActionConfirmationsHelp)
                    CompactDivider()
                    readableHint(SaneClickSettingsCopy.visibleEntryPointHint)
                }

                SaneLanguageSettingsRow()
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    #if !APP_STORE && !SETAPP
        private var updatesTab: some View {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 16) {
                    CompactSection(SaneSettingsStrings.softwareUpdatesSectionTitle, icon: "arrow.triangle.2.circlepath", iconColor: .saneAccent) {
                        SaneSparkleRow(
                            automaticallyChecks: $automaticallyChecksForUpdates,
                            checkFrequency: $updateCheckFrequency,
                            isAvailable: updateService.isUpdateChannelEnabled,
                            unavailableStatus: updateService.updateUnavailableStatus,
                            recoveryActionLabel: updateService.isMissingApplicationsInstall
                                ? "Move to Applications"
                                : nil,
                            recoveryActionHelp: "Move SaneClick to Applications and reopen it to enable secure updates.",
                            onRecoveryAction: {
                                guard updateService.isMissingApplicationsInstall else { return }
                                _ = SaneAppMover.moveToApplicationsFolderIfNeeded(
                                    prompt: SaneClickInstallPrompt.standard
                                )
                            },
                            onCheckNow: { updateService.checkForUpdates() }
                        )
                        .onChange(of: automaticallyChecksForUpdates) { _, newValue in
                            updateService.automaticallyChecksForUpdates = newValue
                        }
                        .onChange(of: updateCheckFrequency) { _, newValue in
                            updateService.updateCheckFrequency = newValue
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear {
                automaticallyChecksForUpdates = updateService.automaticallyChecksForUpdates
                updateCheckFrequency = updateService.updateCheckFrequency
            }
        }
    #endif

    @MainActor
    private func applyPendingSettingsTab() {
        if let pendingTab = SettingsActionStorage.shared.consumePendingTab() {
            selectedTab = pendingTab
        }
    }

    private var aboutTab: some View {
        SaneAboutView(
            appName: "SaneClick",
            githubRepo: "SaneClick",
            diagnosticsService: .shared,
            licenses: saneClickAboutLicenses(licenseService: licenseService)
        )
    }

    private var openSystemSettingsButton: some View {
        Button(SaneClickSettingsCopy.openSettingsButtonTitle) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
                NSWorkspace.shared.open(url)
            }
        }
        .buttonStyle(SaneActionButtonStyle())
        .help(SaneClickSettingsCopy.openSettingsHelp)
    }

    private var refreshStatusButton: some View {
        Button(isCheckingStatus ? SaneClickSettingsCopy.refreshingButtonTitle : SaneClickSettingsCopy.refreshButtonTitle) {
            refreshExtensionStatus()
        }
        .buttonStyle(SaneActionButtonStyle())
        .disabled(isCheckingStatus)
        .help(SaneClickSettingsCopy.refreshHelp)
    }

    private var restartFinderButton: some View {
        Button(FinderControl.repairLabel) {
            Task {
                await FinderControl.restartFinder()
                refreshExtensionStatus()
            }
        }
        .buttonStyle(SaneActionButtonStyle())
        .accessibilityIdentifier("repairFinder")
        .help(SaneClickSettingsCopy.restartFinderHelp)
    }

    private var showMenuBarIconBinding: Binding<Bool> {
        Binding(
            get: { showMenuBarIcon },
            set: { newValue in
                syncVisibilityState(AppVisibilityCoordinator.setMenuBarIconVisible(newValue))
            }
        )
    }

    private var showDockIconBinding: Binding<Bool> {
        Binding(
            get: { showDockIcon },
            set: { newValue in
                syncVisibilityState(AppVisibilityCoordinator.setDockIconVisible(newValue))
            }
        )
    }

    private func syncVisibilityState(_ state: AppVisibilityState) {
        showMenuBarIcon = state.showMenuBarIcon
        showDockIcon = state.showDockIcon
    }

    private func readableHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
    }

    private func valueText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
    }

    private var statusColor: Color {
        switch extensionStatus {
        case .active:
            .green
        case .enabledNotRunning, .unconfirmed:
            .orange
        case .disabled:
            .red
        }
    }

    /// True only before the first status check completes: the badge shows a
    /// neutral loading state instead of asserting the .disabled placeholder.
    private var isShowingStatusPlaceholder: Bool { isCheckingStatus && !hasLoadedStatus }

    private var displayedStatusText: String {
        isShowingStatusPlaceholder ? SaneClickSettingsCopy.checkingStatusBadgeText : extensionStatus.statusText
    }

    private var displayedStatusColor: Color {
        isShowingStatusPlaceholder ? .gray : statusColor
    }

    private var displayedStatusIcon: String {
        isShowingStatusPlaceholder ? "hourglass" : extensionStatus.icon
    }

    private func refreshExtensionStatus() {
        isCheckingStatus = true
        Task {
            extensionStatus = await ExtensionStatusService.liveStatus()
            hasLoadedStatus = true
            isCheckingStatus = false
        }
    }
}

struct CustomActionsManagerView: View {
    @Environment(\.dismiss) private var dismiss

    let scripts: [Script]
    let onToggle: (Script) -> Void
    let onEdit: (Script) -> Void
    let onDelete: (Script) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if scripts.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 36))
                            .foregroundStyle(.orange)

                        Text("No Custom Actions")
                            .font(.title3)
                            .fontWeight(.semibold)

                        Text("Your custom actions will appear here so you can edit, disable, or remove them.")
                            .font(.body)
                            .foregroundStyle(Color.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(scripts) { script in
                                ScriptRow(
                                    script: script,
                                    categoryColor: .orange,
                                    onToggle: { onToggle(script) },
                                    onEdit: { onEdit(script) },
                                    onDelete: { onDelete(script) }
                                )
                            }
                        }
                        .padding(20)
                    }
                    .background(Color.saneNavy.opacity(0.3))
                }
            }
            .navigationTitle("Custom Actions")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("closeCustomActionsButton")
                }
            }
        }
        .frame(minWidth: 540, minHeight: 420)
    }
}

struct QuickActionRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    var isLocked: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(isLocked ? Color.white.opacity(0.9) : color)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                if isLocked {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                        Text("Buy once")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Color.saneAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }
}

struct CategoryRow: View {
    let category: ScriptLibrary.ScriptCategory
    let totalCount: Int
    let activeCount: Int
    var isLocked: Bool = false

    private var categoryColor: Color {
        switch category.colorName {
        case "blue": .blue
        case "green": Color(red: 0.13, green: 0.77, blue: 0.37)
        case "pink": .pink
        case "purple": .teal
        case "orange": .orange
        default: .blue
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.icon)
                .font(.body)
                .foregroundStyle(isLocked ? Color.white.opacity(0.9) : categoryColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(category.rawValue)
                    .font(.body)
                    .foregroundStyle(.white)

                if isLocked {
                    Text("Purchase required")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.saneAccent)
                } else {
                    Text("\(activeCount) active")
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                }
            }

            Spacer()

            if isLocked {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                    Text("Buy once")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color.saneAccent)
            } else {
                Text("\(activeCount)")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(categoryColor.opacity(0.15))
                    .clipShape(Capsule())
                    .accessibilityLabel("\(activeCount) of \(totalCount) enabled")
            }
        }
        .padding(.vertical, 4)
    }
}

struct ScriptRow: View {
    let script: Script
    let categoryColor: Color
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private let successGreen = Color(red: 0.13, green: 0.77, blue: 0.37)

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: script.icon)
                .font(.title3)
                .foregroundStyle(script.isEnabled ? successGreen : Color.white.opacity(0.9))
                .frame(width: 36, height: 36)
                .background(script.isEnabled ? successGreen.opacity(0.15) : Color.saneSmoke)
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(script.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(script.isEnabled ? Color.saneCloud : Color.white.opacity(0.9))

                if !script.fileExtensions.isEmpty {
                    Text(script.fileExtensions.joined(separator: ", "))
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { script.isEnabled },
                set: { _ in onToggle() }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .tint(successGreen)
            .accessibilityLabel("Toggle \(script.name)")

            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.saneSmoke)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .accessibilityIdentifier("editCustomActionButton")
            .accessibilityLabel("Edit \(script.name)")

            Button(role: .destructive, action: onDelete) {
                Label("Remove", systemImage: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.saneSmoke)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .accessibilityIdentifier("removeCustomActionButton")
            .accessibilityLabel("Remove \(script.name)")
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.saneCarbon)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isHovered ? categoryColor.opacity(0.5) : Color.saneSmoke, lineWidth: 1)
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label("Edit", systemImage: "pencil")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
    }
}

extension SaneDiagnosticsService {
    static let shared = SaneDiagnosticsService(
        appName: "SaneClick",
        subsystem: "com.saneclick.SaneClick",
        githubRepo: "SaneClick",
        settingsCollector: { await collectSaneClickSettings() }
    )
}

@MainActor
private func collectSaneClickSettings() async -> String {
    let defaults = UserDefaults.standard
    let showActionNotifications = defaults.object(forKey: AppPreferences.showActionNotificationsKey) as? Bool ?? true
    let showMenuBarIcon = defaults.object(forKey: AppPreferences.showMenuBarIconKey) as? Bool ?? true
    let showDockIcon = defaults.object(forKey: AppPreferences.showDockIconKey) as? Bool ?? SaneBackgroundAppDefaults.showDockIcon
    let showOpenMainWindowMenuItem = SaneClickSharedDefaults.showOpenMainWindowMenuItem()
    let scriptStore = ScriptStore.shared
    let monitoredFolderCount = MonitoredFolderService.shared.folders.count
    let extensionStatus = await ExtensionStatusService.liveStatus().statusText

    #if APP_STORE
        let updateChecks = "app_store_build"
    #elseif SETAPP
        let updateChecks = "setapp_build"
    #else
        let updateChecks = UpdateService.shared.automaticallyChecksForUpdates ? "enabled" : "disabled"
    #endif

    return "extensionStatus: \(extensionStatus)\n" +
        "totalScripts: \(scriptStore.scripts.count)\n" +
        "enabledScripts: \(scriptStore.enabledScripts.count)\n" +
        "monitoredFolderCount: \(monitoredFolderCount)\n\n" +
        "settings:\n" +
        "  launchAtLogin: \(SaneLoginItemPolicy.toggleValue())\n" +
        "  showMenuBarIcon: \(showMenuBarIcon)\n" +
        "  showDockIcon: \(showDockIcon)\n" +
        "  showActionNotifications: \(showActionNotifications)\n" +
        "  showOpenMainWindowMenuItem: \(showOpenMainWindowMenuItem)\n" +
        "  softwareUpdates: \(updateChecks)"
}

#Preview {
    SettingsView(licenseService: settingsPreviewLicenseService())
        .environment(ScriptStore.shared)
        .environment(MonitoredFolderService.shared)
}

@MainActor
private func settingsPreviewLicenseService() -> LicenseService {
    #if APP_STORE
        LicenseService(
            appName: "SaneClick",
            purchaseBackend: .appStore(productID: "com.saneclick.app.pro.actions.v4")
        )
    #elseif SETAPP
        LicenseService(appName: "SaneClick", purchaseBackend: .setapp)
    #else
        LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            directCopy: LicenseService.DirectCopy.saneClick
        )
    #endif
}

@MainActor
private func saneClickAboutLicenses(licenseService: LicenseService) -> [SaneAboutView.LicenseEntry] {
    #if SETAPP
        // The Setapp build does not include Sparkle, so it has no Sparkle licence to show.
        return []
    #else
    guard licenseService.distributionChannel.supportsInAppUpdates else { return [] }

    let sparkleLicense = SaneAboutView.LicenseEntry(
        name: "Sparkle",
        url: "https://sparkle-project.org",
        text: "Copyright (c) 2006-2013 Andy Matuschak.\n" +
            "Copyright (c) 2009-2013 Elgato Systems GmbH.\n" +
            "Copyright (c) 2011-2014 Kornel Lesiński.\n" +
            "Copyright (c) 2015-2017 Mayur Pawashe.\n" +
            "Copyright (c) 2014 C.W. Betts.\n" +
            "Copyright (c) 2014 Petroules Corporation.\n" +
            "Copyright (c) 2014 Big Nerd Ranch.\n" +
            "All rights reserved.\n\n" +
            "Permission is hereby granted, free of charge, to any person obtaining a copy of\n" +
            "this software and associated documentation files (the \"Software\"), to deal in\n" +
            "the Software without restriction, including without limitation the rights to\n" +
            "use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies\n" +
            "of the Software, and to permit persons to whom the Software is furnished to do\n" +
            "so, subject to the following conditions:\n\n" +
            "The above copyright notice and this permission notice shall be included in all\n" +
            "copies or substantial portions of the Software.\n\n" +
            "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\n" +
            "IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS\n" +
            "FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR\n" +
            "COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER\n" +
            "IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN\n" +
            "CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."
    )

    return [sparkleLicense]
    #endif
}
