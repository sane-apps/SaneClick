import Foundation
@testable import SaneClick
import Testing

@MainActor
struct ScriptStoreTests {
    @Test("A failed backup or changed script file cannot erase either copy")
    func protectsOriginalsAndBackups() throws {
        let files = FileManager.default
        let session = try #require(SaneClickTestSession.current)
        let root = session.directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        for name in ["scripts", "categories"] {
            let original = root.appendingPathComponent(name + ".json")
            let backup = root.appendingPathComponent(name + ".backup.json")
            let first = Data("[]".utf8)
            let next = Data("[ ]".utf8)
            let changed = Data([0xFF])
            try ScriptStore.persist(first, replacing: nil, at: original)
            #expect(throws: Error.self) { try ScriptStore.persist(next, replacing: nil, at: original) }
            #expect(try Data(contentsOf: original) == first)

            try files.createDirectory(at: backup, withIntermediateDirectories: false)
            let sentinel = backup.appendingPathComponent("keep")
            try first.write(to: sentinel, options: .withoutOverwriting)
            #expect(throws: Error.self) { try ScriptStore.persist(next, replacing: first, at: original) }
            #expect(try Data(contentsOf: original) == first)
            #expect(try Data(contentsOf: sentinel) == first)
            try files.removeItem(at: backup)

            try ScriptStore.persist(next, replacing: first, at: original)
            #expect(try Data(contentsOf: original) == next)
            #expect(try Data(contentsOf: backup) == first)
            try changed.write(to: original)
            #expect(throws: Error.self) { try ScriptStore.persist(first, replacing: next, at: original) }
            #expect(try Data(contentsOf: original) == changed)
            #expect(try Data(contentsOf: backup) == first)
        }
        #expect(try files.contentsOfDirectory(atPath: root.path).count == 4)
    }

    // MARK: - Test Helpers

    /// Create a temporary test store that doesn't persist to disk
    private func createTestStore() -> ScriptStore {
        // ScriptStore.shared is a singleton, so we test via it
        // but we should save/restore state around tests
        ScriptStore.shared
    }

    private func resetScripts(in store: ScriptStore, to scripts: [Script]) {
        for script in Array(store.scripts) {
            store.deleteScript(script)
        }

        for script in scripts {
            store.addScript(script)
        }
    }

    // MARK: - CRUD Tests

    @Test("Script can be added to store")
    func addScript() {
        let store = createTestStore()
        let initialCount = store.scripts.count

        let script = Script(name: "Test Add Script", type: .bash, content: "echo test")
        store.addScript(script)

        #expect(store.scripts.count == initialCount + 1)
        #expect(store.scripts.contains(where: { $0.id == script.id }))

        // Cleanup
        store.deleteScript(script)
    }

    @Test("Script can be updated in store")
    func updateScript() {
        let store = createTestStore()

        var script = Script(name: "Test Update Script", type: .bash, content: "echo original")
        store.addScript(script)

        // Update the script
        script.name = "Updated Name"
        script.content = "echo updated"
        store.updateScript(script)

        // Verify update
        let updated = store.scripts.first(where: { $0.id == script.id })
        #expect(updated?.name == "Updated Name")
        #expect(updated?.content == "echo updated")

        // Cleanup
        store.deleteScript(script)
    }

    @Test("Script can be deleted from store")
    func deleteScript() {
        let store = createTestStore()

        let script = Script(name: "Test Delete Script", type: .bash, content: "echo delete me")
        store.addScript(script)
        #expect(store.scripts.contains(where: { $0.id == script.id }))

        store.deleteScript(script)
        #expect(!store.scripts.contains(where: { $0.id == script.id }))
    }

    @Test("Scripts can be reordered")
    func moveScript() throws {
        let store = createTestStore()

        // Add test scripts
        let script1 = Script(name: "Move Test 1", type: .bash, content: "1")
        let script2 = Script(name: "Move Test 2", type: .bash, content: "2")
        let script3 = Script(name: "Move Test 3", type: .bash, content: "3")

        store.addScript(script1)
        store.addScript(script2)
        store.addScript(script3)

        // Get indices (they're at the end)
        let idx1 = try #require(store.scripts.firstIndex(where: { $0.id == script1.id }))
        let idx3 = try #require(store.scripts.firstIndex(where: { $0.id == script3.id }))

        // Move script3 before script1
        store.moveScript(from: IndexSet(integer: idx3), to: idx1)

        // Verify order changed
        let newIdx3 = try #require(store.scripts.firstIndex(where: { $0.id == script3.id }))
        let newIdx1 = try #require(store.scripts.firstIndex(where: { $0.id == script1.id }))
        #expect(newIdx3 < newIdx1)

        // Cleanup
        store.deleteScript(script1)
        store.deleteScript(script2)
        store.deleteScript(script3)
    }

    // MARK: - Filter Tests

    @Test("Enabled scripts filter works")
    func enabledScriptsFilter() {
        let store = createTestStore()

        let enabled = Script(name: "Enabled Script", type: .bash, content: "1", isEnabled: true)
        let disabled = Script(name: "Disabled Script", type: .bash, content: "2", isEnabled: false)

        store.addScript(enabled)
        store.addScript(disabled)

        let enabledScripts = store.enabledScripts
        #expect(enabledScripts.contains(where: { $0.id == enabled.id }))
        #expect(!enabledScripts.contains(where: { $0.id == disabled.id }))

        // Cleanup
        store.deleteScript(enabled)
        store.deleteScript(disabled)
    }

    @Test("Basic execution only allows universal built-in scripts")
    func basicExecutionOnlyAllowsUniversalBuiltIns() throws {
        let universal = try #require(ScriptLibrary.availableScripts(for: .universal).first).toScript()
        let proLibrary = try #require(ScriptLibrary.availableScripts(for: .developer).first).toScript()
        let custom = Script(name: universal.name, type: .bash, content: "echo tampered")

        #expect(ActionCatalog.isAvailableInBasic(universal))
        #expect(ActionCatalog.isAvailableInBasic(proLibrary) == false)
        #expect(ActionCatalog.isAvailableInBasic(custom) == false)
    }

    @Test("Library activation is live and deduplicates stale installed copies")
    func libraryActivationDeduplicatesStaleInstalledCopies() throws {
        let store = createTestStore()
        let originalScripts = Array(store.scripts)
        defer {
            resetScripts(in: store, to: originalScripts)
        }
        resetScripts(in: store, to: [])

        let libraryScript = try #require(ScriptLibrary.availableScripts(for: .universal).first)
        var staleDisabledCopy = libraryScript.toScript()
        staleDisabledCopy.isEnabled = false
        var staleEnabledCopy = libraryScript.toScript()
        staleEnabledCopy.isEnabled = true

        store.addScript(staleDisabledCopy)
        store.addScript(staleEnabledCopy)
        #expect(ActionCatalog.libraryScripts(in: .universal, from: store.scripts).count == 1)

        store.setLibraryScript(libraryScript, isEnabled: false)
        var matches = store.scripts.filter { $0.name == libraryScript.name }
        #expect(matches.count == 1)
        #expect(matches.first?.isEnabled == false)
        #expect(matches.first?.content == libraryScript.content)
        #expect(matches.first?.extensionMatchMode == libraryScript.extensionMatchMode)
        #expect(matches.first?.minSelection == libraryScript.minSelection)
        #expect(matches.first?.maxSelection == libraryScript.maxSelection)

        store.setLibraryScript(libraryScript, isEnabled: true)
        matches = store.scripts.filter { $0.name == libraryScript.name }
        #expect(matches.count == 1)
        #expect(matches.first?.isEnabled == true)
    }

    @Test("Library activation preserves custom action with same name")
    func libraryActivationPreservesCustomActionWithSameName() throws {
        let store = createTestStore()
        let originalScripts = Array(store.scripts)
        defer {
            resetScripts(in: store, to: originalScripts)
        }
        resetScripts(in: store, to: [])

        let libraryScript = try #require(ScriptLibrary.availableScripts(for: .universal).first)
        let customScript = Script(
            name: libraryScript.name,
            type: .bash,
            content: "echo customer-owned action",
            isEnabled: true,
            icon: "wand.and.stars",
            appliesTo: .filesOnly
        )

        store.addScript(customScript)
        store.setLibraryScript(libraryScript, isEnabled: true)

        let matches = store.scripts.filter { $0.name == libraryScript.name }
        #expect(matches.count == 2)
        #expect(matches.contains(customScript))
        #expect(matches.contains { ActionCatalog.isLibraryRecord($0, matching: libraryScript) })

        store.setLibraryScript(libraryScript, isEnabled: false)

        let customAfterDisable = store.scripts.first { $0.id == customScript.id }
        let libraryAfterDisable = store.scripts.first {
            $0.id != customScript.id && ActionCatalog.isLibraryRecord($0, matching: libraryScript)
        }
        #expect(customAfterDisable == customScript)
        #expect(libraryAfterDisable?.isEnabled == false)
    }

    @Test("Library activation canonicalizes legacy built-in content")
    func libraryActivationCanonicalizesLegacyBuiltInContent() throws {
        let store = createTestStore()
        let originalScripts = Array(store.scripts)
        defer {
            resetScripts(in: store, to: originalScripts)
        }
        resetScripts(in: store, to: [])

        let libraryScript = try #require(ScriptLibrary.libraryScript(named: "Copy Path"))
        let legacyBuiltIn = Script(
            name: libraryScript.name,
            type: libraryScript.type,
            content: #"echo -n "$@" | pbcopy"#,
            isEnabled: true,
            icon: libraryScript.icon,
            appliesTo: libraryScript.appliesTo
        )
        var canonicalDisabled = libraryScript.toScript()
        canonicalDisabled.isEnabled = false

        store.addScript(legacyBuiltIn)
        store.addScript(canonicalDisabled)
        store.setLibraryScript(libraryScript, isEnabled: true)

        let matches = store.scripts.filter { $0.name == libraryScript.name }
        #expect(matches.count == 1)
        #expect(matches.first?.content == libraryScript.content)
        #expect(matches.first?.isEnabled == true)
    }

    // MARK: - Import / Export Tests

    @Test("Import scripts adds new actions")
    func importScriptsAddsNewActions() {
        let store = createTestStore()
        let uniqueName = "Import Test \(UUID().uuidString)"
        let script = Script(name: uniqueName, type: .bash, content: "echo import")

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("saneclick-import-\(UUID().uuidString).json")

        do {
            let data = try JSONEncoder().encode([script])
            try data.write(to: tempURL)

            let summary = try store.importScripts(from: tempURL, mode: .skipDuplicates)
            #expect(summary.added == 1)
            #expect(store.scripts.contains(where: { $0.name == uniqueName }))
        } catch {
            #expect(Bool(false))
        }

        if let added = store.scripts.first(where: { $0.name == uniqueName }) {
            store.deleteScript(added)
        }
        try? FileManager.default.removeItem(at: tempURL)
    }

    @Test("Import scripts replaces duplicates by name when requested")
    func importScriptsReplacesDuplicates() {
        let store = createTestStore()
        let name = "Import Replace \(UUID().uuidString)"
        let original = Script(name: name, type: .bash, content: "echo original")
        store.addScript(original)

        let incoming = Script(name: name, type: .bash, content: "echo replaced")
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("saneclick-import-\(UUID().uuidString).json")

        do {
            let data = try JSONEncoder().encode([incoming])
            try data.write(to: tempURL)

            let summary = try store.importScripts(from: tempURL, mode: .replaceDuplicates)
            #expect(summary.updated == 1)
            let updated = store.scripts.first(where: { $0.name == name })
            #expect(updated?.content == "echo replaced")
            #expect(updated?.id == original.id)
        } catch {
            #expect(Bool(false))
        }

        if let updated = store.scripts.first(where: { $0.name == name }) {
            store.deleteScript(updated)
        }
        try? FileManager.default.removeItem(at: tempURL)
    }

    @Test("Export scripts writes a bundle")
    func exportScriptsWritesBundle() {
        let store = createTestStore()
        let name = "Export Test \(UUID().uuidString)"
        let script = Script(name: name, type: .bash, content: "echo export")
        store.addScript(script)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("saneclick-export-\(UUID().uuidString).json")

        do {
            try store.exportScripts(to: tempURL)
            let data = try Data(contentsOf: tempURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let bundle = try decoder.decode(ScriptExportBundle.self, from: data)
            #expect(bundle.scripts.contains(where: { $0.name == name }))
        } catch {
            #expect(Bool(false))
        }

        store.deleteScript(script)
        try? FileManager.default.removeItem(at: tempURL)
    }

    // MARK: - libraryCategory Migration

    @Test("Migration stamps libraryCategory onto a built-in action that lacks it")
    func migrationBackfillsLibraryCategory() throws {
        // A built-in image action as an EXISTING user would have it on disk before
        // the upgrade: correct name/type/content, but no libraryCategory yet.
        let libraryScript = try #require(ScriptLibrary.libraryScript(named: "Copy Text from Image"))
        var preMigration = libraryScript.toScript()
        preMigration.libraryCategory = nil
        #expect(preMigration.libraryCategory == nil)

        let (migrated, didChange) = ScriptStore.backfillingLibraryCategories([preMigration])

        #expect(didChange)
        #expect(migrated.first?.libraryCategory == "Images & Media")
    }

    @Test("Migration is idempotent and leaves custom actions alone")
    func migrationIsIdempotentAndSkipsCustomActions() throws {
        // Already-categorized built-in: untouched, no change reported.
        let builtIn = try #require(ScriptLibrary.libraryScript(named: "Copy Path")).toScript()
        #expect(builtIn.libraryCategory == "Essentials")

        // Custom action that merely shares a built-in NAME but has custom content:
        // it is not a library record, so the migration must not categorize it.
        var customSharingName = Script(
            name: "Copy Path",
            type: .bash,
            content: "echo definitely-not-the-builtin",
            libraryCategory: nil
        )
        #expect(customSharingName.libraryCategory == nil)

        let (migrated, didChange) = ScriptStore.backfillingLibraryCategories([builtIn, customSharingName])

        #expect(!didChange)
        #expect(migrated.first(where: { $0.id == builtIn.id })?.libraryCategory == "Essentials")
        customSharingName = try #require(migrated.first(where: { $0.id == customSharingName.id }))
        #expect(customSharingName.libraryCategory == nil)
    }
}
