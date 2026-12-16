import SaneUI
import SwiftUI

/// Browse and install scripts from the curated library
/// Mirrors ContentView design: categories as sections, toggle-based UI
struct ScriptLibraryView: View {
    var licenseService: LicenseService
    @Environment(ScriptStore.self) private var scriptStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var expandedCategories: Set<ScriptLibrary.ScriptCategory> = []
    @State private var showAllSection = false // "All" section expanded
    @State private var proUpsellFeature: ProFeature?

    /// Success green for enabled state
    private let successGreen = Color(red: 0.13, green: 0.77, blue: 0.37)

    var body: some View {
        VStack(spacing: 0) {
            // Header with Enable All button
            header

            Divider()

            // Search bar
            searchBar

            Divider()

            // All categories as sections
            ScrollView {
                VStack(spacing: 16) {
                    if searchText.isEmpty {
                        allSection
                    }
                    let categories = ScriptLibrary.availableCategories.filter {
                        searchText.isEmpty || !filteredScripts(for: $0).isEmpty
                    }
                    if categories.isEmpty {
                        Text("No matching actions")
                            .font(.body)
                    }
                    ForEach(categories, id: \.self) { category in
                        categorySection(category)
                    }
                }
                .padding(24)
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .background(Color.saneNavy.opacity(0.3))
        .sheet(item: $proUpsellFeature) { feature in
            ProUpsellView(feature: feature, licenseService: licenseService)
                .preferredColorScheme(.dark)
        }
        .onAppear {
            scriptStore.loadIfNeeded()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Script Library")
                    .font(.title2)
                    .fontWeight(.bold)

                let totalEnabled = enabledCount(for: nil)
                let totalAvailable = ScriptLibrary.availableAllScripts.count
                HStack(spacing: 4) {
                    Text("\(totalEnabled)")
                        .foregroundStyle(totalEnabled > 0 ? successGreen : Color.white.opacity(0.9))
                    Text("of \(totalAvailable) enabled")
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                .font(.subheadline)
            }

            Spacer()

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(.saneAccentDeep)
        }
        .padding()
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.9))
            TextField("Search scripts...", text: $searchText)
                .textFieldStyle(.plain)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color.saneCarbon)
    }

    // MARK: - All Section

    private var allSection: some View {
        let allScripts = filteredAllScripts
        let totalEnabled = enabledCount(for: nil)
        let totalAvailable = actionableAllScripts.count
        let allEnabled = totalEnabled == totalAvailable && totalAvailable > 0

        return VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                // Collapse/expand button
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showAllSection.toggle()
                        // Collapse all categories when showing "All"
                        if showAllSection {
                            expandedCategories.removeAll()
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .rotationEffect(.degrees(showAllSection ? 90 : 0))
                            .foregroundStyle(Color.white.opacity(0.9))

                        Image(systemName: "square.grid.2x2.fill")
                            .font(.title2)
                            .foregroundStyle(Color.saneAccent)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("All Scripts")
                                .font(.headline)
                                .foregroundStyle(.white)

                            HStack(spacing: 4) {
                                Text("\(totalEnabled)")
                                    .foregroundStyle(totalEnabled > 0 ? successGreen : Color.white.opacity(0.9))
                                Text("of \(totalAvailable) enabled")
                                    .foregroundStyle(Color.white.opacity(0.9))
                            }
                            .font(.system(size: 13))
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                // Enable All toggle
                VStack(alignment: .trailing, spacing: 2) {
                    Toggle("", isOn: Binding(
                        get: { allEnabled },
                        set: { enableAll in
                            toggleAllLibrary(enable: enableAll)
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(Color.saneAccent)
                    .accessibilityLabel(allEnabled ? "All On Scripts" : "Enable All Scripts")
                    .accessibilityIdentifier("enable-all-scripts")

                    Text(allEnabled ? "All On" : "Enable All")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
            }

            // Scripts list (collapsible)
            if showAllSection, !allScripts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(allScripts, id: \.name) { libraryScript in
                        let installedScript = installedLibraryScripts.first { $0.name == libraryScript.name }
                        let isEnabled = installedScript?.isEnabled ?? false
                        let categoryColor = colorForCategory(libraryScript.category)

                        LibraryScriptRow(
                            libraryScript: libraryScript,
                            isInstalled: installedScript != nil,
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
            } else if showAllSection, allScripts.isEmpty, !searchText.isEmpty {
                Text("No matching scripts")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .padding(.leading, 44)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.saneCarbon)
        }
    }

    private var filteredAllScripts: [ScriptLibrary.LibraryScript] {
        let scripts = actionableAllScripts
        if searchText.isEmpty {
            return scripts
        }

        return scripts.filter { script in
            script.name.localizedCaseInsensitiveContains(searchText) ||
                script.description.localizedCaseInsensitiveContains(searchText)
        }
    }

    // MARK: - Category Section

    private func categorySection(_ category: ScriptLibrary.ScriptCategory) -> some View {
        let categoryColor = colorForCategory(category)
        let libraryScripts = filteredScripts(for: category)
        let enabledInCategory = enabledCount(for: category)
        let totalInCategory = ScriptLibrary.availableScripts(for: category).count
        let allCategoryEnabled = enabledInCategory == totalInCategory && totalInCategory > 0
        let isExpanded = !searchText.isEmpty || expandedCategories.contains(category)
        let isProCategory = category != .universal
        let isLocked = isProCategory && !licenseService.isPro

        return VStack(alignment: .leading, spacing: 12) {
            // Category header
            HStack {
                // Collapse/expand button
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if isExpanded {
                            expandedCategories.remove(category)
                        } else {
                            expandedCategories.insert(category)
                            showAllSection = false // Collapse "All" when expanding a category
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .opacity(searchText.isEmpty ? 1 : 0)
                            .foregroundStyle(Color.white.opacity(0.9))

                        Image(systemName: category.icon)
                            .font(.title2)
                            .foregroundStyle(categoryColor)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(category.rawValue)
                                    .font(.headline)
                                    .foregroundStyle(.white)

                                if isLocked {
                                    HStack(spacing: 4) {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 9))
                                        Text("Buy once")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    .foregroundStyle(Color.saneAccent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.saneAccent.opacity(0.15))
                                    .clipShape(Capsule())
                                }
                            }

                            if isLocked {
                                Text("\(totalInCategory) scripts included with SaneClick")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.white.opacity(0.9))
                            } else {
                                HStack(spacing: 4) {
                                    Text("\(enabledInCategory)")
                                        .foregroundStyle(enabledInCategory > 0 ? successGreen : Color.white.opacity(0.9))
                                    Text("of \(totalInCategory) enabled")
                                        .foregroundStyle(Color.white.opacity(0.9))
                                }
                                .font(.system(size: 13))
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(!searchText.isEmpty)

                Spacer()

                if isLocked {
                    // Unlock CTA for Pro categories
                    Button {
                        proUpsellFeature = proFeatureForCategory(category)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 11))
                            Text("Buy SaneClick — \(licenseService.displayPriceLabel)")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.saneAccentDeep)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else if searchText.isEmpty {
                    // Enable All toggle for this category
                    VStack(alignment: .trailing, spacing: 2) {
                        Toggle("", isOn: Binding(
                            get: { allCategoryEnabled },
                            set: { enableAll in
                                toggleAllScripts(in: category, enable: enableAll)
                            }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(categoryColor)
                        .accessibilityLabel(allCategoryEnabled ? "All On \(category.rawValue)" : "Enable All \(category.rawValue)")
                        .accessibilityIdentifier("library-enable-all-\(category.rawValue)")

                        Text(allCategoryEnabled ? "All On" : "Enable All")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                }
            }

            // Scripts list (collapsible) — always show for free categories, Pro shows teaser
            if isExpanded, !libraryScripts.isEmpty {
                if isLocked {
                    // Show the actual scripts so users can see what Pro includes
                    VStack(spacing: 8) {
                        ForEach(libraryScripts, id: \.name) { libraryScript in
                            LibraryScriptRow(
                                libraryScript: libraryScript,
                                isInstalled: false,
                                isEnabled: false,
                                categoryColor: categoryColor,
                                isLocked: true,
                                onToggle: { _ in },
                                onLockedTap: {
                                    proUpsellFeature = proFeatureForCategory(category)
                                }
                            )
                        }

                        HStack {
                            Text("\(totalInCategory) scripts included with SaneClick")
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.9))

                            Spacer()

                            Button {
                                proUpsellFeature = proFeatureForCategory(category)
                            } label: {
                                Label("Buy SaneClick — \(licenseService.displayPriceLabel)", systemImage: "lock.fill")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.saneAccentDeep)
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(libraryScripts, id: \.name) { libraryScript in
                            let installedScript = installedLibraryScripts.first { $0.name == libraryScript.name }
                            let isEnabled = installedScript?.isEnabled ?? false

                            LibraryScriptRow(
                                libraryScript: libraryScript,
                                isInstalled: installedScript != nil,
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
            } else if isExpanded, libraryScripts.isEmpty, !searchText.isEmpty {
                Text("No matching scripts")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .padding(.leading, 44)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.saneCarbon)
        }
    }

    // MARK: - Helpers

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

    private func filteredScripts(for category: ScriptLibrary.ScriptCategory) -> [ScriptLibrary.LibraryScript] {
        let categoryScripts = ScriptLibrary.availableScripts(for: category)

        if searchText.isEmpty {
            return categoryScripts
        }

        return categoryScripts.filter { script in
            script.name.localizedCaseInsensitiveContains(searchText) ||
                script.description.localizedCaseInsensitiveContains(searchText)
        }
    }

    private var installedLibraryScripts: [Script] {
        ScriptLibrary.availableCategories.flatMap {
            ActionCatalog.libraryScripts(in: $0, from: scriptStore.scripts)
        }
    }

    private func enabledCount(for category: ScriptLibrary.ScriptCategory?) -> Int {
        let libraryScriptNames: Set<String> = if let category {
            Set(ScriptLibrary.availableScripts(for: category).map(\.name))
        } else {
            Set(actionableAllScripts.map(\.name))
        }

        let enabledNames = Set(installedLibraryScripts.compactMap { script in
            libraryScriptNames.contains(script.name) && script.isEnabled
                ? script.name
                : nil
        })
        return enabledNames.count
    }

    private func handleScriptToggle(libraryScript: ScriptLibrary.LibraryScript, installedScript _: Script?, enable: Bool) {
        if enable {
            // Gate non-Essentials scripts behind Pro
            if libraryScript.category != .universal, !licenseService.isPro {
                proUpsellFeature = proFeatureForCategory(libraryScript.category)
                return
            }
        }
        scriptStore.setLibraryScript(libraryScript, isEnabled: enable)
    }

    private func toggleAllScripts(in category: ScriptLibrary.ScriptCategory, enable: Bool) {
        // Gate enabling Pro categories behind Pro
        if enable, category != .universal, !licenseService.isPro {
            proUpsellFeature = proFeatureForCategory(category)
            return
        }
        scriptStore.setLibraryScripts(ScriptLibrary.availableScripts(for: category), isEnabled: enable)
    }

    private func toggleAllLibrary(enable: Bool) {
        // When enabling all — only enable Essentials for free users
        if enable, !licenseService.isPro {
            scriptStore.setLibraryScripts(ScriptLibrary.availableScripts(for: .universal), isEnabled: true)
            proUpsellFeature = .codingScripts
            return
        }
        scriptStore.setLibraryScripts(actionableAllScripts, isEnabled: enable)
    }

    private var actionableAllScripts: [ScriptLibrary.LibraryScript] {
        licenseService.isPro ? ScriptLibrary.availableAllScripts : ScriptLibrary.availableScripts(for: .universal)
    }

    private func proFeatureForCategory(_ category: ScriptLibrary.ScriptCategory) -> ProFeature {
        switch category {
        case .developer: .codingScripts
        case .designer: .imageScripts
        case .powerUser: .advancedScripts
        case .organization: .organizationScripts
        case .universal: .codingScripts // Fallback
        }
    }
}

#Preview {
    ScriptLibraryView(licenseService: scriptLibraryPreviewLicenseService())
    .environment(ScriptStore.shared)
}

@MainActor
private func scriptLibraryPreviewLicenseService() -> LicenseService {
    #if APP_STORE
        LicenseService(
            appName: "SaneClick",
            purchaseBackend: .appStore(productID: "com.saneclick.app.pro.actions.v4")
        )
    #else
        LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            directCopy: LicenseService.DirectCopy.saneClick
        )
    #endif
}
