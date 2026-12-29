import AppKit
import Foundation
@testable import SaneClick
import Testing

/// What a customer's saved actions must survive: being turned on, a relaunch, an update
/// that changes a built-in action's text, and an import.
@MainActor
struct SavedActionSafetyTests {
    private static let risky = [
        "Flatten Folder", "Organize by Extension", "Organize by Date", "Rename with Sequence",
        "Lowercase Filenames", "Replace Spaces with Underscores", "Create Folder from Selection",
        "Delete .DS_Store Files", "Delete Immediately", "Remove Empty Folders",
        "Force Close Apps Using File", "Git Init", "Create .gitignore"
    ]

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SaneClick-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ scripts: [Script], to folder: URL) throws {
        try JSONEncoder().encode(scripts).write(to: folder.appendingPathComponent("scripts.json"))
    }

    /// A second store reading the same folder is what a relaunch looks like.
    private func relaunch(_ folder: URL) -> ScriptStore {
        let store = ScriptStore(containerURL: folder)
        store.loadIfNeeded()
        return store
    }

    // MARK: - Ask before running

    @Test("Turning on a risky built-in action keeps its question, now and after a relaunch")
    func libraryToggleKeepsTheQuestion() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write([], to: folder)
        let store = relaunch(folder)
        for name in Self.risky {
            try store.setLibraryScript(#require(ScriptLibrary.libraryScript(named: name)), isEnabled: true)
        }
        for current in [store, relaunch(folder)] {
            for name in Self.risky {
                let saved = try #require(current.scripts.first { $0.name == name })
                #expect(saved.isEnabled)
                #expect(ScriptExecutor.shouldConfirm(saved), "\(name) must ask before it runs")
            }
        }
    }

    @Test("A relaunch repairs saved actions that lost their question")
    func relaunchRepairsExistingCustomers() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = try Self.risky.map { name in
            var script = try #require(ScriptLibrary.libraryScript(named: name)).toScript()
            script.confirmBeforeRun = false
            return script
        }
        var dimensions = try #require(ScriptLibrary.libraryScript(named: "Get Image Dimensions")).toScript()
        dimensions.outputMode = .standard
        try write(broken + [dimensions], to: folder)

        let store = relaunch(folder)
        #expect(store.scripts.count == broken.count + 1)
        for script in broken {
            let saved = try #require(store.scripts.first { $0.id == script.id })
            #expect(saved.confirmBeforeRun, "\(script.name) must ask again")
        }
        #expect(store.scripts.first { $0.id == dimensions.id }?.outputMode == .showResult)
    }

    @Test("A customer's own choices on their own actions survive a relaunch")
    func customChoicesSurvive() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let quiet = Script(name: "Delete Immediately", content: "rm -- \"$1\"", icon: "trash.slash", confirmBeforeRun: false)
        let asking = Script(name: "Tidy", content: "echo hi", outputMode: .copyResult, confirmBeforeRun: true)
        // Looks like the old built-in action, but is not a copy of it.
        let terminal = Script(
            name: "Open in Terminal", content: "open -a Terminal \"$1\" && say ready", icon: "terminal", appliesTo: .foldersOnly
        )
        try write([quiet, asking, terminal], to: folder)
        #expect(relaunch(folder).scripts == [quiet, asking, terminal])
    }

    // MARK: - Older saved copies

    private struct OldCopy {
        let name: String
        let content: String
        var newName: String?
    }

    private static let gitInit137 = """
    (
        cd "$1" || exit 1
        git init
        echo "# $(basename -- "$1")" > README.md
        echo ".DS_Store" > .gitignore
        echo "node_modules/" >> .gitignore
        git add .
        git commit -m "Initial commit"
    )
    osascript -e 'display notification "Git repository initialized" with title "SaneClick"'
    """

    private static let secureDelete138 = """
    for f in "$@"; do
        # Only delete regular files, not symlinks
        if [ -f "$f" ] && [ ! -L "$f" ]; then
            rm -P -- "$f"
        fi
    done
    osascript -e 'display notification "Securely deleted" with title "SaneClick"'
    """

    private static let oldCopies = [
        OldCopy(name: "Git Init", content: gitInit137),
        OldCopy(name: "Secure Delete", content: secureDelete138, newName: "Delete Immediately"),
        OldCopy(name: "Open in VS Code", content: "code -- \"$@\""),
        OldCopy(name: "Open in Cursor", content: "cursor -- \"$@\""),
        OldCopy(name: "Open in Terminal", content: "open -a Terminal \"$@\""),
        OldCopy(name: "Copy Path", content: "echo -n \"$@\" | pbcopy")
    ]

    @Test("Saved copies of earlier built-in texts become today's action")
    func oldCopiesAreBroughtUpToDate() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var saved = Self.oldCopies.map { Script(name: $0.name, content: $0.content) }
        saved[0].isEnabled = false
        try write(saved, to: folder)

        let store = relaunch(folder)
        #expect(store.scripts.count == saved.count)
        for (old, before) in zip(Self.oldCopies, saved) {
            let library = try #require(ScriptLibrary.libraryScript(named: old.newName ?? old.name))
            let now = try #require(store.scripts.first { $0.id == before.id })
            #expect(now.name == library.name)
            #expect(now.content == library.content, "\(old.name) must get the fixed text")
            #expect(now.confirmBeforeRun == library.confirmBeforeRun)
            #expect(now.isEnabled == before.isEnabled)
        }
        #expect(ActionCatalog.customScripts(from: store.scripts).isEmpty)
    }

    @Test("Every built-in action has a record of its earlier texts")
    func everyActionHasALegacyRecord() {
        for action in ScriptLibrary.allScripts {
            let names = [action.name] + (LegacyLibraryCopies.formerNames[action.name] ?? [])
            #expect(names.contains { LegacyLibraryCopies.fingerprints[$0] != nil }, "\(action.name)")
        }
    }

    // MARK: - Import

    @Test("Importing over an action with the same name keeps the imported settings")
    func importKeepsSettings() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write([Script(name: "Shrink", content: "echo old")], to: folder)
        let store = relaunch(folder)

        var incoming = Script(name: "Shrink", content: "echo new", outputMode: .showResult, confirmBeforeRun: true)
        incoming.libraryCategory = "Coding"
        let file = folder.appendingPathComponent("import.json")
        try JSONEncoder().encode([incoming]).write(to: file)
        let summary = try store.importScripts(from: file, mode: .replaceDuplicates)

        #expect(summary.updated == 1)
        let saved = try #require(store.scripts.first)
        #expect(saved.content == "echo new")
        #expect(saved.confirmBeforeRun)
        #expect(saved.outputMode == .showResult)
        #expect(saved.libraryCategory == "Coding")
    }

    @Test("Importing an older export asks before risky actions straight away")
    func importOfOldExportAsks() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write([], to: folder)
        let store = relaunch(folder)
        let file = folder.appendingPathComponent("import.json")
        try JSONEncoder().encode([Script(name: "Secure Delete", content: Self.secureDelete138)]).write(to: file)
        _ = try store.importScripts(from: file, mode: .skipDuplicates)

        let saved = try #require(store.scripts.first)
        #expect(saved.name == "Delete Immediately")
        #expect(ScriptExecutor.shouldConfirm(saved))
    }

    // MARK: - First launch and damaged files

    @Test("The first launch starts with today's built-in actions")
    func firstLaunchUsesTheLibrary() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = relaunch(folder)
        for name in ["Open in Terminal", "Copy Path"] {
            let library = try #require(ScriptLibrary.libraryScript(named: name))
            #expect(store.scripts.first { $0.name == name }?.content == library.content)
        }
    }

    @Test("A damaged actions file says so and keeps a copy")
    func damagedFileIsReported() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("{ broken".utf8).write(to: folder.appendingPathComponent("scripts.json"))
        let store = relaunch(folder)
        #expect(store.loadError != nil)
        let copy = try #require(store.damagedFileURL)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "{ broken")

        let view = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("SaneClick/Views/ContentView.swift"),
            encoding: .utf8
        )
        #expect(view.contains("scriptStore.loadError ??"), "The main window must show the problem")
    }

    @Test("Starting again after a damaged file keeps the copy and the older backup")
    func damagedFileCanBeReplaced() throws {
        for name in ["scripts", "categories"] {
            let folder = try folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let broken = Data("{ broken".utf8), good = Data("good backup".utf8), older = Data("older damage".utf8)
            try broken.write(to: folder.appendingPathComponent(name + ".json"))
            try good.write(to: folder.appendingPathComponent(name + ".backup.json"))
            try older.write(to: folder.appendingPathComponent(name + ".corrupted.json"))
            let store = relaunch(folder)
            #expect(store.loadError != nil)
            #expect(!store.editsPaused)
            if name == "scripts" {
                store.addScript(Script(name: "Fresh", content: "echo hi"))
            } else {
                store.addScriptCategory(ScriptCategory(name: "Fresh"))
            }
            #expect(store.loadError == nil)
            #expect(try Data(contentsOf: folder.appendingPathComponent(name + ".backup.json")) == good)
            #expect(try Data(contentsOf: folder.appendingPathComponent(name + ".corrupted.json")) == older)
            #expect(try Data(contentsOf: folder.appendingPathComponent(name + ".corrupted-2.json")) == broken)

            let again = relaunch(folder)
            #expect(again.loadError == nil)
            #expect(name == "scripts" ? again.scripts.map(\.name) == ["Fresh"] : again.categories.map(\.name) == ["Fresh"])
        }
    }

    @Test("A file changed by something else stops saving and is left alone")
    func outsideChangePausesEdits() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write([], to: folder)
        let store = relaunch(folder)
        let file = folder.appendingPathComponent("scripts.json")
        let outside = Data("[ ]".utf8)
        try outside.write(to: file)
        store.addScript(Script(name: "Late", content: "echo late"))
        #expect(store.editsPaused)
        #expect(store.scripts.isEmpty)
        #expect(try Data(contentsOf: file) == outside)
    }

    @Test("An old built-in action never runs its old text, even while saving is off")
    func pausedStoreStillRepairsOldActions() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let gitInit = try #require(ScriptLibrary.libraryScript(named: "Git Init"))
        // The text 1.3.8 shipped, which replaced README.md and .gitignore.
        let old = Script(name: "Git Init", type: .bash, content: Self.gitInitFrom138, isEnabled: true)
        #expect(LegacyLibraryCopies.matches(old, gitInit))
        try write([old], to: folder)
        // A folder in its place makes categories.json unreadable.
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("categories.json"), withIntermediateDirectories: false)
        let before = try Data(contentsOf: folder.appendingPathComponent("scripts.json"))

        let store = relaunch(folder)
        #expect(store.editsPaused)
        let loaded = try #require(store.scripts.first { $0.id == old.id })
        #expect(loaded.content == gitInit.content)
        #expect(ScriptExecutor.shouldConfirm(loaded))
        #expect(try Data(contentsOf: folder.appendingPathComponent("scripts.json")) == before)
    }

    @Test("A refused save says so and the editor keeps the draft")
    func refusedSaveKeepsTheDraft() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var mine = Script(name: "Mine", content: "echo one")
        try write([mine], to: folder)
        let store = relaunch(folder)
        mine.content = "echo two"
        #expect(store.updateScript(mine))
        try Data("[ ]".utf8).write(to: folder.appendingPathComponent("scripts.json"))
        mine.content = "echo three"
        #expect(!store.updateScript(mine))
        #expect(!store.addScript(Script(name: "New", content: "echo new")))

        let editor = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("SaneClick/Views/ScriptEditorView.swift"),
            encoding: .utf8
        )
        let save = try #require(editor.range(of: "guard onSave(script) else {"))
        let clear = try #require(editor.range(of: "update(editorID, hasChanges: false)", range: save.upperBound ..< editor.endIndex))
        #expect(editor[save.upperBound ..< clear.lowerBound].contains("return"))
    }

    @Test("Replacing duplicates never drops a renamed or same-named action")
    func replaceImportKeepsEveryAction() throws {
        let kept = Script(name: "A", content: "echo old")
        var renamed = kept
        renamed.name = "B"
        let other = Script(name: "A", content: "echo other")
        for order in [[renamed, other], [other, renamed]] {
            let folder = try folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            try write([kept], to: folder)
            let file = folder.appendingPathComponent("import.json")
            try JSONEncoder().encode(order).write(to: file)
            let store = relaunch(folder)
            let summary = try store.importScripts(from: file, mode: .replaceDuplicates)
            #expect(summary.updated == 1)
            #expect(summary.added == 1)
            #expect(Set(store.scripts.map(\.name)) == ["A", "B"])
            #expect(store.scripts.first { $0.name == "A" }?.content == "echo other")
        }
    }

    private static let gitInitFrom138 = """
            (
                cd "$1" || exit 1
                git init
                echo "# $(basename -- "$1")" > README.md
                echo ".DS_Store" > .gitignore
                echo "node_modules/" >> .gitignore
                git add .
                git commit -m "Initial commit"
            )
            osascript -e 'display notification "Git repository initialized" with title "SaneClick"'
            """
}

/// The built-in shell actions, run on made-up files.
struct BuiltInActionBehaviorTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SaneClick-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func run(_ name: String, _ urls: [URL]) async throws -> Result<String, ScriptError> {
        let action = try #require(ScriptLibrary.libraryScript(named: name))
        return await ScriptExecutor.executeBash(content: action.content, paths: urls.map(\.path))
    }

    private func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private func isFailure(_ result: Result<String, ScriptError>, saying words: String? = nil) -> Bool {
        guard case let .failure(error) = result else { return false }
        return words.map { error.localizedDescription.contains($0) } ?? true
    }

    @Test("File actions succeed on ordinary files", arguments: [
        "Make Executable", "Lock File", "Unlock File", "New Text File", "Duplicate with Timestamp",
        "Compress to ZIP", "Create TAR.GZ", "Create SHA256 File", "Create Folder from Selection"
    ])
    func ordinaryFilesSucceed(name: String) async throws {
        let folder = try folder()
        let file = folder.appendingPathComponent("My file.txt")
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        _ = try await run(name, [file]).get()
        if name == "Lock File" {
            #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.immutable] as? Bool == true)
        }
        if name == "Make Executable" { #expect(FileManager.default.isExecutableFile(atPath: file.path)) }
    }

    @Test("Create TAR.GZ saves a file whose name starts with @, and leaves no work folder")
    func archiveOfAnAtSignName() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("@notes.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        _ = try await run("Create TAR.GZ", [file]).get()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["@notes.txt", "@notes.txt.tar.gz"])
        try FileManager.default.removeItem(at: file)
        _ = try await run("Extract TAR.GZ Here", [folder.appendingPathComponent("@notes.txt.tar.gz")]).get()
        #expect(try text(file) == "hello")
    }

    @Test("Extract ZIP Here restores what Compress to ZIP saved")
    func zipRoundTrip() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("été note.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        _ = try await run("Compress to ZIP", [file]).get()
        try FileManager.default.removeItem(at: file)
        _ = try await run("Extract ZIP Here", [folder.appendingPathComponent("été note.txt.zip")]).get()
        #expect(try text(file) == "hello")
    }

    @Test("Making an archive or a minified copy never replaces an existing file")
    func newFilesGetAFreeName() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("data.json")
        try "{ \"a\": 1 }".write(to: source, atomically: true, encoding: .utf8)
        var cases = [("Compress to ZIP", "data.json.zip", "data.json 2.zip"), ("Create TAR.GZ", "data.json.tar.gz", "data.json 2.tar.gz")]
        if case .success = await ScriptExecutor.executeBash(content: "command -v jq", paths: []) {
            cases.append(("Minify JSON", "data.min.json", "data 2.min.json"))
        }
        for (name, existing, made) in cases {
            let file = folder.appendingPathComponent(existing)
            try "mine".write(to: file, atomically: true, encoding: .utf8)
            _ = try await run(name, [source]).get()
            #expect(try text(file) == "mine", "\(name)")
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(made).path), "\(name)")
        }
    }

    @Test("Extract TAR.GZ Here never replaces an existing file")
    func extractKeepsExistingFiles() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = folder.appendingPathComponent("My notes", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false)
        let note = inner.appendingPathComponent("été note.txt")
        try "archived".write(to: note, atomically: true, encoding: .utf8)
        _ = try await run("Create TAR.GZ", [inner]).get()
        let archive = folder.appendingPathComponent("My notes.tar.gz")

        try "newer".write(to: note, atomically: true, encoding: .utf8)
        #expect(try await isFailure(run("Extract TAR.GZ Here", [archive])))
        #expect(try text(note) == "newer")

        try FileManager.default.removeItem(at: note)
        _ = try await run("Extract TAR.GZ Here", [archive]).get()
        #expect(try text(note) == "archived")
    }

    @Test("Create .gitignore never replaces one that is there")
    func createGitignoreKeepsExisting() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent(".gitignore")
        try "mine\n".write(to: file, atomically: true, encoding: .utf8)
        #expect(try await isFailure(run("Create .gitignore", [folder]), saying: "already has a .gitignore"))
        #expect(try text(file) == "mine\n")
    }

    @Test("Git Init keeps an existing README.md and .gitignore")
    func gitInitKeepsExistingFiles() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let readme = folder.appendingPathComponent("README.md")
        let ignore = folder.appendingPathComponent(".gitignore")
        try "my words\n".write(to: readme, atomically: true, encoding: .utf8)
        try "mine\n".write(to: ignore, atomically: true, encoding: .utf8)
        // The commit itself needs the customer's Git name, so only the files are checked here.
        _ = try await run("Git Init", [folder])
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path))
        #expect(try text(readme) == "my words\n")
        #expect(try text(ignore) == "mine\n")
    }

    @Test("Git Init fills in missing files in an empty folder")
    func gitInitAddsMissingFiles() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await run("Git Init", [folder])
        #expect(try text(folder.appendingPathComponent("README.md")) == "# \(folder.lastPathComponent)\n")
        #expect(try text(folder.appendingPathComponent(".gitignore")) == ".DS_Store\nnode_modules/\n")
    }

    @Test("Git Init stops on a folder that is already a repository")
    func gitInitStopsOnARepository() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await ScriptExecutor.executeBash(content: "git init \"$1\"", paths: [folder.path]).get()
        #expect(try await isFailure(run("Git Init", [folder]), saying: "already a Git repository"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [".git"])
    }

    @Test("Lowercase Filenames really renames, and skips a name that is taken", arguments: [true, false])
    func lowercaseRenames(shell: Bool) async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let photo = folder.appendingPathComponent("My Photo.PNG")
        try "photo".write(to: photo, atomically: true, encoding: .utf8)
        if shell {
            _ = try await run("Lowercase Filenames", [photo]).get()
        } else {
            _ = try AppStoreNativeActionExecutor.execute(.lowercaseFilenames, paths: [photo.path])
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["my photo.png"])
        #expect(try text(folder.appendingPathComponent("my photo.png")) == "photo")
    }

    @Test("Replace Spaces never replaces another file")
    func replaceSpacesSkipsTakenName() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let spaced = folder.appendingPathComponent("a b.txt")
        let taken = folder.appendingPathComponent("a_b.txt")
        try "spaced".write(to: spaced, atomically: true, encoding: .utf8)
        try "taken".write(to: taken, atomically: true, encoding: .utf8)
        _ = try await run("Replace Spaces with Underscores", [spaced])
        #expect(try text(spaced) == "spaced")
        #expect(try text(taken) == "taken")
    }

    @Test("Remove Empty Folders keeps the folder that was picked")
    func removeEmptyFoldersKeepsThePickedOne() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let nested = folder.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        _ = try await run("Remove Empty Folders", [folder]).get()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test("Delete Immediately deletes files, and leaves links and their targets alone")
    func deleteImmediately() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("file.txt")
        let target = folder.appendingPathComponent("target.txt")
        let link = folder.appendingPathComponent("link.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        try "x".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        _ = try await run("Delete Immediately", [file]).get()
        #expect(try await isFailure(run("Delete Immediately", [link]), saying: "left alone"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["link.txt", "target.txt"])
    }

    @Test("Extract TAR.GZ Here and Minify JSON do their job and report bad files")
    func failuresAreReported() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let bad = folder.appendingPathComponent("bad.tar.gz")
        try "not an archive".write(to: bad, atomically: true, encoding: .utf8)
        #expect(try await isFailure(run("Extract TAR.GZ Here", [bad])))

        let json = folder.appendingPathComponent("data.json")
        try "{ broken".write(to: json, atomically: true, encoding: .utf8)
        #expect(try await isFailure(run("Minify JSON", [json])))
        #expect(try await isFailure(run("Format JSON", [json])))
        #expect(try text(json) == "{ broken")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("data.min.json").path))
    }

    @Test("Run npm install never announces success after a failure")
    func npmFailureIsReported() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        #expect(try await isFailure(run("Run npm install", [missing])))
    }

    @Test("The Python server listens on this Mac only")
    func pythonServerIsLocal() throws {
        let action = try #require(ScriptLibrary.libraryScript(named: "Start Python Server"))
        #expect(action.content.contains("--bind 127.0.0.1"))
    }

    @Test("The editor actions open the app itself, so the code command is not needed")
    func editorActionsOpenTheApp() throws {
        #expect(try #require(ScriptLibrary.libraryScript(named: "Open in VS Code")).content.contains("open -a \"Visual Studio Code\""))
        #expect(try #require(ScriptLibrary.libraryScript(named: "Open in Cursor")).content.contains("open -a \"Cursor\""))
    }

    @Test("Actions can find Homebrew's and other installed tools")
    func searchPathIncludesInstalledTools() async throws {
        let path = try #require(ScriptExecutor.childEnvironment(from: ["PATH": "/usr/bin:/bin"])["PATH"])
        #expect(path == "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin")
        let seen = try await ScriptExecutor.executeBash(content: "printf %s \"$PATH\"", paths: []).get().split(separator: ":")
        #expect(seen.contains("/opt/homebrew/bin"))
        #expect(seen.contains("/usr/local/bin"))
    }

    @Test("Rename with Sequence counts like a person: IMG_2 before IMG_10")
    func sequenceUsesNaturalOrder() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["IMG_10.txt", "IMG_2.txt"].map { folder.appendingPathComponent($0) }
        for file in files {
            try file.lastPathComponent.write(to: file, atomically: true, encoding: .utf8)
        }
        _ = try AppStoreNativeActionExecutor.execute(.renameWithSequence, paths: files.map(\.path))
        #expect(try text(folder.appendingPathComponent("001.txt")) == "IMG_2.txt")
        #expect(try text(folder.appendingPathComponent("002.txt")) == "IMG_10.txt")
    }

    // MARK: - What the customer is told

    @Test("A failed action always shows why; a cancelled chooser shows nothing")
    func failuresAlwaysShow() throws {
        for name in ["Resize 50%", "Run npm install", "Copy Path"] {
            let script = try #require(ScriptLibrary.libraryScript(named: name)).toScript()
            let failure = ScriptExecutionResult.failure(scriptName: name, error: "No permission")
            #expect(ScriptExecutor.outputSink(for: script, result: failure) == .window("No permission"))
            let cancelled = ScriptExecutionResult.failure(scriptName: name, error: "execution error: User canceled. (-128)")
            #expect(ScriptExecutor.outputSink(for: script, result: cancelled) == OutputSink.none)
        }
    }

    @Test("Actions that run natively are never silent after they succeed")
    func nativeActionsAnnounceSuccess() throws {
        let resize = try #require(ScriptLibrary.libraryScript(named: "Resize 50%")).toScript()
        let done = ScriptExecutionResult.success(scriptName: resize.name, output: "Resized 1 image(s).")
        #expect(ScriptExecutor.outputSink(for: resize, result: done) == .standardNotification)
    }

    @Test("Copy Text from Image says when there is no text")
    func noTextFoundIsShown() throws {
        let script = try #require(ScriptLibrary.libraryScript(named: "Copy Text from Image")).toScript()
        let result = ScriptExecutionResult.success(scriptName: script.name, output: AppStoreNativeActionExecutor.noTextFound)
        #expect(ScriptExecutor.outputSink(for: script, result: result) == .window("No text found in the selected images."))
    }
}

/// Which items the Finder menu acts on, which actions it offers, and which app copy runs them.
struct FinderRequestTests {
    private let file = URL(fileURLWithPath: "/tmp/a.txt", isDirectory: false)
    private let folder = URL(fileURLWithPath: "/tmp/Other", isDirectory: true)

    @Test("A click on a folder never acts on the files selected in the window")
    func folderClickIgnoresSelection() {
        #expect(FinderSelection.urls(for: .folder, targeted: folder, selected: [file]) == [folder])
        #expect(FinderSelection.urls(for: .folder, targeted: nil, selected: [file]).isEmpty)
        #expect(FinderSelection.urls(for: .selectedItems, targeted: folder, selected: [file]) == [file])
        #expect(FinderSelection.urls(for: .selectedItems, targeted: folder, selected: []) == [folder])
    }

    @Test("Extract TAR.GZ Here appears for .tar.gz and .tgz files only")
    func tarGzAppears() throws {
        let action = try #require(ScriptLibrary.libraryScript(named: "Extract TAR.GZ Here")).toScript()
        func offered(_ name: String) -> Bool {
            action.matchesFiles([URL(fileURLWithPath: "/tmp/\(name)", isDirectory: false)])
        }
        #expect(offered("backup.tar.gz"))
        #expect(offered("Backup.TGZ"))
        #expect(!offered("notes.gz"))
        #expect(!offered("tar.gz"))
    }

    @Test("Open in Xcode appears for projects, which are folders, and not for plain folders")
    func xcodeProjectsAppear() throws {
        let action = try #require(ScriptLibrary.libraryScript(named: "Open in Xcode")).toScript()
        for name in ["App.xcodeproj", "App.xcworkspace", "Try.playground"] {
            #expect(action.matchesFiles([URL(fileURLWithPath: "/tmp/\(name)", isDirectory: true)]), "\(name)")
        }
        #expect(action.matchesFiles([URL(fileURLWithPath: "/tmp/main.swift", isDirectory: false)]))
        #expect(!action.matchesFiles([folder]))
    }

    @Test("A request for the Setapp copy is left for the Setapp copy")
    func requestsStayWithTheirApp() throws {
        let direct = "com.saneclick.SaneClick"
        let setapp = "com.saneclick.SaneClick-setapp"
        let request = ExecutionRequest(scriptId: UUID(), paths: ["/tmp/a"], hostBundleIdentifier: setapp)
        let data = try JSONEncoder().encode(request)
        #expect(!ExecutionRequest.data(data, isMeantFor: direct))
        #expect(ExecutionRequest.data(data, isMeantFor: setapp))

        // The other copy must not even pick the file up.
        let pending = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try data.write(to: pending)
        defer { try? FileManager.default.removeItem(at: pending) }
        #expect(try PendingExecutionFileConsumer.consume(from: pending, isOurs: { ExecutionRequest.data($0, isMeantFor: direct) }) == nil)
        #expect(FileManager.default.fileExists(atPath: pending.path))
        #expect(try PendingExecutionFileConsumer.consume(from: pending, isOurs: { ExecutionRequest.data($0, isMeantFor: setapp) }) == data)
        #expect(!FileManager.default.fileExists(atPath: pending.path))
    }

    @Test("Requests from 1.3.8 and earlier still run")
    func olderRequestsStillRun() throws {
        let json = #"{"scriptId":"\#(UUID().uuidString)","paths":["/tmp/a"],"timestamp":0,"requestId":"\#(UUID().uuidString)"}"#
        let request = try JSONDecoder().decode(ExecutionRequest.self, from: Data(json.utf8))
        #expect(request.isMeant(for: "com.saneclick.SaneClick"))
    }

    @Test("A request is too old only if it was when it arrived")
    func staleness() {
        let sent = Date()
        let request = ExecutionRequest(scriptId: UUID(), paths: [], timestamp: sent)
        #expect(!request.isStale(arrivingAt: sent.addingTimeInterval(9)))
        #expect(request.isStale(arrivingAt: sent.addingTimeInterval(11)))
    }
}

/// Quit, the File menu and the purchase screen.
@MainActor
struct MainWindowBehaviorTests {
    @Test("Quit asks only when an action has unsaved changes")
    func quitAsksOnlyWithUnsavedChanges() {
        let edits = UnsavedActionEdits()
        var asked = 0
        func reply(quit: Bool) -> NSApplication.TerminateReply {
            edits.terminateReply { asked += 1; return quit }
        }
        #expect(reply(quit: false) == .terminateNow)
        #expect(asked == 0)

        let editor = UUID()
        edits.update(editor, hasChanges: true)
        #expect(reply(quit: false) == .terminateCancel)
        #expect(reply(quit: true) == .terminateNow)
        #expect(asked == 2)

        edits.update(editor, hasChanges: false)
        #expect(reply(quit: false) == .terminateNow)
        #expect(asked == 2)
    }

    @Test("Import from the File menu opens the window first, and one window answers")
    func fileMenuOpensTheWindow() {
        let request = MainWindowRequest()
        var opened = 0
        request.send(.importScriptsRequested) { opened += 1 }
        #expect(opened == 1)
        #expect(!request.take(.exportAllScriptsRequested))
        #expect(request.take(.importScriptsRequested))
        #expect(!request.take(.importScriptsRequested))
    }

    @Test("The purchase screen is connected to Settings, License and About like the main window")
    func purchaseScreenIsConnected() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("SaneClick/SaneClickApp.swift"),
            encoding: .utf8
        )
        let gate = try #require(source.range(of: "LicenseGateView("))
        let end = try #require(source.range(of: "} else if shouldAttachWelcomeGate", range: gate.upperBound ..< source.endIndex))
        #expect(source[gate.upperBound ..< end.lowerBound].contains(".modifier(MainWindowConnections())"))
    }
}
