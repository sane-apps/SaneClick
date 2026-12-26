import AppKit
import Foundation
import os.log
import SaneUI
@preconcurrency import UserNotifications

private let executorLogger = Logger(subsystem: "com.saneclick.SaneClick", category: "ScriptExecutor")

/// Result of script execution for UI feedback
struct ScriptExecutionResult {
    let scriptName: String
    let success: Bool
    let output: String
    let error: String?
    let timestamp: Date

    static func success(scriptName: String, output: String) -> ScriptExecutionResult {
        ScriptExecutionResult(scriptName: scriptName, success: true, output: output, error: nil, timestamp: Date())
    }

    static func failure(scriptName: String, error: String) -> ScriptExecutionResult {
        ScriptExecutionResult(scriptName: scriptName, success: false, output: "", error: error, timestamp: Date())
    }
}

protocol ExecutionRequestFileManaging {
    func fileExists(atPath path: String) -> Bool
    func moveItem(at sourceURL: URL, to destinationURL: URL) throws
    func removeItem(at URL: URL) throws
    func readData(at URL: URL) throws -> Data
}

extension FileManager: ExecutionRequestFileManaging {
    func readData(at URL: URL) throws -> Data {
        try Data(contentsOf: URL)
    }
}

enum PendingExecutionFileConsumer {
    static func consume(
        from pendingURL: URL,
        fileManager: ExecutionRequestFileManaging = FileManager.default,
        claimID: UUID = UUID(),
        isOurs: (Data) -> Bool = { _ in true }
    ) throws -> Data? {
        guard fileManager.fileExists(atPath: pendingURL.path) else { return nil }
        // Another copy of the app (direct or Setapp) claims its own requests.
        guard try isOurs(fileManager.readData(at: pendingURL)) else { return nil }

        // Rename within the App Group directory to atomically claim this request.
        // The Finder extension can safely write the next atomic request without
        // the host accidentally deleting it after reading the previous payload.
        let claimedURL = pendingURL
            .deletingLastPathComponent()
            .appendingPathComponent(".pending_execution.claimed-\(claimID.uuidString).json")
        try fileManager.moveItem(at: pendingURL, to: claimedURL)

        do {
            let data = try fileManager.readData(at: claimedURL)

            // Fail closed: a request is executable only after its claimed file
            // has been removed successfully, preventing duplicate execution.
            try fileManager.removeItem(at: claimedURL)
            return data
        } catch {
            // Restore the claim for a later attempt when no newer request has
            // taken the canonical pending path. Never execute on this failure.
            if !fileManager.fileExists(atPath: pendingURL.path) {
                try? fileManager.moveItem(at: claimedURL, to: pendingURL)
            }
            throw error
        }
    }
}

/// Where an action's output should be surfaced once it finishes.
/// This is the single, pure decision computed from a script's `outputMode`
/// (and, for `.standard`, the existing self-notification suppression), so the
/// surfacing logic stays unit-testable away from the side effects.
enum OutputSink: Equatable {
    case none // Surface nothing.
    case standardNotification // Today's "<name> completed/failed" notification path.
    case clipboard(String) // Copy this text to the clipboard.
    case notification(String) // Post a notification whose body is this text.
    case window(String) // Show this text in a result window.
}

/// Executes scripts with selected file paths
final class ScriptExecutor: @unchecked Sendable {
    static let shared = ScriptExecutor()

    /// Published execution results for UI to observe
    @MainActor static var lastResult: ScriptExecutionResult?

    /// Notification posted when execution completes
    static let executionCompletedNotification = Notification.Name("com.saneclick.executionCompleted")

    /// Notification posted when an action with `.showResult` finishes, so the host
    /// app can present a result window. `userInfo["result"]` carries the
    /// `ScriptExecutionResult`.
    static let showResultNotification = Notification.Name("com.saneclick.showResult")

    /// Output longer than this is trimmed before it goes into a notification body.
    static let notificationOutputLimit = 240

    /// File-based IPC: extension writes here, host app reads
    private static var pendingExecutionURL: URL? {
        guard SaneClickTestSession.current == nil else { return nil }
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "M78L6FXD48.group.com.saneclick.app"
        ) else {
            return nil
        }
        return containerURL.appendingPathComponent("pending_execution.json")
    }

    /// Lock file for cross-process synchronization
    private static var lockFileURL: URL? {
        guard SaneClickTestSession.current == nil else { return nil }
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "M78L6FXD48.group.com.saneclick.app"
        ) else {
            return nil
        }
        return containerURL.appendingPathComponent(".execution.lock")
    }

    private let queue = DispatchQueue(label: "com.saneclick.executor", qos: .userInitiated)

    /// Track recently processed request IDs to prevent duplicates
    private var processedRequestIds = Set<UUID>()
    private let processedIdsLock = NSLock()

    private init() {
        guard SaneClickTestSession.current == nil else { return }
        NSLog("[ScriptExecutor] Initializing with file-based IPC")
        executorLogger.info("Initializing ScriptExecutor")

        // Listen for execution signal from extension (notification is just a trigger)
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.saneclick.executeScript"),
            object: nil,
            // Not the main queue: it stays blocked while a "Run…?" question is open, and the
            // next request would wait there until it was too old to run.
            queue: nil
        ) { [weak self] _ in
            NSLog("[ScriptExecutor] Received executeScript signal, checking for pending request file...")
            self?.processPendingExecution()
        }
    }

    func processPendingExecutionAfterLaunchRequest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.processPendingExecution()
        }
    }

    /// Process pending execution request from file with proper locking
    private func processPendingExecution() {
        // Process on serial queue to prevent concurrent access from multiple triggers
        queue.async { [weak self] in
            self?.processPendingExecutionLocked()
        }
    }

    /// Actual processing with file locking - must be called on queue
    private func processPendingExecutionLocked() {
        guard let pendingURL = Self.pendingExecutionURL,
              let lockURL = Self.lockFileURL
        else {
            NSLog("[ScriptExecutor] No pending execution URL (App Group not available)")
            return
        }

        // Create lock file if needed
        if !FileManager.default.fileExists(atPath: lockURL.path) {
            FileManager.default.createFile(atPath: lockURL.path, contents: nil)
        }

        // Open lock file for exclusive locking
        let lockFd = open(lockURL.path, O_RDWR | O_CREAT, 0o644)
        guard lockFd >= 0 else {
            NSLog("[ScriptExecutor] Failed to open lock file")
            return
        }
        defer { close(lockFd) }

        // Try to acquire exclusive lock (non-blocking)
        guard flock(lockFd, LOCK_EX | LOCK_NB) == 0 else {
            // Another process holds the lock, skip this attempt
            return
        }
        defer { flock(lockFd, LOCK_UN) }

        do {
            guard let data = try PendingExecutionFileConsumer.consume(from: pendingURL, isOurs: {
                ExecutionRequest.data($0, isMeantFor: Bundle.main.bundleIdentifier)
            }) else {
                return
            }
            NSLog("[ScriptExecutor] Claimed pending execution request")

            // Decode request - handle missing requestId for backward compatibility
            let request: ExecutionRequest
            if let decoded = try? JSONDecoder().decode(ExecutionRequest.self, from: data) {
                request = decoded
            } else {
                // Legacy format without requestId - decode manually
                struct LegacyRequest: Codable {
                    let scriptId: UUID
                    let paths: [String]
                    let timestamp: Date
                }
                let legacy = try JSONDecoder().decode(LegacyRequest.self, from: data)
                request = ExecutionRequest(scriptId: legacy.scriptId, paths: legacy.paths, timestamp: legacy.timestamp)
            }

            // Check for duplicate request
            processedIdsLock.lock()
            let alreadyProcessed = processedRequestIds.contains(request.requestId)
            if !alreadyProcessed {
                processedRequestIds.insert(request.requestId)
            }
            processedIdsLock.unlock()

            if alreadyProcessed {
                NSLog("[ScriptExecutor] Ignoring duplicate request: \(request.requestId)")
                return
            }

            if request.isStale(arrivingAt: Date()) {
                NSLog("[ScriptExecutor] Ignoring stale request from \(request.timestamp)")
                return
            }

            NSLog("[ScriptExecutor] Processing request: scriptId=\(request.scriptId), requestId=\(request.requestId), itemCount=\(request.paths.count)")

            // Find and execute the script on main thread
            DispatchQueue.main.async {
                // License-gate windows never mount ContentView, so ScriptStore
                // would stay empty and Finder actions would miss. Load here so
                // a live trial or license can still run from the host app.
                ScriptStore.shared.loadIfNeeded()
                if let script = ScriptStore.shared.scripts.first(where: { $0.id == request.scriptId }) {
                    // A Finder right-click action is the core use Setapp counts.
                    SetappIntegration.finderActionRequested()
                    guard self.canExecute(script: script) else {
                        NSLog("[ScriptExecutor] Blocked Finder action without a valid license")
                        Task { @MainActor in
                            if self.currentLicenseService().hasExpiredProTrial {
                                WindowActionStorage.shared.showMainWindow()
                            }
                            let failure = ScriptExecutionResult.failure(scriptName: script.name, error: "This action requires a SaneClick purchase. Open Settings > License to buy or restore it.")
                            Self.lastResult = failure
                            ResultWindowPresenter.shared.present(failure)
                            NotificationCenter.default.post(name: Self.executionCompletedNotification, object: nil)
                        }
                        return
                    }

                    // Ask before running, if this action opts in. The decision
                    // (`shouldConfirm`) is pure and unit-tested; only the alert
                    // presentation here is non-headless. Cancel aborts the run.
                    if Self.shouldConfirm(script), !self.confirmRun(of: script, itemCount: request.paths.count) {
                        NSLog("[ScriptExecutor] User cancelled confirmed action: \(script.name)")
                        return
                    }

                    NSLog("[ScriptExecutor] Found script: \(script.name), executing...")
                    Task {
                        await self.execute(script: script, withPaths: request.paths)
                    }
                } else {
                    NSLog("[ScriptExecutor] Script not found for id: \(request.scriptId)")
                }
            }

            // Clean up old processed IDs periodically
            cleanupOldProcessedIds()
        } catch {
            NSLog("[ScriptExecutor] Failed to process pending execution: \(error)")
        }
    }

    @MainActor
    private func canExecute(script: Script) -> Bool {
        let license = currentLicenseService()
        #if APP_STORE
            if license.isPro { return true }
            return ActionCatalog.isAvailableInBasic(script)
        #else
            // A fresh LicenseService may not have isPro yet. Block only after
            // the 14-day trial has actually ended.
            return !license.hasExpiredProTrial
        #endif
    }

    @MainActor
    private func currentLicenseService() -> LicenseService {
        let service: LicenseService
        #if APP_STORE
            service = LicenseService(
                appName: "SaneClick",
                purchaseBackend: .appStore(productID: "com.saneclick.app.pro.actions.v4"),
                keychain: KeychainService(service: "com.saneclick.SaneClick")
            )
        #elseif SETAPP
            service = LicenseService(
                appName: "SaneClick",
                purchaseBackend: .setapp,
                keychain: KeychainService(service: "com.saneclick.SaneClick-setapp")
            )
        #else
            service = LicenseService(
                appName: "SaneClick",
                checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
                keychain: KeychainService(service: "com.saneclick.SaneClick"),
                directCopy: LicenseService.DirectCopy.saneClick,
                proTrial: .init(storageKeyPrefix: "saneclick.pro_trial")
            )
        #endif
        service.checkCachedLicense()
        return service
    }

    #if DEBUG && !APP_STORE && !SETAPP
        @MainActor
        func currentLicenseServiceForTesting() -> LicenseService { currentLicenseService() }
    #endif

    /// Keep the set of processed request IDs small
    private func cleanupOldProcessedIds() {
        // Simple cleanup: if we have too many IDs, clear them all
        // (A more sophisticated approach would track timestamps per ID)
        processedIdsLock.lock()
        if processedRequestIds.count > 100 {
            processedRequestIds.removeAll()
        }
        processedIdsLock.unlock()
    }

    /// Execute a script with the given file paths
    func execute(script: Script, withPaths paths: [String]) async {
        let result: Result<String, ScriptError>
        #if APP_STORE
            result = executeAppStoreAction(script: script, paths: paths)
        #else
            if let nativeAction = AppStoreNativeAction(script: script), nativeAction.requiresNativeRuntime {
                result = executeNativeAction(nativeAction, paths: paths)
            } else {
                result = switch script.type {
                case .bash:
                    await Self.executeBash(content: script.content, paths: paths)
                case .applescript:
                    await Self.executeAppleScript(content: script.content, paths: paths)
                case .automator:
                    await executeAutomator(workflowPath: script.content, paths: paths)
                }
            }
        #endif

        // Create execution result for UI
        let executionResult: ScriptExecutionResult = switch result {
        case let .success(output):
            .success(scriptName: script.name, output: output)
        case let .failure(error):
            .failure(scriptName: script.name, error: error.localizedDescription)
        }

        // Update on main thread and post notification
        await MainActor.run {
            ScriptExecutor.lastResult = executionResult
            NotificationCenter.default.post(
                name: ScriptExecutor.executionCompletedNotification,
                object: nil,
                userInfo: ["result": executionResult]
            )
        }

        // Surface the output according to the action's chosen output mode. The
        // decision (which sink) is pure and unit-tested; only acting on it here
        // touches AppKit/notifications. Acting on a non-standard sink replaces
        // the standard completion notification so we never double-notify.
        await surface(sink: Self.outputSink(for: script, result: executionResult), result: executionResult, script: script)
    }

    // MARK: - Output Surfacing

    /// Pure decision: where this action's output should go once it finishes.
    /// `.standard` keeps the existing behavior, including the self-notification
    /// suppression (scripts that already raise their own notification stay silent).
    /// Any explicitly chosen mode overrides that suppression and surfaces the
    /// result the way the user asked.
    static func outputSink(for script: Script, result: ScriptExecutionResult) -> OutputSink {
        if !result.success {
            let error = result.error ?? "The action could not be completed."
            // The customer pressed Cancel in a chooser or dialog: nothing went wrong.
            if error.contains("(-128)") { return .none }
            // Finder may be the only visible app, and notification delivery is optional.
            return .window(error)
        }
        return switch script.outputMode {
        case .standard:
            if result.output == AppStoreNativeActionExecutor.noTextFound {
                .window(result.output)
            } else {
                // Scripts that raise their own notification (display notification /
                // osascript -e) stay silent so we don't double up. Any explicit mode
                // below overrides this suppression.
                scriptSelfNotifies(script) ? .none : .standardNotification
            }
        case .copyResult:
            .clipboard(result.output)
        case .notifyResult:
            .notification(result.output)
        case .showResult:
            .window(result.output)
        }
    }

    // MARK: - Run Confirmation

    /// Pure decision: should the user be asked to confirm before this action runs?
    /// Kept as a function (not just a property read) so it stays a unit-testable
    /// seam and a future policy can extend it without touching call sites.
    static func shouldConfirm(_ script: Script) -> Bool {
        script.confirmBeforeRun
    }

    /// Presents the confirmation alert and returns whether the user chose to run.
    /// This is intentionally the only non-headless part of the confirmation flow;
    /// the decision of *whether* to confirm lives in `shouldConfirm`.
    @MainActor
    private func confirmRun(of script: Script, itemCount: Int) -> Bool {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        let itemWord = itemCount == 1 ? "item" : "items"
        alert.messageText = "Run \"\(script.name)\" on \(itemCount) \(itemWord)?"
        alert.informativeText = "This action is set to ask before running."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")

        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Acts on a previously decided `OutputSink`. Kept off the pure decision path
    /// so the decision stays testable.
    private func surface(sink: OutputSink, result: ScriptExecutionResult, script: Script) async {
        guard SaneClickTestSession.current == nil else { return }
        switch sink {
        case .none:
            break
        case .standardNotification:
            maybeNotifyUser(for: result, script: script)
        case let .clipboard(text):
            await MainActor.run {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
            }
            // Confirm the copy itself, since clipboard writes are otherwise silent.
            postResultNotification(title: script.name, body: "Result copied to clipboard")
        case let .notification(text):
            let body = Self.truncatedForNotification(text)
            postResultNotification(title: script.name, body: body.isEmpty ? "Finished (no output)" : body)
        case .window:
            await MainActor.run {
                NotificationCenter.default.post(
                    name: Self.showResultNotification,
                    object: nil,
                    userInfo: ["result": result]
                )
            }
        }
    }

    /// Trim output to a notification-friendly length.
    static func truncatedForNotification(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > notificationOutputLimit else { return trimmed }
        let endIndex = trimmed.index(trimmed.startIndex, offsetBy: notificationOutputLimit)
        return String(trimmed[trimmed.startIndex ..< endIndex]) + "…"
    }

    // MARK: - User Notifications

    private func maybeNotifyUser(for result: ScriptExecutionResult, script: Script) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "showActionNotifications") == nil {
            defaults.set(true, forKey: "showActionNotifications")
        }

        guard defaults.bool(forKey: "showActionNotifications") else { return }
        guard shouldNotify(for: script) else { return }

        let body = if result.success {
            "\(script.name) completed"
        } else if let error = result.error {
            "\(script.name) failed: \(error)"
        } else {
            "\(script.name) failed"
        }

        postNotification(title: "SaneClick", body: body)
    }

    /// Posts a result-bearing notification for an explicitly chosen output mode
    /// (copy/notify). Unlike `maybeNotifyUser`, this intentionally does NOT gate
    /// on `showActionNotifications` or the self-notification suppression: the user
    /// opted this action into surfacing its result, so we always honor that.
    private func postResultNotification(title: String, body: String) {
        postNotification(title: title, body: body)
    }

    /// Builds and delivers a `UNUserNotification`, requesting authorization the
    /// first time. Shared by the standard completion path and the result modes.
    private func postNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted {
                        center.add(request)
                    }
                }
            case .authorized, .provisional:
                center.add(request)
            default:
                break
            }
        }
    }

    private func shouldNotify(for script: Script) -> Bool {
        !Self.scriptSelfNotifies(script)
    }

    /// Pure helper: does this script raise its own notification (so SaneClick's
    /// standard completion notification would be redundant)? Actions that run
    /// natively never call `osascript`, so they are never treated as self-notifying
    /// even though their library content references it. Used by both `outputSink(.standard)` and
    /// `shouldNotify`.
    static func scriptSelfNotifies(_ script: Script) -> Bool {
        if let nativeAction = AppStoreNativeAction(script: script) {
            #if APP_STORE
                return false
            #else
                if nativeAction.requiresNativeRuntime { return false }
            #endif
        }

        let lowerContent = script.content.lowercased()
        return lowerContent.contains("display notification") || lowerContent.contains("osascript -e")
    }

    // MARK: - Execution Methods

    #if !APP_STORE
        private final class ProcessPipeCollector: @unchecked Sendable {
            let pipe = Pipe()

            private let completion = DispatchGroup()
            private let lock = NSLock()
            private var buffer = Data()
            private var finished = false

            init() {
                completion.enter()
                pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                    self?.consume(handle.availableData)
                }
            }

            func finish(before deadline: DispatchTime) -> Data? {
                guard completion.wait(timeout: deadline) == .success else { return nil }
                lock.lock()
                defer { lock.unlock() }
                return buffer
            }

            func cancel() {
                pipe.fileHandleForReading.readabilityHandler = nil
                finishOnce()
            }

            private func consume(_ data: Data) {
                guard !data.isEmpty else {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    finishOnce()
                    return
                }

                lock.lock()
                buffer.append(data)
                lock.unlock()
            }

            private func finishOnce() {
                lock.lock()
                guard !finished else {
                    lock.unlock()
                    return
                }
                finished = true
                lock.unlock()
                completion.leave()
            }
        }

        /// Apps opened from Finder do not see Homebrew's and other tools' usual folders.
        /// They go last, so the Mac's own tools still win.
        static func childEnvironment(
            from environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> [String: String] {
            var result = environment
            var folders = (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
            for folder in ["/opt/homebrew/bin", "/usr/local/bin"] where !folders.contains(folder) {
                folders.append(folder)
            }
            result["PATH"] = folders.joined(separator: ":")
            return result
        }

        static func runProcess(
            executableURL: URL,
            arguments: [String],
            standardInput: Data? = nil
        ) -> Result<String, ScriptError> {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            process.environment = childEnvironment()

            let outputCollector = ProcessPipeCollector()
            let errorCollector = ProcessPipeCollector()
            process.standardOutput = outputCollector.pipe
            process.standardError = errorCollector.pipe

            let inputPipe = standardInput == nil ? nil : Pipe()
            process.standardInput = inputPipe

            do {
                try process.run()
                outputCollector.pipe.fileHandleForWriting.closeFile()
                errorCollector.pipe.fileHandleForWriting.closeFile()

                if let standardInput, let inputPipe {
                    inputPipe.fileHandleForWriting.write(standardInput)
                    inputPipe.fileHandleForWriting.closeFile()
                }

                process.waitUntilExit()
                // A background descendant can inherit either pipe after this command exits.
                // Bound only the final drain, never the command's own running time.
                let drainDeadline = DispatchTime.now() + .seconds(2)
                guard let outputData = outputCollector.finish(before: drainDeadline),
                      let errorData = errorCollector.finish(before: drainDeadline)
                else {
                    outputCollector.cancel()
                    errorCollector.cancel()
                    return .failure(.executionFailed(
                        "A background process kept the command output open. Redirect its output and try again."
                    ))
                }
                let output = String(data: outputData, encoding: .utf8) ?? ""

                guard process.terminationStatus != 0 else {
                    return .success(output)
                }

                let errorOutput = String(data: errorData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let message = if let errorOutput, !errorOutput.isEmpty {
                    errorOutput
                } else {
                    "Command exited with status \(process.terminationStatus)."
                }
                return .failure(.executionFailed(message))
            } catch {
                outputCollector.cancel()
                errorCollector.cancel()
                inputPipe?.fileHandleForWriting.closeFile()
                return .failure(.launchFailed(error.localizedDescription))
            }
        }

        static func executeBash(content: String, paths: [String]) async -> Result<String, ScriptError> {
            Self.runProcess(
                executableURL: URL(fileURLWithPath: "/bin/bash"),
                arguments: ["-c", content, "bash"] + paths
            )
        }

        static func executeAppleScript(content: String, paths: [String]) async -> Result<String, ScriptError> {
            let fullScript = """
            on run argv
                \(content)
            end run
            """

            return Self.runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/osascript"),
                arguments: ["-e", fullScript] + paths
            )
        }

        private func executeAutomator(workflowPath: String, paths: [String]) async -> Result<String, ScriptError> {
            guard FileManager.default.fileExists(atPath: workflowPath) else {
                return .failure(.workflowNotFound(workflowPath))
            }

            let pathsString = paths.joined(separator: "\n")
            return Self.runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/automator"),
                arguments: [workflowPath],
                standardInput: pathsString.data(using: .utf8)
            )
        }

        /// Runs a native-runtime action (OCR/PDF/copy-path variants plus the
        /// native-preferred image transforms) on the direct build. The direct
        /// build is non-sandboxed, so no `MonitoredFolders.beginAccess` scope is
        /// needed — these actions only read, copy to the clipboard, or write new
        /// files next to the source (image transforms write a new file via
        /// `uniqueDestinationURL` and never edit the original).
        private func executeNativeAction(_ action: AppStoreNativeAction, paths: [String]) -> Result<String, ScriptError> {
            do {
                return try .success(AppStoreNativeActionExecutor.execute(action, paths: paths))
            } catch let error as ScriptError {
                return .failure(error)
            } catch {
                return .failure(.executionFailed(error.localizedDescription))
            }
        }
    #else

        private func executeAppStoreAction(script: Script, paths: [String]) -> Result<String, ScriptError> {
            guard let action = AppStoreNativeAction(script: script) else {
                return .failure(.executionFailed("This action is not available in the App Store build."))
            }

            guard let accessScope = MonitoredFolders.beginAccess(for: paths) else {
                return .failure(.executionFailed("Add the selected folder to Monitored Folders in Settings first."))
            }
            defer { accessScope.stop() }

            do {
                return try .success(AppStoreNativeActionExecutor.execute(action, paths: paths))
            } catch let error as ScriptError {
                return .failure(error)
            } catch {
                return .failure(.executionFailed(error.localizedDescription))
            }
        }
    #endif
}

// MARK: - Errors

enum ScriptError: Error, LocalizedError {
    case launchFailed(String)
    case executionFailed(String)
    case workflowNotFound(String)

    var errorDescription: String? {
        switch self {
        case let .launchFailed(reason):
            "Failed to launch script: \(reason)"
        case let .executionFailed(reason):
            "Script execution failed: \(reason)"
        case let .workflowNotFound(path):
            "Automator workflow not found: \(path)"
        }
    }
}
