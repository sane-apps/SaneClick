import Foundation
import Observation
import os.log

private let storeLogger = Logger(subsystem: "com.saneclick.SaneClick", category: "ScriptStore")

enum ScriptImportMode: String, CaseIterable {
    case skipDuplicates
    case replaceDuplicates

    var title: String {
        switch self {
        case .skipDuplicates: "Skip duplicates"
        case .replaceDuplicates: "Replace duplicates"
        }
    }

    var detail: String {
        switch self {
        case .skipDuplicates: "Keep existing actions if names match"
        case .replaceDuplicates: "Overwrite existing actions with same name"
        }
    }
}

struct ScriptImportSummary {
    let added: Int
    let updated: Int
    let skipped: Int
    let categoriesAdded: Int

    var totalProcessed: Int {
        added + updated + skipped
    }
}

struct ScriptExportBundle: Codable {
    var schemaVersion: Int
    var app: String?
    var exportedAt: Date?
    var scripts: [Script]
    var categories: [ScriptCategory]

    init(scripts: [Script], categories: [ScriptCategory]) {
        schemaVersion = 1
        app = "SaneClick"
        exportedAt = Date()
        self.scripts = scripts
        self.categories = categories
    }
}

/// Manages script configurations with file-based persistence
@Observable
@MainActor
final class ScriptStore {
    static let shared = ScriptStore()

    private(set) var scripts: [Script] = []
    private(set) var categories: [ScriptCategory] = []

    /// Whether there was an error loading data (shown in UI)
    private(set) var loadError: String?
    private var hasLoaded = false
    @ObservationIgnored private var lastScripts: Data?
    @ObservationIgnored private var lastCategories: Data?

    /// Shared file location via App Group container (accessible by both app and extension)
    private static var containerURL: URL? {
        // Tests run inside the host app process; isolate persistence to avoid
        // contention with extension/runtime files in the shared App Group path.
        if let session = SaneClickTestSession.current { return session.directory }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "M78L6FXD48.group.com.saneclick.app")
    }

    private static var scriptsFileURL: URL {
        guard let containerURL else {
            // Fallback to regular app support
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let saneClickDir = appSupport.appendingPathComponent("SaneClick", isDirectory: true)
            try? FileManager.default.createDirectory(at: saneClickDir, withIntermediateDirectories: true)
            return saneClickDir.appendingPathComponent("scripts.json")
        }
        return containerURL.appendingPathComponent("scripts.json")
    }

    private static var categoriesFileURL: URL {
        guard let containerURL else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let saneClickDir = appSupport.appendingPathComponent("SaneClick", isDirectory: true)
            try? FileManager.default.createDirectory(at: saneClickDir, withIntermediateDirectories: true)
            return saneClickDir.appendingPathComponent("categories.json")
        }
        return containerURL.appendingPathComponent("categories.json")
    }

    private init() {}

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        loadCategories()
        loadScripts()
    }

    // MARK: - CRUD Operations

    func addScript(_ script: Script) {
        loadIfNeeded()
        guard loadError == nil else { return }
        #if APP_STORE
            guard let sanitized = sanitizeForAppStore(script) else { return }
            scripts.append(sanitized)
        #else
            scripts.append(script)
        #endif
        saveScripts()
        notifyExtension()
    }

    func setLibraryScript(_ libraryScript: ScriptLibrary.LibraryScript, isEnabled: Bool) {
        loadIfNeeded()
        guard loadError == nil else { return }
        guard reconcileLibraryScript(libraryScript, isEnabled: isEnabled) else { return }
        saveScripts()
        notifyExtension()
    }

    func setLibraryScripts(_ libraryScripts: [ScriptLibrary.LibraryScript], isEnabled: Bool) {
        loadIfNeeded()
        guard loadError == nil else { return }
        var didChange = false
        for libraryScript in libraryScripts {
            didChange = reconcileLibraryScript(libraryScript, isEnabled: isEnabled) || didChange
        }
        guard didChange else { return }
        saveScripts()
        notifyExtension()
    }

    func updateScript(_ script: Script) {
        loadIfNeeded()
        guard loadError == nil else { return }
        guard let index = scripts.firstIndex(where: { $0.id == script.id }) else { return }
        #if APP_STORE
            guard let sanitized = sanitizeForAppStore(script) else { return }
            scripts[index] = sanitized
        #else
            scripts[index] = script
        #endif
        saveScripts()
        notifyExtension()
    }

    func deleteScript(_ script: Script) {
        loadIfNeeded()
        guard loadError == nil else { return }
        scripts.removeAll { $0.id == script.id }
        saveScripts()
        notifyExtension()
    }

    func moveScript(from source: IndexSet, to destination: Int) {
        loadIfNeeded()
        guard loadError == nil else { return }
        scripts.move(fromOffsets: source, toOffset: destination)
        saveScripts()
        notifyExtension()
    }

    // MARK: - ScriptCategory CRUD Operations

    func addScriptCategory(_ category: ScriptCategory) {
        loadIfNeeded()
        guard loadError == nil else { return }
        categories.append(category)
        saveCategories()
    }

    func updateScriptCategory(_ category: ScriptCategory) {
        loadIfNeeded()
        guard loadError == nil else { return }
        guard let index = categories.firstIndex(where: { $0.id == category.id }) else { return }
        categories[index] = category
        saveCategories()
    }

    func deleteScriptCategory(_ category: ScriptCategory) {
        loadIfNeeded()
        guard loadError == nil else { return }
        // Move scripts in this category to uncategorized
        for index in scripts.indices where scripts[index].categoryId == category.id {
            scripts[index].categoryId = nil
        }
        categories.removeAll { $0.id == category.id }
        saveCategories()
        saveScripts()
        notifyExtension()
    }

    func moveScriptCategory(from source: IndexSet, to destination: Int) {
        loadIfNeeded()
        guard loadError == nil else { return }
        categories.move(fromOffsets: source, toOffset: destination)
        saveCategories()
    }

    // MARK: - Persistence

    // Only a file we successfully decoded can become the next backup.
    // Compare bytes again on save to catch a Finder-side change or a recovery
    // copy restored while this app was running. Never remove an old backup.
    static func persist(_ data: Data, replacing loaded: Data?, at url: URL) throws {
        let files = FileManager.default
        guard let loaded else {
            // Exclusive creation and an atomic first install. A late arrival
            // at the destination must survive.
            let staged = url.deletingLastPathComponent().appendingPathComponent(".save-" + UUID().uuidString)
            try data.write(to: staged, options: .withoutOverwriting)
            defer { staged.withUnsafeFileSystemRepresentation { if let path = $0 { _ = unlink(path) } } }
            try files.moveItem(at: staged, to: url)
            return
        }
        guard try files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular,
              try Data(contentsOf: url) == loaded else {
            throw CocoaError(.fileWriteFileExists)
        }
        guard data != loaded else { return }
        let backup = url.deletingPathExtension().appendingPathExtension("backup.json")
        do {
            let attributes = try files.attributesOfItem(atPath: backup.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileWriteFileExists)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // No previous backup on the first edit.
        }
        try loaded.write(to: backup, options: .atomic)
        try data.write(to: url, options: .atomic)
    }

    private func pauseEdits(_ reason: String) {
        loadError = reason
        // Restore both in-memory lists to the snapshots still on disk.
        if let lastScripts, let saved = try? JSONDecoder().decode([Script].self, from: lastScripts) {
            #if APP_STORE
                scripts = sanitizeForAppStore(saved)
            #else
                scripts = saved
            #endif
        } else {
            scripts = []
        }
        categories = lastCategories.flatMap { try? JSONDecoder().decode([ScriptCategory].self, from: $0) } ?? []
    }

    var libraryDirectory: URL { Self.scriptsFileURL.deletingLastPathComponent() }

    private func loadScripts() {
        let fileURL = Self.scriptsFileURL

        // First launch - no file exists
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            storeLogger.info("No scripts file found, creating defaults")
            scripts = createDefaultScripts()
            saveScripts()
            return
        }

        // Try to read the file
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            storeLogger.error("Failed to read scripts file: \(error.localizedDescription)")
            loadError = "Could not read scripts file: \(error.localizedDescription)"
            scripts = [] // Don't overwrite with defaults - preserve broken file for recovery
            return
        }

        // Try to decode
        do {
            scripts = try JSONDecoder().decode([Script].self, from: data)
            #if APP_STORE
                scripts = sanitizeForAppStore(scripts)
            #endif
            lastScripts = data
            guard loadError == nil else { return }
            let loadedCount = scripts.count
            storeLogger.info("Loaded \(loadedCount) scripts")
            applyLibraryDefaultsIfNeeded()
            backfillLibraryCategoriesIfNeeded()
            if normalizeLibraryScriptDuplicates() {
                saveScripts()
                notifyExtension()
            }
        } catch {
            storeLogger.error("Failed to decode scripts: \(error.localizedDescription)")
            // Keep the original in place and never rotate it over a good backup.
            loadError = "SaneClick couldn’t read scripts.json. The original and any backup are unchanged."
            scripts = []
        }
    }

    @discardableResult
    private func reconcileLibraryScript(_ libraryScript: ScriptLibrary.LibraryScript, isEnabled: Bool) -> Bool {
        let matches = scripts.indices.filter {
            ActionCatalog.isLibraryRecord(scripts[$0], matching: libraryScript)
        }

        if matches.isEmpty {
            guard isEnabled else { return false }
            scripts.append(canonicalScript(from: libraryScript, isEnabled: true))
            return true
        }

        let canonicalIndex = matches[0]
        let existing = scripts[canonicalIndex]
        let canonical = canonicalScript(
            from: libraryScript,
            id: existing.id,
            isEnabled: isEnabled,
            categoryId: existing.categoryId
        )
        var didChange = scripts[canonicalIndex] != canonical
        scripts[canonicalIndex] = canonical

        for index in matches.dropFirst().reversed() {
            scripts.remove(at: index)
            didChange = true
        }

        return didChange
    }

    @discardableResult
    private func normalizeLibraryScriptDuplicates() -> Bool {
        var didChange = false

        for libraryScript in ScriptLibrary.allScripts {
            let matches = scripts.indices.filter {
                ActionCatalog.isLibraryRecord(scripts[$0], matching: libraryScript)
            }
            guard let canonicalIndex = matches.first else { continue }

            let shouldBeEnabled = matches.contains { scripts[$0].isEnabled }
            let canonical = canonicalScript(
                from: libraryScript,
                id: scripts[canonicalIndex].id,
                isEnabled: shouldBeEnabled,
                categoryId: scripts[canonicalIndex].categoryId
            )
            if scripts[canonicalIndex] != canonical {
                scripts[canonicalIndex] = canonical
                didChange = true
            }

            for index in matches.dropFirst().reversed() {
                scripts.remove(at: index)
                didChange = true
            }
        }

        return didChange
    }

    private func canonicalScript(
        from libraryScript: ScriptLibrary.LibraryScript,
        id: UUID = UUID(),
        isEnabled: Bool,
        categoryId: UUID? = nil
    ) -> Script {
        Script(
            id: id,
            name: libraryScript.name,
            type: libraryScript.type,
            content: libraryScript.content,
            isEnabled: isEnabled,
            icon: libraryScript.icon,
            appliesTo: libraryScript.appliesTo,
            fileExtensions: libraryScript.fileExtensions,
            extensionMatchMode: libraryScript.extensionMatchMode,
            minSelection: libraryScript.minSelection,
            maxSelection: libraryScript.maxSelection,
            categoryId: categoryId,
            libraryCategory: libraryScript.category.rawValue
        )
    }

    private func saveScripts() {
        guard loadError == nil else { return }
        let fileURL = Self.scriptsFileURL
        #if APP_STORE
            scripts = sanitizeForAppStore(scripts)
        #endif

        do {
            let data = try JSONEncoder().encode(scripts)
            try Self.persist(data, replacing: lastScripts, at: fileURL)
            lastScripts = data
        } catch {
            storeLogger.error("Failed to save scripts: \(error.localizedDescription)")
            pauseEdits("Changes to scripts.json weren’t saved. Check the file and its backup before reopening SaneClick.")
        }
    }

    private func applyLibraryDefaultsIfNeeded() {
        let libraryByName = Dictionary(uniqueKeysWithValues: ScriptLibrary.allScripts.map { ($0.name, $0) })
        var updatedScripts = scripts
        var didUpdateAny = false

        for index in updatedScripts.indices {
            let script = updatedScripts[index]
            guard let library = libraryByName[script.name] else { continue }
            guard script.type == library.type, script.content == library.content else { continue }

            var updated = script
            var didUpdateScript = false

            if script.fileExtensions.isEmpty, !library.fileExtensions.isEmpty {
                updated.fileExtensions = library.fileExtensions
                didUpdateScript = true
            }

            if script.extensionMatchMode == .any, library.extensionMatchMode != .any {
                updated.extensionMatchMode = library.extensionMatchMode
                didUpdateScript = true
            }

            if script.minSelection == 1, script.maxSelection == nil {
                if library.minSelection != 1 || library.maxSelection != nil {
                    updated.minSelection = library.minSelection
                    updated.maxSelection = library.maxSelection
                    didUpdateScript = true
                }
            }

            if didUpdateScript {
                updatedScripts[index] = updated
                didUpdateAny = true
            }
        }

        if didUpdateAny {
            scripts = updatedScripts
            saveScripts()
            notifyExtension()
        }
    }

    /// One-time, idempotent upgrade migration: stamp each built-in action that
    /// predates the `libraryCategory` field with its library category name so the
    /// Finder right-click menu can group existing users' built-ins into submenus
    /// (the same way fresh installs already carry it via `toScript()`).
    ///
    /// Only fills in a `nil` `libraryCategory`, and only when the installed record
    /// actually matches the library action by name/type/content (`isLibraryRecord`),
    /// so a user's custom action that happens to share a built-in name is left alone.
    /// This is metadata only — it does not touch identity, gating, or the App Store
    /// native-action match, so the free/Pro split and guardrails are unaffected.
    private func backfillLibraryCategoriesIfNeeded() {
        let (migrated, didChange) = Self.backfillingLibraryCategories(scripts)
        guard didChange else { return }
        scripts = migrated
        saveScripts()
        notifyExtension()
    }

    /// Pure, idempotent migration used by `backfillLibraryCategoriesIfNeeded()`.
    /// Returns the scripts with built-in `libraryCategory` stamped in, and whether
    /// anything changed. Exposed (not private) so tests can exercise it directly
    /// without driving the singleton's one-shot disk load.
    static func backfillingLibraryCategories(_ scripts: [Script]) -> (scripts: [Script], didChange: Bool) {
        let libraryByName = Dictionary(uniqueKeysWithValues: ScriptLibrary.allScripts.map { ($0.name, $0) })
        var result = scripts
        var didChange = false

        for index in result.indices {
            guard result[index].libraryCategory == nil,
                  let library = libraryByName[result[index].name],
                  ActionCatalog.isLibraryRecord(result[index], matching: library)
            else { continue }

            result[index].libraryCategory = library.category.rawValue
            didChange = true
        }

        return (result, didChange)
    }

    private func loadCategories() {
        let fileURL = Self.categoriesFileURL

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            categories = []
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            categories = try JSONDecoder().decode([ScriptCategory].self, from: data)
            lastCategories = data
            let loadedCount = categories.count
            storeLogger.info("Loaded \(loadedCount) categories")
        } catch {
            storeLogger.error("Failed to load categories: \(error.localizedDescription)")
            loadError = "SaneClick couldn’t read categories.json. The original and any backup are unchanged."
            categories = []
        }
    }

    private func saveCategories() {
        guard loadError == nil else { return }
        do {
            let data = try JSONEncoder().encode(categories)
            try Self.persist(data, replacing: lastCategories, at: Self.categoriesFileURL)
            lastCategories = data
        } catch {
            storeLogger.error("Failed to save categories: \(error.localizedDescription)")
            pauseEdits("Changes to categories.json weren’t saved. Check the file and its backup before reopening SaneClick.")
        }
    }

    // MARK: - Import / Export

    func exportScripts(to url: URL) throws {
        loadIfNeeded()
        let bundle = ScriptExportBundle(scripts: scripts, categories: categories)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let data = try encoder.encode(bundle)
        try data.write(to: url, options: .atomic)
    }

    func importScripts(from url: URL, mode: ScriptImportMode) throws -> ScriptImportSummary {
        loadIfNeeded()
        guard loadError == nil else { throw CocoaError(.fileReadCorruptFile) }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let scriptsToImport: [Script]
        let categoriesToImport: [ScriptCategory]

        if let bundle = try? decoder.decode(ScriptExportBundle.self, from: data) {
            scriptsToImport = bundle.scripts
            categoriesToImport = bundle.categories
        } else {
            scriptsToImport = try decoder.decode([Script].self, from: data)
            categoriesToImport = []
        }

        var categoriesAdded = 0
        var existingById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var existingByName = Dictionary(uniqueKeysWithValues: categories.map { ($0.name.lowercased(), $0) })
        var categoryIdMap: [UUID: UUID] = [:]

        if !categoriesToImport.isEmpty {
            for category in categoriesToImport {
                if category.id == ScriptCategory.uncategorized.id {
                    continue
                }

                if let existing = existingById[category.id] {
                    categoryIdMap[category.id] = existing.id
                    continue
                }

                if let existing = existingByName[category.name.lowercased()] {
                    categoryIdMap[category.id] = existing.id
                    continue
                }

                categories.append(category)
                existingById[category.id] = category
                existingByName[category.name.lowercased()] = category
                categoryIdMap[category.id] = category.id
                categoriesAdded += 1
            }

            if categoriesAdded > 0 {
                saveCategories()
                guard loadError == nil else { throw CocoaError(.fileWriteUnknown) }
            }
        }

        var added = 0
        var updated = 0
        var skipped = 0

        var indexById = [UUID: Int]()
        var indexByName = [String: Int]()

        for (index, script) in scripts.enumerated() {
            indexById[script.id] = index
            indexByName[script.name.lowercased()] = index
        }

        for script in scriptsToImport {
            var incoming = script
            if let categoryId = incoming.categoryId {
                if categoryId == ScriptCategory.uncategorized.id {
                    incoming.categoryId = nil
                } else if let mapped = categoryIdMap[categoryId] {
                    incoming.categoryId = mapped
                } else if existingById[categoryId] == nil {
                    incoming.categoryId = nil
                }
            }

            if let index = indexById[incoming.id] {
                if mode == .replaceDuplicates {
                    scripts[index] = incoming
                    updated += 1
                } else {
                    skipped += 1
                }
                continue
            }

            if let index = indexByName[incoming.name.lowercased()] {
                if mode == .replaceDuplicates {
                    let existingId = scripts[index].id
                    let replacement = Script(
                        id: existingId,
                        name: incoming.name,
                        type: incoming.type,
                        content: incoming.content,
                        isEnabled: incoming.isEnabled,
                        icon: incoming.icon,
                        appliesTo: incoming.appliesTo,
                        fileExtensions: incoming.fileExtensions,
                        extensionMatchMode: incoming.extensionMatchMode,
                        minSelection: incoming.minSelection,
                        maxSelection: incoming.maxSelection,
                        categoryId: incoming.categoryId
                    )
                    scripts[index] = replacement
                    indexByName[replacement.name.lowercased()] = index
                    updated += 1
                } else {
                    skipped += 1
                }
                continue
            }

            scripts.append(incoming)
            let newIndex = scripts.count - 1
            indexById[incoming.id] = newIndex
            indexByName[incoming.name.lowercased()] = newIndex
            added += 1
        }

        if added > 0 || updated > 0 {
            saveScripts()
            guard loadError == nil else { throw CocoaError(.fileWriteUnknown) }
            notifyExtension()
        }

        return ScriptImportSummary(
            added: added,
            updated: updated,
            skipped: skipped,
            categoriesAdded: categoriesAdded
        )
    }

    private func notifyExtension() {
        guard SaneClickTestSession.current == nil, loadError == nil else { return }
        // Notify the Finder Sync Extension that scripts have changed
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.saneclick.scriptsChanged"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func createDefaultScripts() -> [Script] {
        [
            Script(
                name: "Open in Terminal",
                type: .bash,
                content: "open -a Terminal \"$@\"",
                icon: "terminal",
                appliesTo: .foldersOnly
            ),
            Script(
                name: "Copy Path",
                type: .bash,
                content: "echo -n \"$@\" | pbcopy",
                icon: "doc.on.clipboard",
                appliesTo: .allItems
            )
        ]
    }

    #if APP_STORE
        private func sanitizeForAppStore(_ script: Script) -> Script? {
            guard AppStoreNativeAction(script: script) != nil,
                  let libraryScript = ScriptLibrary.libraryScript(named: script.name),
                  script.type == libraryScript.type,
                  script.content == libraryScript.content
            else {
                return nil
            }

            return Script(
                id: script.id,
                name: libraryScript.name,
                type: libraryScript.type,
                content: libraryScript.content,
                isEnabled: script.isEnabled,
                icon: libraryScript.icon,
                appliesTo: libraryScript.appliesTo,
                fileExtensions: libraryScript.fileExtensions,
                extensionMatchMode: libraryScript.extensionMatchMode,
                minSelection: libraryScript.minSelection,
                maxSelection: libraryScript.maxSelection,
                categoryId: nil
            )
        }

        private func sanitizeForAppStore(_ scripts: [Script]) -> [Script] {
            scripts.compactMap(sanitizeForAppStore)
        }
    #endif
}

// MARK: - Extension Helpers

extension ScriptStore {
    /// Get scripts that apply to a specific menu kind
    func scripts(for appliesTo: AppliesTo) -> [Script] {
        loadIfNeeded()
        return scripts.filter { $0.isEnabled && ($0.appliesTo == appliesTo || $0.appliesTo == .allItems) }
    }

    /// Get all enabled scripts
    var enabledScripts: [Script] {
        loadIfNeeded()
        return scripts.filter(\.isEnabled)
    }

    /// Get scripts for a specific category
    func scripts(in category: ScriptCategory?) -> [Script] {
        loadIfNeeded()
        if let category {
            return scripts.filter { $0.categoryId == category.id }
        } else {
            // Uncategorized scripts
            return scripts.filter { $0.categoryId == nil }
        }
    }

    /// Get scripts that are uncategorized
    var uncategorizedScripts: [Script] {
        loadIfNeeded()
        return scripts.filter { $0.categoryId == nil }
    }
}
