import os.log
import SaneUI
import SwiftUI

private let logger = Logger(subsystem: "com.saneclick.SaneClick", category: "ContentView")

/// Main view - sidebar with categories, detail with scripts
/// Mirrors SaneHosts design: organized sections, clear primary action
struct ContentView: View {
    var licenseService: LicenseService
    @Environment(ScriptStore.self) private var scriptStore
    @Environment(MonitoredFolderService.self) private var monitoredFolderService
    @State private var selectedCategory: ScriptLibrary.ScriptCategory? = .universal
    @State private var showLibrary = false
    @State private var showFinderGuide = false
    @State private var showCustomScriptEditor = false
    @State private var showCustomActionsManager = false
    @State private var showMoreOptions = false
    @State private var showImportExport = false
    @State private var importExportMode: ImportExportView.Mode = .importScripts
    @State private var editingScript: Script?
    @State private var showDeleteConfirmation = false
    @State private var scriptToDelete: Script?
    @State private var proUpsellFeature: ProFeature?
    @State private var showLoadError = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
        } detail: {
            detailBackground
        }
        .frame(minWidth: 800, minHeight: 500)
        .navigationTitle("SaneClick")
        .safeAreaInset(edge: .top, spacing: 0) {
            if scriptStore.editsPaused, let message = scriptStore.loadError {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Editing paused").font(.headline)
                        Text(message).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Show Files") { NSWorkspace.shared.open(scriptStore.libraryDirectory) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.bar)
                .accessibilityElement(children: .contain)
            }
        }
        .saneWindowContentSize(CGSize(width: 1040, height: 720), hugging: false)
        .sheet(isPresented: $showFinderGuide) {
            FinderWalkthrough(licenseService: licenseService)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showLibrary) {
            ScriptLibraryView(licenseService: licenseService)
                .environment(scriptStore)
        }
        .sheet(isPresented: $showCustomScriptEditor) {
            ScriptEditorView(script: nil) { newScript in
                scriptStore.addScript(newScript)
            }
        }
        .sheet(isPresented: $showCustomActionsManager) {
            CustomActionsManagerView(
                scripts: customScripts,
                onToggle: { script in
                    toggleScript(script)
                },
                onEdit: { script in
                    showCustomActionsManager = false
                    DispatchQueue.main.async {
                        editingScript = script
                    }
                },
                onDelete: { script in
                    showCustomActionsManager = false
                    DispatchQueue.main.async {
                        scriptToDelete = script
                        showDeleteConfirmation = true
                    }
                }
            )
        }
        .sheet(isPresented: $showImportExport) {
            ImportExportView(mode: $importExportMode, licenseService: licenseService)
                .environment(scriptStore)
        }
        .sheet(item: $editingScript) { script in
            ScriptEditorView(script: script) { updatedScript in
                scriptStore.updateScript(updatedScript)
            }
        }
        .sheet(item: $proUpsellFeature) { feature in
            ProUpsellView(feature: feature, licenseService: licenseService)
                .preferredColorScheme(.dark)
        }
        .confirmationDialog(
            "Remove Action",
            isPresented: $showDeleteConfirmation,
            presenting: scriptToDelete
        ) { script in
            Button("Remove \"\(script.name)\"", role: .destructive) {
                scriptStore.deleteScript(script)
            }
            Button("Cancel", role: .cancel) {}
        } message: { script in
            Text("Remove \"\(script.name)\" from your right-click menu?")
        }
        .alert("Saved Actions Could Not Be Opened", isPresented: $showLoadError) {
            Button("OK") {}
            if let damagedFileURL = scriptStore.damagedFileURL {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([damagedFileURL])
                }
            }
        } message: {
            Text(scriptStore.loadError ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .importScriptsRequested)) { _ in
            openImportExport(.importScripts, for: .importScriptsRequested)
        }
        .onReceive(NotificationCenter.default.publisher(for: .exportAllScriptsRequested)) { _ in
            openImportExport(.exportScripts, for: .exportAllScriptsRequested)
        }
        .onAppear {
            scriptStore.loadIfNeeded()
            showLoadError = scriptStore.loadError != nil
            openImportExport(.importScripts, for: .importScriptsRequested)
            openImportExport(.exportScripts, for: .exportAllScriptsRequested)
        }
    }

    private func openImportExport(_ mode: ImportExportView.Mode, for request: Notification.Name) {
        guard MainWindowRequest.shared.take(request) else { return }
        if licenseService.isPro {
            importExportMode = mode
            showImportExport = true
        } else {
            proUpsellFeature = .importExport
        }
    }

    private var detailBackground: some View {
        ZStack {
            Color.saneNavy.opacity(0.3)
                .ignoresSafeArea()
            detailView
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selectedCategory) {
            // Quick Actions section
            Section {
                QuickActionRow(
                    title: "Try in Finder",
                    subtitle: "Try a dated copy",
                    icon: "cursorarrow.click.2",
                    color: .saneAccent
                ) {
                    showFinderGuide = true
                }
                .accessibilityIdentifier("openFinderGuide")

                QuickActionRow(
                    title: "Browse Library",
                    subtitle: librarySubtitle,
                    icon: "books.vertical.fill",
                    color: .saneAccent
                ) {
                    showLibrary = true
                }

                #if APP_STORE
                    if !licenseService.isPro {
                        QuickActionRow(
                            title: "Buy SaneClick",
                            subtitle: licenseService.usesAppStorePurchase && licenseService.appStoreDisplayPrice == nil
                                ? "Get 24 more built-in file actions"
                                : "Get 24 more built-in file actions • \(licenseService.displayPriceLabel) once",
                            icon: "lock.open.fill",
                            color: .saneAccent
                        ) {
                            proUpsellFeature = .organizationScripts
                        }
                    }

                #endif

                QuickActionRow(
                    title: "Manage Folders",
                    subtitle: monitoredFolderSubtitle,
                    icon: "folder.fill",
                    color: Color.saneAccent
                ) {
                    openSettingsWindow()
                }

                #if !APP_STORE
                    if !customScripts.isEmpty {
                        QuickActionRow(
                            title: "Manage Custom Actions",
                            subtitle: customActionsSubtitle,
                            icon: "slider.horizontal.3",
                            color: .orange
                        ) {
                            showCustomActionsManager = true
                        }
                    }
                #endif

                // More options (collapsed by default)
                #if !APP_STORE
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showMoreOptions.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .rotationEffect(.degrees(showMoreOptions ? 90 : 0))
                            Text("More Options")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(Color.saneAccent)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)

                    if showMoreOptions {
                        // Custom Script Editor — Pro feature
                        QuickActionRow(
                            title: "Write Custom Action",
                            subtitle: licenseService.isPro ? "For advanced users" : "Purchase required",
                            icon: "terminal",
                            color: .orange,
                            isLocked: !licenseService.isPro
                        ) {
                            if licenseService.isPro {
                                showCustomScriptEditor = true
                            } else {
                                proUpsellFeature = .scriptEditor
                            }
                        }

                        // Import / Export — Pro feature
                        QuickActionRow(
                            title: "Import / Export",
                            subtitle: licenseService.isPro ? "Back up or move actions" : "Purchase required",
                            icon: "square.and.arrow.up.on.square",
                            color: .saneAccent,
                            isLocked: !licenseService.isPro
                        ) {
                            if licenseService.isPro {
                                importExportMode = .importScripts
                                showImportExport = true
                            } else {
                                proUpsellFeature = .importExport
                            }
                        }
                    }
                #endif
            } header: {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 16)
                    Text("QUICK ACTIONS")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.bottom, 6)
            }

            // Categories section
            Section {
                ForEach(ScriptLibrary.availableCategories, id: \.self) { category in
                    let libraryCount = ScriptLibrary.availableScripts(for: category).count
                    let installedScripts = scriptsForCategory(category)
                    let activeCount = installedScripts.filter(\.isEnabled).count
                    let isProCategory = category != .universal

                    CategoryRow(
                        category: category,
                        totalCount: libraryCount,
                        activeCount: activeCount,
                        isLocked: isProCategory && !licenseService.isPro,
                        isSelected: selectedCategory == category
                    )
                    .tag(category)
                }
            } header: {
                HStack(spacing: 6) {
                    Image(systemName: "square.stack.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 16)
                    Text("YOUR ACTIONS")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.bottom, 6)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color.saneNavy.opacity(0.3))
    }

    // MARK: - Detail View

    @ViewBuilder
    private var detailView: some View {
        if let category = selectedCategory {
            // Always show ALL library scripts for this category
            categoryDetail(category: category)
        } else {
            emptyState
        }
    }

    /// Get semantic color for category
    private func colorForCategory(_ category: ScriptLibrary.ScriptCategory) -> Color {
        switch category.colorName {
        case "blue": .blue
        case "green": Color(red: 0.13, green: 0.77, blue: 0.37)
        case "pink": .pink
        case "purple": .teal
        case "orange": .orange
        default: .blue
        }
    }

    private func categoryDetail(category: ScriptLibrary.ScriptCategory) -> some View {
        let categoryColor = colorForCategory(category)
        let libraryScripts = ScriptLibrary.availableScripts(for: category)
        let installedScripts = scriptsForCategory(category)
        let activeCount = installedScripts.filter(\.isEnabled).count
        let allEnabled = activeCount == libraryScripts.count && activeCount > 0
        let isProCategory = category != .universal
        let isLocked = isProCategory && !licenseService.isPro

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Category header with semantic color
                HStack {
                    Image(systemName: category.icon)
                        .font(.title)
                        .foregroundStyle(categoryColor)
                        .frame(width: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(category.rawValue)
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)

                            if isLocked {
                                proBadge
                            }
                        }

                        // Active count and total available
                        HStack(spacing: 4) {
                            if isLocked {
                                Text("\(libraryScripts.count) scripts included with SaneClick")
                                    .foregroundStyle(Color.white.opacity(0.9))
                            } else {
                                Text("\(activeCount)")
                                    .foregroundStyle(.white)
                                Text("of \(libraryScripts.count) enabled")
                                    .foregroundStyle(Color.white.opacity(0.9))
                            }
                        }
                        .font(.system(size: 13))
                    }

                    Spacer()

                    if isLocked {
                        // Unlock button for Pro categories
                        Button {
                            proUpsellFeature = proFeatureForCategory(category)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 12))
                                Text("Buy SaneClick — \(licenseService.displayPriceLabel)")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.saneAccentDeep)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        // Enable/Disable All toggle
                        VStack(alignment: .trailing, spacing: 2) {
                            Toggle("", isOn: Binding(
                                get: { allEnabled },
                                set: { enableAll in
                                    toggleAllScripts(in: category, enable: enableAll)
                                }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .tint(categoryColor)
                            .accessibilityLabel(allEnabled ? "All On \(category.rawValue)" : "Enable All \(category.rawValue)")
                            .accessibilityIdentifier("enable-all-\(category.rawValue)")

                            Text(allEnabled ? "All On" : "Enable All")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.white.opacity(0.9))
                        }
                    }
                }
                .frame(minHeight: 44)
                .padding(.bottom, 8)

                if monitoredFolderService.monitoredFolderCount == 0 {
                    monitoredFoldersNotice
                }

                if isLocked {
                    // Locked state — show the actual scripts with clear Pro tagging
                    lockedCategoryOverlay(category: category, color: categoryColor)
                } else {
                    // Show ALL library scripts for this category
                    VStack(spacing: 8) {
                        ForEach(libraryScripts, id: \.name) { libraryScript in
                            let installedScript = installedScripts.first { $0.name == libraryScript.name }
                            let isInstalled = installedScript != nil
                            let isEnabled = installedScript?.isEnabled ?? false

                            LibraryScriptRow(
                                libraryScript: libraryScript,
                                isInstalled: isInstalled,
                                isEnabled: isEnabled,
                                categoryColor: categoryColor,
                                onToggle: { newValue in
                                    handleScriptToggle(
                                        libraryScript: libraryScript,
                                        installedScript: installedScript,
                                        enable: newValue
                                    )
                                }
                            )
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    /// Show the actual scripts in Pro categories so users can see what Pro includes.
    private func lockedCategoryOverlay(category: ScriptLibrary.ScriptCategory, color _: Color) -> some View {
        let libraryScripts = ScriptLibrary.availableScripts(for: category)

        return VStack(spacing: 8) {
            ForEach(libraryScripts, id: \.name) { libraryScript in
                LibraryScriptRow(
                    libraryScript: libraryScript,
                    isInstalled: false,
                    isEnabled: false,
                    categoryColor: colorForCategory(category),
                    isLocked: true,
                    onToggle: { _ in },
                    onLockedTap: {
                        proUpsellFeature = proFeatureForCategory(category)
                    }
                )
            }
        }
    }

    /// Map a script category to its corresponding ProFeature for upsell.
    private func proFeatureForCategory(_ category: ScriptLibrary.ScriptCategory) -> ProFeature {
        switch category {
        case .developer: .codingScripts
        case .designer: .imageScripts
        case .powerUser: .advancedScripts
        case .organization: .organizationScripts
        case .universal: .codingScripts // Fallback (universal is free, shouldn't reach here)
        }
    }

    /// Small Pro lock badge used inline.
    private var proBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10))
            Text("Buy once")
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(Color.saneAccent)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.saneAccent.opacity(0.15))
        .clipShape(Capsule())
    }

    /// Handle toggle: add script if enabling and not installed, or toggle existing
    private func handleScriptToggle(libraryScript: ScriptLibrary.LibraryScript, installedScript _: Script?, enable: Bool) {
        if enable, libraryScript.category != .universal, !licenseService.isPro {
            proUpsellFeature = proFeatureForCategory(libraryScript.category)
            return
        }
        scriptStore.setLibraryScript(libraryScript, isEnabled: enable)
    }

    /// Enable or disable all scripts in a category
    private func toggleAllScripts(in category: ScriptLibrary.ScriptCategory, enable: Bool) {
        if enable, category != .universal, !licenseService.isPro {
            proUpsellFeature = proFeatureForCategory(category)
            return
        }
        scriptStore.setLibraryScripts(ScriptLibrary.availableScripts(for: category), isEnabled: enable)
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "cursorarrow.click.2")
                .font(.system(size: 56))
                .foregroundStyle(Color.saneAccent)

            Text("Welcome to SaneClick")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(.white)

            Text(emptyStateBody)
                .font(.body)
                .foregroundStyle(Color.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)

            Button {
                showLibrary = true
            } label: {
                Label("Browse Library", systemImage: "books.vertical.fill")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .tint(.saneAccent)
            .controlSize(.large)

            #if APP_STORE
                if !licenseService.isPro {
                    Button {
                        proUpsellFeature = .organizationScripts
                    } label: {
                        Label("Buy SaneClick — \(licenseService.displayPriceLabel)", systemImage: "lock.open.fill")
                            .font(.headline)
                    }
                    .buttonStyle(.bordered)
                    .tint(.saneAccent)
                    .controlSize(.large)
                }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func scriptsForCategory(_ category: ScriptLibrary.ScriptCategory) -> [Script] {
        ActionCatalog.libraryScripts(in: category, from: scriptStore.scripts)
    }

    private var customScripts: [Script] {
        ActionCatalog.customScripts(from: scriptStore.scripts)
    }

    private var librarySubtitle: String {
        #if APP_STORE
            "\(ScriptLibrary.availableAllScripts.count) built-in Finder actions"
        #else
            "\(ScriptLibrary.availableAllScripts.count) ready-to-use actions"
        #endif
    }

    private var monitoredFolderSubtitle: String {
        let count = monitoredFolderService.monitoredFolderCount
        return count == 0 ? "Choose Finder folders" : "\(count) monitored folder\(count == 1 ? "" : "s")"
    }

    private var customActionsSubtitle: String {
        let count = customScripts.count
        return count == 1 ? "1 custom action" : "\(count) custom actions"
    }

    private var emptyStateBody: String {
        "Choose actions from the library, then add monitored folders in Settings so they appear in Finder."
    }

    private var monitoredFoldersNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add at least one monitored folder in Settings before testing actions in Finder.")
                .font(.system(size: 13))
                .foregroundStyle(.white)

            Button("Open Settings") {
                openSettingsWindow()
            }
            .buttonStyle(.borderedProminent)
            .tint(.saneAccent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.saneCarbon))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.saneSmoke, lineWidth: 1))
    }

    private func openSettingsWindow() {
        SettingsActionStorage.shared.showSettings()
    }

    private func toggleScript(_ script: Script) {
        var updated = script
        updated.isEnabled.toggle()
        scriptStore.updateScript(updated)
    }
}

// MARK: - Library Script Row

/// Shows a library script with toggle - auto-adds when enabled, removes when disabled
struct LibraryScriptRow: View {
    let libraryScript: ScriptLibrary.LibraryScript
    let isInstalled: Bool
    let isEnabled: Bool
    let categoryColor: Color
    var isLocked: Bool = false
    let onToggle: (Bool) -> Void // Pass new state: true = enable (add if needed), false = disable
    var onLockedTap: (() -> Void)?

    @State private var isHovered = false

    /// Success green for enabled state
    private let successGreen = Color(red: 0.13, green: 0.77, blue: 0.37)

    var body: some View {
        let rowContent = HStack(spacing: 14) {
            // Icon - keep script identity visible for locked Pro rows
            Image(systemName: libraryScript.icon)
                .font(.title3)
                .foregroundStyle(isLocked ? categoryColor : (isEnabled ? successGreen : Color.white.opacity(0.9)))
                .frame(width: 36, height: 36)
                .background(isLocked ? categoryColor.opacity(0.15) : (isEnabled ? successGreen.opacity(0.15) : Color.saneSmoke))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            // Name and description
            VStack(alignment: .leading, spacing: 2) {
                Text(libraryScript.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)

                Text(libraryScript.description)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isLocked {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11))
                    Text("Buy once")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color.saneAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.saneAccent.opacity(0.15))
                .clipShape(Capsule())
            } else {
                // Always show toggle - consistent UI for all scripts
                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { newValue in onToggle(newValue) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(successGreen)
                .accessibilityLabel("Toggle \(libraryScript.name)")
                .accessibilityIdentifier("toggle-\(libraryScript.name)")
            }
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

        return Group {
            if isLocked, let onLockedTap {
                Button(action: onLockedTap) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(isLocked ? .isButton : [])
        .accessibilityHint(isLocked ? "Shows what is included with SaneClick" : "")
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

#Preview {
    ContentView(licenseService: contentPreviewLicenseService())
        .environment(ScriptStore.shared)
        .environment(MonitoredFolderService.shared)
}

@MainActor
private func contentPreviewLicenseService() -> LicenseService {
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
