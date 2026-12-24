import AppKit
import Foundation
@testable import SaneClick
import Testing

struct ScriptLibraryTests {
    // MARK: - Library Content Tests

    @Test("All library scripts have valid content")
    func allScriptsHaveContent() {
        for script in ScriptLibrary.allScripts {
            #expect(!script.name.isEmpty, "Script name should not be empty")
            #expect(!script.content.isEmpty, "Script \(script.name) should have content")
            #expect(!script.icon.isEmpty, "Script \(script.name) should have an icon")
            #expect(!script.description.isEmpty, "Script \(script.name) should have a description")
        }
    }

    @Test("Library has 50+ scripts")
    func libraryHasManyScripts() {
        let count = ScriptLibrary.allScripts.count
        #expect(count >= 50, "Library should have at least 50 scripts, has \(count)")
    }

    @Test("All categories have scripts")
    func allCategoriesHaveScripts() {
        for category in ScriptLibrary.ScriptCategory.allCases {
            let scripts = ScriptLibrary.scripts(for: category)
            #expect(!scripts.isEmpty, "Category \(category.rawValue) should have scripts")
        }
    }

    @Test("Categories have icons and descriptions")
    func categoriesHaveMetadata() {
        for category in ScriptLibrary.ScriptCategory.allCases {
            #expect(!category.icon.isEmpty, "Category \(category.rawValue) should have an icon")
            #expect(!category.description.isEmpty, "Category \(category.rawValue) should have a description")
        }
    }

    @Test("Library and category icons map to valid SF Symbols")
    func iconsUseValidSFSymbols() {
        for script in ScriptLibrary.allScripts {
            let image = NSImage(systemSymbolName: script.icon, accessibilityDescription: script.name)
            #expect(image != nil, "Script \(script.name) uses invalid SF Symbol \(script.icon)")
        }

        for category in ScriptLibrary.ScriptCategory.allCases {
            let image = NSImage(systemSymbolName: category.icon, accessibilityDescription: category.rawValue)
            #expect(image != nil, "Category \(category.rawValue) uses invalid SF Symbol \(category.icon)")
        }
    }

    @Test("Library scripts can be converted to Script model")
    func scriptsCanBeConverted() {
        for libraryScript in ScriptLibrary.allScripts {
            let script = libraryScript.toScript()
            #expect(script.name == libraryScript.name)
            #expect(script.type == libraryScript.type)
            #expect(script.content == libraryScript.content)
            #expect(script.icon == libraryScript.icon)
            #expect(script.appliesTo == libraryScript.appliesTo)
            #expect(script.fileExtensions == libraryScript.fileExtensions)
        }
    }

    // MARK: - Category Tests

    @Test("Universal category has essential scripts")
    func universalHasEssentials() {
        let scripts = ScriptLibrary.universalScripts
        let names = scripts.map(\.name)

        #expect(names.contains("Copy Path"), "Should have Copy Path script")
        #expect(names.contains("Open in Terminal"), "Should have Open in Terminal script")
    }

    @Test("Developer category has dev tools")
    func developerHasDevTools() {
        let scripts = ScriptLibrary.developerScripts
        let names = scripts.map(\.name)

        #expect(names.contains("Git Init"), "Should have Git Init script")
        #expect(names.contains("Open in VS Code"), "Should have Open in VS Code script")
    }

    @Test("Background server detaches standard streams")
    func backgroundServerDetachesStandardStreams() throws {
        let script = try #require(
            ScriptLibrary.developerScripts.first { $0.name == "Start Python Server" }
        )

        #expect(script.content.contains("</dev/null"))
        #expect(script.content.contains(">/dev/null 2>&1"))
    }

    @Test("Designer category has image tools")
    func designerHasImageTools() {
        let scripts = ScriptLibrary.designerScripts
        let names = scripts.map(\.name)

        #expect(names.contains("Convert to PNG"), "Should have Convert to PNG script")
        #expect(names.contains("Resize 50%"), "Should have Resize script")
    }

    @Test("Power user category has advanced tools")
    func powerUserHasAdvancedTools() {
        let scripts = ScriptLibrary.powerUserScripts
        let names = scripts.map(\.name)

        #expect(names.contains("SHA256 Hash"), "Should have hash script")
        #expect(names.contains("Compress to ZIP"), "Should have compress script")
        #expect(names.contains("Create SHA256 File"), "Should have checksum file script")
        #expect(names.contains("Extract TAR.GZ Here"), "Should have tar.gz extract script")
    }

    @Test("Organization category has file management")
    func organizationHasFileManagement() {
        let scripts = ScriptLibrary.organizationScripts
        let names = scripts.map(\.name)

        #expect(names.contains("Flatten Folder"), "Should have flatten folder script")
        #expect(names.contains("Organize by Extension"), "Should have organize script")
        #expect(names.contains("Remove Empty Folders"), "Should have empty folder cleanup script")
    }

    // MARK: - Script Content Validation

    @Test("Bash scripts use proper arguments")
    func bashScriptsUseArguments() {
        // Native-runtime actions (OCR/PDF/copy-path variants) run through the
        // native executor on both builds; their `.bash` content is an inert,
        // never-executed placeholder, so it does not reference shell arguments.
        let bashScripts = ScriptLibrary.allScripts.filter { script in
            guard script.type == .bash else { return false }
            if let action = AppStoreNativeAction(rawValue: script.name), action.requiresNativeRuntime {
                return false
            }
            return true
        }

        for script in bashScripts {
            // Most bash scripts should reference $@ or $1
            let usesArgs = script.content.contains("$@") ||
                script.content.contains("$1") ||
                script.content.contains("\"$") ||
                script.content.contains("argv")
            #expect(usesArgs, "Bash script \(script.name) should use file arguments")
        }
    }

    @Test("AppleScript scripts have proper structure")
    func appleScriptsHaveStructure() {
        let appleScripts = ScriptLibrary.allScripts.filter { $0.type == .applescript }

        for script in appleScripts {
            // AppleScript should reference argv or tell application
            let hasStructure = script.content.contains("argv") ||
                script.content.contains("tell application") ||
                script.content.contains("tell app")
            #expect(hasStructure, "AppleScript \(script.name) should have proper structure")
        }
    }
}

// MARK: - Execution Request Tests

struct ExecutionRequestTests {
    @Test("ExecutionRequest is Codable")
    func requestIsCodable() throws {
        let original = ExecutionRequest(
            scriptId: UUID(),
            paths: ["/path/to/file1.txt", "/path/to/file2.txt"],
            timestamp: Date()
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ExecutionRequest.self, from: data)

        #expect(decoded.scriptId == original.scriptId)
        #expect(decoded.paths == original.paths)
    }

    @Test("ExecutionRequest handles empty paths")
    func requestHandlesEmptyPaths() throws {
        let request = ExecutionRequest(
            scriptId: UUID(),
            paths: [],
            timestamp: Date()
        )

        let data = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(ExecutionRequest.self, from: data)

        #expect(decoded.paths.isEmpty)
    }

    @Test("ExecutionRequest handles special characters in paths")
    func requestHandlesSpecialChars() throws {
        let paths = [
            "/Users/test/file with spaces.txt",
            "/Users/test/résumé.pdf",
            "/Users/test/日本語.txt"
        ]

        let request = ExecutionRequest(
            scriptId: UUID(),
            paths: paths,
            timestamp: Date()
        )

        let data = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(ExecutionRequest.self, from: data)

        #expect(decoded.paths == paths)
    }
}

// MARK: - Onboarding State Tests

struct OnboardingStateTests {
    private let onboardingKey = "hasSeenWelcome"

    @Test("Hosted tests never join the user’s preferences or Finder group")
    func hostedTestsCannotShareFinderSettingsOrFiles() throws {
        let session = try #require(SaneClickTestSession.current)
        #expect(AppPreferences.defaults !== UserDefaults.standard)
        #expect(AppPreferences.defaults === session.app)
        #expect(SaneClickSharedDefaults.userDefaults === session.group)
        #expect(session.group !== session.app)
        #expect(session.directory.lastPathComponent.hasPrefix("com.saneclick.testing."))
        #expect(FileManager.default.fileExists(atPath: session.directory.path))
        let key = "probe-" + UUID().uuidString
        defer { session.app.removeObject(forKey: key) }
        session.app.set(true, forKey: key)
        #expect(AppPreferences.defaults.bool(forKey: key))
        #expect(session.group.object(forKey: key) == nil)
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test("Onboarding welcome state can be toggled and reset")
    func onboardingStateManagement() {
        // Reset to known state: first launch should need onboarding.
        AppPreferences.defaults.removeObject(forKey: onboardingKey)
        #expect(AppPreferences.defaults.bool(forKey: onboardingKey) == false)

        // Mark welcome as seen.
        AppPreferences.defaults.set(true, forKey: onboardingKey)
        #expect(AppPreferences.defaults.bool(forKey: onboardingKey) == true)

        // Reset again to first-launch state.
        AppPreferences.defaults.removeObject(forKey: onboardingKey)
        #expect(AppPreferences.defaults.bool(forKey: onboardingKey) == false)
    }
}

struct WelcomeGateStateTests {
    @Test("Returning users do not re-open the welcome gate")
    func returningUsersDoNotReopenWelcomeGate() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: WelcomeGateState.hasSeenWelcomeKey)

        #expect(WelcomeGateState.initialPresentation(defaults: defaults) == false)
        #expect(WelcomeGateState.reconcile(isPresented: true, defaults: defaults) == false)
    }

    @Test("Legacy completed onboarding key suppresses the welcome gate")
    func legacyCompletedOnboardingSuppressesWelcomeGate() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: WelcomeGateState.hasCompletedOnboardingKey)

        #expect(WelcomeGateState.hasSeenWelcome(defaults: defaults) == true)
        #expect(WelcomeGateState.initialPresentation(defaults: defaults) == false)
    }

    @Test("Dismissing the welcome gate marks onboarding complete")
    func dismissingWelcomeGateMarksOnboardingComplete() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(WelcomeGateState.initialPresentation(defaults: defaults) == true)

        WelcomeGateState.markSeen(defaults: defaults)

        #expect(WelcomeGateState.hasSeenWelcome(defaults: defaults) == true)
        #expect(defaults.bool(forKey: WelcomeGateState.hasCompletedOnboardingKey) == true)
        #expect(WelcomeGateState.reconcile(isPresented: true, defaults: defaults) == false)
    }

    @Test("Completed onboarding purges restored welcome sheet keys")
    func completedOnboardingPurgesRestoredWelcomeSheetKeys() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: WelcomeGateState.hasSeenWelcomeKey)
        defaults.set("frame", forKey: "NSWindow Frame SwiftUI.ModifiedContent<SaneUI.WelcomeGateView>.SheetPresentationModifier")
        defaults.set("split", forKey: "NSSplitView Subview Frames SwiftUI.ModifiedContent<SaneClick.WelcomeView>.SheetPresentationModifier")
        defaults.set("keep", forKey: "NSWindow Frame main-AppWindow-1")

        let removedCount = WelcomeGateState.purgeRestoredSheetState(defaults: defaults)

        #expect(removedCount == 2)
        #expect(defaults.object(forKey: "NSWindow Frame SwiftUI.ModifiedContent<SaneUI.WelcomeGateView>.SheetPresentationModifier") == nil)
        #expect(defaults.object(forKey: "NSSplitView Subview Frames SwiftUI.ModifiedContent<SaneClick.WelcomeView>.SheetPresentationModifier") == nil)
        #expect(defaults.string(forKey: "NSWindow Frame main-AppWindow-1") == "keep")
    }
}

struct ActionCatalogTests {
    @Test("Custom actions are separated from built-in library actions")
    func customActionsAreSeparatedFromLibraryActions() throws {
        let builtIn = try #require(ScriptLibrary.allScripts.first).toScript()
        let custom = Script(name: "Zip And Upload", content: "echo custom", icon: "shippingbox")

        let customScripts = ActionCatalog.customScripts(from: [builtIn, custom])

        #expect(customScripts == [custom])
    }

    @Test("Custom action with built-in name stays custom")
    func customActionWithBuiltInNameStaysCustom() throws {
        let libraryScript = try #require(ScriptLibrary.universalScripts.first)
        let custom = Script(name: libraryScript.name, content: "echo customer-owned")

        #expect(ActionCatalog.libraryScripts(in: .universal, from: [custom]).isEmpty)
        #expect(ActionCatalog.customScripts(from: [custom]) == [custom])
    }

    @Test("Enabled same-name custom action does not enable a disabled library action")
    func enabledCustomActionDoesNotEnableLibraryAction() throws {
        let libraryScript = try #require(ScriptLibrary.universalScripts.first)
        var builtIn = libraryScript.toScript()
        builtIn.isEnabled = false
        var custom = Script(name: libraryScript.name, content: "echo customer-owned")
        custom.isEnabled = true

        for scripts in [[custom, builtIn], [builtIn, custom]] {
            let installed = ActionCatalog.libraryScripts(in: .universal, from: scripts)
            #expect(installed == [builtIn])
            #expect(installed.filter(\.isEnabled).isEmpty)
            #expect(ActionCatalog.customScripts(from: scripts) == [custom])
        }
    }

    @Test("Legacy built-in records remain library actions after content updates")
    func legacyBuiltInRecordsRemainLibraryActionsAfterContentUpdates() throws {
        let libraryScript = try #require(ScriptLibrary.libraryScript(named: "Copy Path"))
        let legacyBuiltIn = Script(
            name: libraryScript.name,
            type: libraryScript.type,
            content: #"echo -n "$@" | pbcopy"#,
            icon: libraryScript.icon,
            appliesTo: libraryScript.appliesTo
        )
        let sameNameCustom = Script(
            name: libraryScript.name,
            type: libraryScript.type,
            content: "echo customer-owned action",
            icon: libraryScript.icon,
            appliesTo: libraryScript.appliesTo
        )

        #expect(ActionCatalog.libraryScripts(in: .universal, from: [legacyBuiltIn]).count == 1)
        #expect(ActionCatalog.customScripts(from: [sameNameCustom]) == [sameNameCustom])
    }

    @Test("Category scripts only include matching built-in actions")
    func categoryScriptsOnlyIncludeMatchingBuiltIns() throws {
        let universalScript = try #require(ScriptLibrary.universalScripts.first).toScript()
        let organizationScript = try #require(ScriptLibrary.organizationScripts.first).toScript()
        let customScript = Script(name: "My Special Action", content: "echo custom")

        let universalScripts = ActionCatalog.libraryScripts(
            in: .universal,
            from: [universalScript, organizationScript, customScript]
        )

        #expect(universalScripts == [universalScript])
    }

    @Test("Category scripts are deduplicated by library action name")
    func categoryScriptsAreDeduplicatedByLibraryActionName() throws {
        let libraryScript = try #require(ScriptLibrary.universalScripts.first)
        var disabledDuplicate = libraryScript.toScript()
        disabledDuplicate.isEnabled = false
        var enabledDuplicate = libraryScript.toScript()
        enabledDuplicate.isEnabled = true

        let universalScripts = ActionCatalog.libraryScripts(
            in: .universal,
            from: [disabledDuplicate, enabledDuplicate]
        )

        #expect(universalScripts.count == 1)
        #expect(universalScripts.first?.name == libraryScript.name)
        #expect(universalScripts.first?.isEnabled == true)
    }
}

struct SaneClickSharedDefaultsTests {
    @Test("Open main window footer item defaults to enabled")
    func openMainWindowFooterItemDefaultsToEnabled() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        SaneClickSharedDefaults.registerDefaults(in: defaults)

        #expect(SaneClickSharedDefaults.showOpenMainWindowMenuItem(in: defaults) == true)
    }

    @Test("Open main window footer item respects saved value")
    func openMainWindowFooterItemRespectsSavedValue() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(false, forKey: SaneClickSharedDefaults.showOpenMainWindowMenuItemKey)

        #expect(SaneClickSharedDefaults.showOpenMainWindowMenuItem(in: defaults) == false)
    }

    @Test("Group actions into folders defaults to enabled")
    func foldersInRightClickMenuDefaultsToEnabled() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        SaneClickSharedDefaults.registerDefaults(in: defaults)

        #expect(SaneClickSharedDefaults.foldersInRightClickMenu(in: defaults) == true)
    }

    @Test("Group actions into folders respects saved value")
    func foldersInRightClickMenuRespectsSavedValue() {
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Failed to create isolated defaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(false, forKey: SaneClickSharedDefaults.foldersInRightClickMenuKey)

        #expect(SaneClickSharedDefaults.foldersInRightClickMenu(in: defaults) == false)
    }
}

struct RightClickMenuGroupingTests {
    private let catA = UUID()
    private let catB = UUID()
    private let catC = UUID()

    @Test("Folders appear in category order and skip empty categories")
    func foldersInCategoryOrderSkippingEmpty() {
        // catA has scripts, catB is empty (no scripts), catC has scripts.
        let result = RightClickMenuGrouping.group(
            categoryIds: [catA, catC, catA],
            orderedCategoryIds: [catA, catB, catC]
        )

        #expect(result.folders.map(\.categoryId) == [catA, catC])
        #expect(result.looseIndices.isEmpty)
    }

    @Test("Script indices are preserved within a folder")
    func scriptIndicesPreservedWithinFolder() {
        let result = RightClickMenuGrouping.group(
            categoryIds: [catA, catB, catA, catB],
            orderedCategoryIds: [catA, catB]
        )

        let folderA = result.folders.first { $0.categoryId == catA }
        let folderB = result.folders.first { $0.categoryId == catB }
        #expect(folderA?.scriptIndices == [0, 2])
        #expect(folderB?.scriptIndices == [1, 3])
    }

    @Test("Uncategorized and unknown-category scripts are loose, in original order")
    func uncategorizedScriptsAreLoose() {
        let unknown = UUID()
        let result = RightClickMenuGrouping.group(
            categoryIds: [nil, catA, unknown, nil],
            orderedCategoryIds: [catA]
        )

        #expect(result.folders.map(\.categoryId) == [catA])
        #expect(result.folders.first?.scriptIndices == [1])
        // index 0 (nil), index 2 (unknown category), index 3 (nil) all loose, in order.
        #expect(result.looseIndices == [0, 2, 3])
    }

    @Test("Every original index appears exactly once across folders and loose")
    func everyIndexAccountedForExactlyOnce() {
        let categoryIds: [UUID?] = [catA, nil, catB, catA, nil, catC]
        let result = RightClickMenuGrouping.group(
            categoryIds: categoryIds,
            orderedCategoryIds: [catA, catB, catC]
        )

        var seen = result.looseIndices
        for folder in result.folders {
            seen.append(contentsOf: folder.scriptIndices)
        }
        #expect(Set(seen) == Set(0 ..< categoryIds.count))
        #expect(seen.count == categoryIds.count)
    }
}

struct BuiltInMenuGroupingTests {
    private func assignment(library: String?, user: UUID? = nil) -> RightClickMenuGrouping.ScriptCategoryAssignment {
        RightClickMenuGrouping.ScriptCategoryAssignment(userCategoryId: user, libraryCategory: library)
    }

    @Test("Built-in actions group into submenus by libraryCategory in fixed order")
    func builtInsGroupByLibraryCategoryInOrder() {
        // One action per built-in category, supplied out of display order.
        let plan = RightClickMenuGrouping.menuPlan(
            assignments: [
                assignment(library: "Advanced"),
                assignment(library: "Essentials"),
                assignment(library: "Images & Media"),
                assignment(library: "Coding"),
                assignment(library: "Files & Folders")
            ],
            orderedUserCategories: []
        )

        #expect(plan.categories.map(\.title) == [
            "Essentials", "Files & Folders", "Images & Media", "Coding", "Advanced"
        ])
        #expect(plan.looseIndices.isEmpty)
        // Icons mirror ScriptLibrary.ScriptCategory.icon.
        let imagesAndMedia = plan.categories.first { $0.title == "Images & Media" }
        #expect(imagesAndMedia?.icon == "photo.on.rectangle.angled")
    }

    @Test("An image action set lands in Images & Media and is not dropped")
    func imageActionsLandInImagesAndMedia() throws {
        // Mirror the real applicable list for an image file selection.
        let assignments = [
            assignment(library: "Images & Media"), // Copy Text from Image
            assignment(library: "Images & Media"), // Save Text from Image
            assignment(library: "Images & Media"), // HEIC to JPEG
            assignment(library: "Essentials") // Copy Path (applies to all)
        ]

        let plan = RightClickMenuGrouping.menuPlan(assignments: assignments, orderedUserCategories: [])

        let images = try #require(plan.categories.first { $0.title == "Images & Media" })
        #expect(images.scriptIndices == [0, 1, 2])

        // Every applicable index is represented exactly once (nothing dropped).
        var seen = plan.looseIndices
        for category in plan.categories {
            seen.append(contentsOf: category.scriptIndices)
        }
        #expect(Set(seen) == Set(0 ..< assignments.count))
        #expect(seen.count == assignments.count)
    }

    @Test("User category wins over built-in libraryCategory and follows built-ins")
    func userCategoryWinsAndOrdersAfterBuiltIns() {
        let userCat = UUID()
        let assignments = [
            assignment(library: "Images & Media", user: userCat), // user category set -> goes to user folder
            assignment(library: "Essentials")
        ]

        let plan = RightClickMenuGrouping.menuPlan(
            assignments: assignments,
            orderedUserCategories: [(id: userCat, name: "My Stuff", icon: "folder")]
        )

        // Built-in (Essentials) first, then user category.
        #expect(plan.categories.map(\.title) == ["Essentials", "My Stuff"])
        #expect(plan.categories.first { $0.title == "My Stuff" }?.scriptIndices == [0])
        #expect(plan.categories.first { $0.title == "My Stuff" }?.userCategoryId == userCat)
    }

    @Test("Actions with neither category fall loose to top level")
    func uncategorizedActionsAreLoose() {
        let plan = RightClickMenuGrouping.menuPlan(
            assignments: [assignment(library: nil), assignment(library: "Essentials"), assignment(library: nil)],
            orderedUserCategories: []
        )

        #expect(plan.categories.map(\.title) == ["Essentials"])
        #expect(plan.looseIndices == [0, 2])
    }
}

struct ImagesAndMediaReorderTests {
    @Test("High-demand image actions lead the Images & Media library array")
    func highDemandActionsLeadCategory() {
        let names = ScriptLibrary.designerScripts.map(\.name)
        let leading = Array(names.prefix(6))

        #expect(leading == [
            "Copy Text from Image",
            "Save Text from Image",
            "HEIC to JPEG",
            "Combine Images into PDF",
            "Split PDF into Pages",
            "PDF to Images"
        ])
    }

    @Test("Reorder did not drop or duplicate any Images & Media action")
    func reorderPreservesAllActions() {
        let names = ScriptLibrary.designerScripts.map(\.name)
        #expect(Set(names).count == names.count, "No duplicate image actions")
        // Original convert/resize actions are still present.
        for expected in ["Convert to PNG", "Convert to JPEG", "Resize 50%", "Create @2x Copy"] {
            #expect(names.contains(expected), "\(expected) should still be in the library")
        }
    }
}

struct BasicProGatingInvarianceTests {
    @Test("Free/Pro split stays identity-based after libraryCategory + reorder")
    func freeProSplitIsIntact() throws {
        // Basic (free): a copy-path variant from Essentials.
        let copyFileURL = try #require(ScriptLibrary.libraryScript(named: "Copy as File URL")).toScript()
        #expect(ActionCatalog.isAvailableInBasic(copyFileURL) == true)

        // Pro: OCR + a PDF action are NOT available in basic.
        let copyText = try #require(ScriptLibrary.libraryScript(named: "Copy Text from Image")).toScript()
        #expect(ActionCatalog.isAvailableInBasic(copyText) == false)

        let pdfToImages = try #require(ScriptLibrary.libraryScript(named: "PDF to Images")).toScript()
        #expect(ActionCatalog.isAvailableInBasic(pdfToImages) == false)

        // libraryCategory must NOT be what the gate keys on: mutate it and the
        // verdict must not change (gating stays category/identity-based).
        var tampered = copyText
        tampered.libraryCategory = "Essentials"
        #expect(ActionCatalog.isAvailableInBasic(tampered) == false)
    }

    @Test("App Store basic/pro action counts are unchanged")
    func appStoreCountsUnchanged() {
        #expect(Set(AppStoreActionCatalog.basicActions).count == 13)
        #expect(Set(AppStoreActionCatalog.proActions).count == 24)
    }
}

struct MonitoredFoldersPrivacyScopeTests {
    private let home = URL(fileURLWithPath: "/Users/sane", isDirectory: true)

    @Test("Normal user folders are supported for monitoring")
    func normalUserFoldersAreSupported() {
        let documents = URL(fileURLWithPath: "/Users/sane/Documents/Projects", isDirectory: true)

        #expect(MonitoredFolders.isSupportedMonitoredFolder(documents, homeDirectory: home))
    }

    @Test("Direct builds seed common user folders when monitoring storage is missing")
    func directBuildsSeedCommonUserFoldersWhenStorageIsMissing() {
        #if APP_STORE
            #expect(MonitoredFolders.initialDefaultFolders(homeDirectory: home).isEmpty)
        #else
            let folders = MonitoredFolders.initialDefaultFolders(homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
            let paths = Set(folders.map(\.path))
            let homePath = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path

            #expect(paths.contains("\(homePath)/Desktop") || paths.contains("\(homePath)/Downloads") || paths.contains("\(homePath)/Pictures"))
            #expect(!paths.contains("\(homePath)/Library"))
        #endif
    }

    @Test("Library folders are rejected for monitoring")
    func libraryAppDataFoldersAreRejected() {
        let containerTemp = URL(
            fileURLWithPath: "/Users/sane/Library/Containers/com.saneclick.SaneClick/Data/tmp/SaneClick Screenshot Demo",
            isDirectory: true
        )
        let groupContainer = URL(
            fileURLWithPath: "/Users/sane/Library/Group Containers/M78L6FXD48.group.com.saneclick.app",
            isDirectory: true
        )
        let appSupport = URL(fileURLWithPath: "/Users/sane/Library/Application Support/BraveSoftware", isDirectory: true)
        let safari = URL(fileURLWithPath: "/Users/sane/Library/Safari", isDirectory: true)
        let applicationScripts = URL(fileURLWithPath: "/Users/sane/Library/Application Scripts", isDirectory: true)
        let genericNestedLibraryFolder = URL(fileURLWithPath: "/Users/sane/Library/Some Tool/Exports", isDirectory: true)

        #expect(!MonitoredFolders.isSupportedMonitoredFolder(containerTemp, homeDirectory: home))
        #expect(!MonitoredFolders.isSupportedMonitoredFolder(groupContainer, homeDirectory: home))
        #expect(!MonitoredFolders.isSupportedMonitoredFolder(appSupport, homeDirectory: home))
        #expect(!MonitoredFolders.isSupportedMonitoredFolder(safari, homeDirectory: home))
        #expect(!MonitoredFolders.isSupportedMonitoredFolder(applicationScripts, homeDirectory: home))
        #expect(!MonitoredFolders.isSupportedMonitoredFolder(genericNestedLibraryFolder, homeDirectory: home))
    }

    @Test("Adding app-data monitored folder fails before bookmark storage")
    func addingAppDataFolderFailsBeforeBookmarkStorage() throws {
        let containerTemp = URL(
            fileURLWithPath: "\(FileManager.default.homeDirectoryForCurrentUser.path)/Library/Containers/com.saneclick.SaneClick/Data/tmp",
            isDirectory: true
        )

        #expect(throws: MonitoredFolderError.self) {
            _ = try MonitoredFolders.addFolder(url: containerTemp, to: [])
        }
    }
}

struct AppPreferencesTests {
    @Test("Dock icon default stays hidden")
    func dockIconDefaultIsHidden() {
        #expect(AppPreferences.defaultShowDockIcon == false)
    }

    @Test("Hiding menu bar icon keeps Dock icon visible")
    func hidingMenuBarIconKeepsDockIconVisible() {
        let state = AppPreferences.visibilityState(settingMenuBarIcon: false, currentDockIcon: false)

        #expect(state.showMenuBarIcon == false)
        #expect(state.showDockIcon == true)
    }

    @Test("Hiding Dock icon keeps menu bar icon visible")
    func hidingDockIconKeepsMenuBarIconVisible() {
        let state = AppPreferences.visibilityState(settingDockIcon: false, currentMenuBarIcon: false)

        #expect(state.showMenuBarIcon == true)
        #expect(state.showDockIcon == false)
    }

    @Test("Launch repairs persisted hidden entry points")
    func launchRepairsPersistedHiddenEntryPoints() {
        let defaults = AppPreferences.defaults
        let originalMenu = defaults.object(forKey: AppPreferences.showMenuBarIconKey)
        let originalDock = defaults.object(forKey: AppPreferences.showDockIconKey)
        defer {
            restore(originalMenu, forKey: AppPreferences.showMenuBarIconKey)
            restore(originalDock, forKey: AppPreferences.showDockIconKey)
        }

        defaults.set(false, forKey: AppPreferences.showMenuBarIconKey)
        defaults.set(false, forKey: AppPreferences.showDockIconKey)

        let state = AppPreferences.repairHiddenEntryPoints()

        #expect(state.showMenuBarIcon == true)
        #expect(state.showDockIcon == false)
        #expect(AppPreferences.showMenuBarIcon == true)
        #expect(AppPreferences.showDockIcon == false)
    }

    @Test("Pro upsell counts match their library categories")
    func proUpsellCountsMatchLibrary() {
        let pairs: [(ProFeature, ScriptLibrary.ScriptCategory, String)] = [
            (.codingScripts, .developer, "Coding"),
            (.imageScripts, .designer, "Images & Media"),
            (.advancedScripts, .powerUser, "Advanced"),
            (.organizationScripts, .organization, "Files & Folders")
        ]
        for (feature, category, categoryName) in pairs {
            #expect(category.rawValue == categoryName, "Pairing drifted for \(feature.rawValue)")
            let expected = ScriptLibrary.availableScripts(for: category).count
            let leadingNumber = Int(feature.featureDescription.prefix { $0.isNumber })
            #expect(
                leadingNumber == expected,
                "\(feature.rawValue) claims \(leadingNumber ?? -1) but \(category.rawValue) holds \(expected)"
            )
        }
    }

    private func restore(_ value: Any?, forKey key: String) {
        if let value {
            AppPreferences.defaults.set(value, forKey: key)
        } else {
            AppPreferences.defaults.removeObject(forKey: key)
        }
    }
}
