import FinderSync
import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif

/// Service to check the status of the Finder Sync extension
enum ExtensionStatusService {
    /// Bundle identifier of the Finder Sync extension
    #if SETAPP
        static let extensionBundleId = "com.saneclick.SaneClick-setapp.FinderSync"
    #else
        static let extensionBundleId = "com.saneclick.SaneClick.FinderSync"
    #endif

    static func parsePluginKitEnabled(_ output: String) -> Bool {
        output
            .split(whereSeparator: \.isNewline)
            .contains { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.hasPrefix("+") && trimmed.contains(extensionBundleId)
            }
    }

    private static func pluginKitOutput() -> String? {
        let process = Process()
        let pipe = Pipe()

        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = ["-m", "-v", "-i", extensionBundleId]
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return nil
        }
    }

    static func isExtensionEnabled() -> Bool {
        #if !APP_STORE
            if let output = pluginKitOutput(), parsePluginKitEnabled(output) { return true }
        #endif
        return FIFinderSyncController.isExtensionEnabled
    }

    /// A registered extension may not be serving Finder yet. The sandbox cannot
    /// query other processes. Ask the extension directly and bound the wait.
    static func liveStatus() async -> ExtensionStatus {
        let answered = await probe(request: FinderExtensionProbe.request, response: FinderExtensionProbe.response)
        if answered { return .active }
        return resolvedStatus(enabled: isExtensionEnabled(), responded: false)
    }

    /// Subscribe before asking. Buffer an immediate answer, keep the original
    /// timeout for silence, and remove the observer on every exit path.
    static func probe(
        request: Notification.Name, response: Notification.Name,
        timeout: Duration = .milliseconds(600)
    ) async -> Bool {
        guard !Task.isCancelled else { return false }
        let center = DistributedNotificationCenter.default()
        let (events, reply) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let observer = center.addObserver(forName: response, object: nil, queue: .main) { _ in
            reply.yield()
        }
        let deadline = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            reply.finish()
        }
        defer {
            center.removeObserver(observer)
            deadline.cancel()
            reply.finish()
        }
        center.postNotificationName(request, object: nil, userInfo: nil, deliverImmediately: true)
        var iterator = events.makeAsyncIterator()
        return await iterator.next() != nil
    }

    static func resolvedStatus(enabled: Bool, responded: Bool) -> ExtensionStatus {
        if responded { return .active }
        if enabled { return .enabledNotRunning }
        #if APP_STORE
            // FinderSync has reported false while enabled. Avoid a false denial.
            return .unconfirmed
        #else
            return .disabled
        #endif
    }

    /// pgrep pattern for the extension process. The bracket form matches
    /// "SaneClickExtension" in other processes' command lines but never matches
    /// the pgrep process itself, so concurrent refreshes cannot report each
    /// other as a running extension.
    static let runningProcessPattern = "[S]aneClickExtension"

    /// Check if the extension process is currently running
    static func isExtensionRunning() -> Bool {
        #if !APP_STORE
            let process = Process()
            let pipe = Pipe()

            process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            process.arguments = ["-f", runningProcessPattern]
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                process.waitUntilExit()

                return process.terminationStatus == 0
            } catch {
                return false
            }
        #else
            // Synchronous callers have no live probe result.
            return false
        #endif
    }

    /// Combined status check
    static func checkStatus() -> ExtensionStatus {
        resolvedStatus(enabled: isExtensionEnabled(), responded: isExtensionRunning())
    }

    #if canImport(SwiftUI)
        static func shouldRefreshStatusOnScenePhaseChange(oldPhase: ScenePhase, newPhase: ScenePhase) -> Bool {
            oldPhase != .active && newPhase == .active
        }
    #endif

    #if DEBUG
        static let testRefreshNotification = Notification.Name("com.saneclick.tests.extensionStatusRefresh")
    #endif
}

/// Extension status states
enum ExtensionStatus: Equatable {
    case active // Enabled and running
    case enabledNotRunning // Enabled but Finder hasn't loaded it yet
    case unconfirmed
    case disabled // Not enabled in System Settings

    var isUsable: Bool {
        self == .active || self == .enabledNotRunning
    }

    var statusText: String {
        switch self {
        case .active:
            "Extension Active"
        case .enabledNotRunning:
            "Extension Enabled (Restart Finder)"
        case .unconfirmed:
            "Check Finder Settings"
        case .disabled:
            "Extension Disabled"
        }
    }

    var icon: String {
        switch self {
        case .active:
            "checkmark.circle.fill"
        case .enabledNotRunning:
            "clock.fill"
        case .unconfirmed, .disabled:
            "exclamationmark.triangle.fill"
        }
    }

    var color: String {
        switch self {
        case .active:
            "green"
        case .enabledNotRunning, .unconfirmed:
            "orange"
        case .disabled:
            "red"
        }
    }
}
