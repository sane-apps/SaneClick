import Foundation
import SaneUI
import SwiftUI
import Testing
@testable import SaneClick

struct ExtensionStatusTests {

    @Test("Finder replies finish early and a silent probe expires")
    func finderProbeDeadlines() async {
        let center = DistributedNotificationCenter.default()
        let request = Notification.Name("com.saneclick.test.request." + UUID().uuidString)
        let response = Notification.Name("com.saneclick.test.response." + UUID().uuidString)
        let clock = ContinuousClock()
        let responder = center.addObserver(forName: request, object: nil, queue: .main) { _ in
            DistributedNotificationCenter.default().postNotificationName(
                response, object: nil, userInfo: nil, deliverImmediately: true
            )
        }
        let start = clock.now
        let replied = await ExtensionStatusService.probe(request: request, response: response, timeout: .seconds(3))
        center.removeObserver(responder)
        #expect(replied)
        #expect(clock.now - start < .seconds(2))

        let silent = clock.now
        let expired = await ExtensionStatusService.probe(request: request, response: response, timeout: .milliseconds(60))
        #expect(!expired)
        #expect(clock.now - silent >= .milliseconds(55))
    }

    @Test("Cancelling a Finder check releases the waiter without a reply")
    func cancelFinderProbe() async {
        let task = Task {
            await ExtensionStatusService.probe(
                request: Notification.Name("com.saneclick.test." + UUID().uuidString),
                response: Notification.Name("com.saneclick.test." + UUID().uuidString),
                timeout: .seconds(4)
            )
        }
        try? await Task.sleep(for: .milliseconds(20))
        let start = ContinuousClock.now
        task.cancel()
        let replied = await task.value
        #expect(!replied)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @MainActor
    @Test("Restart waits for Finder to quit and requests exactly one relaunch")
    func finderRelaunch() async {
        var checks = 0
        var launches = 0
        let opened = await FinderControl.reopenAfterExit(attempts: 3, exited: {
            checks += 1
            return checks == 2
        }, reopen: {
            launches += 1
            return true
        })
        #expect(opened)
        let blocked = await FinderControl.reopenAfterExit(attempts: 1, exited: { false }, reopen: {
            launches += 1
            return true
        })
        #expect(!blocked)
        #expect(launches == 1)
    }

    @Test("pluginkit output parser detects enabled extension")
    func parsePluginkitEnabledOutput() {
        let output = """
        +    com.saneclick.SaneClick.FinderSync(1.1.0)\tUUID\t2026-03-16 23:01:17 +0000\t/Applications/SaneClick.app/Contents/PlugIns/SaneClickExtension.appex
         (1 plug-in)
        """

        #expect(ExtensionStatusService.parsePluginKitEnabled(output) == true)
    }

    @Test("pluginkit output parser rejects disabled extension")
    func parsePluginkitDisabledOutput() {
        let output = """
        -    com.saneclick.SaneClick.FinderSync(1.1.0)\tUUID\t2026-03-16 23:01:17 +0000\t/Applications/SaneClick.app/Contents/PlugIns/SaneClickExtension.appex
         (1 plug-in)
        """

        #expect(ExtensionStatusService.parsePluginKitEnabled(output) == false)
    }

    @Test("scene phase auto-refreshes when app becomes active again")
    func refreshOnSceneActivation() {
        #expect(
            ExtensionStatusService.shouldRefreshStatusOnScenePhaseChange(
                oldPhase: .inactive,
                newPhase: .active
            ) == true
        )
        #expect(
            ExtensionStatusService.shouldRefreshStatusOnScenePhaseChange(
                oldPhase: .background,
                newPhase: .active
            ) == true
        )
    }

    @Test("scene phase does not refresh for non-activation transitions")
    func noRefreshForNonActivationTransitions() {
        #expect(
            ExtensionStatusService.shouldRefreshStatusOnScenePhaseChange(
                oldPhase: .active,
                newPhase: .inactive
            ) == false
        )
        #expect(
            ExtensionStatusService.shouldRefreshStatusOnScenePhaseChange(
                oldPhase: .inactive,
                newPhase: .background
            ) == false
        )
    }

    // MARK: - ExtensionStatus Enum Tests

    @Test("ExtensionStatus.active is usable")
    func activeStatusIsUsable() {
        let status = ExtensionStatus.active
        #expect(status.isUsable == true)
        #expect(status.statusText == "Extension Active")
        #expect(status.icon == "checkmark.circle.fill")
        #expect(status.color == "green")
    }

    @Test("ExtensionStatus.enabledNotRunning is usable")
    func enabledNotRunningStatusIsUsable() {
        let status = ExtensionStatus.enabledNotRunning
        #expect(status.isUsable == true)
        #expect(status.statusText == "Extension Enabled (Restart Finder)")
        #expect(status.icon == "clock.fill")
        #expect(status.color == "orange")
    }

    @Test("ExtensionStatus.disabled is not usable")
    func disabledStatusIsNotUsable() {
        let status = ExtensionStatus.disabled
        #expect(status.isUsable == false)
        #expect(status.statusText == "Extension Disabled")
        #expect(status.icon == "exclamationmark.triangle.fill")
        #expect(status.color == "red")
    }

    @Test("ExtensionStatus equality works")
    func statusEquality() {
        #expect(ExtensionStatus.active == ExtensionStatus.active)
        #expect(ExtensionStatus.active != ExtensionStatus.disabled)
    }

    @Test("Finder onboarding permission exposes live status and recovery guidance")
    @MainActor
    func finderOnboardingPermissionUsesLiveStatus() throws {
        var status = ExtensionStatus.disabled
        var openedSettings = false
        let config = SaneClickWelcomePermission.make(
            statusProvider: { status },
            openSettings: { openedSettings = true }
        )
        let section = try #require(config.sections.first)

        #expect(config.title == "Finder Extension")
        #expect(section.grantedMessage?.contains("Try in Finder") == true)
        #expect(section.initiallyGranted == false)
        #expect(section.actionLabel == "Manage Finder Extension")
        #expect(section.actionHint?.contains("Restart Finder") == true)
        section.action?()
        #expect(openedSettings)

        status = .enabledNotRunning
        #expect(section.refreshGranted?() == true)
    }

    @Test("Direct trial describes the full action library")
    func directTrialDescribesFullActionLibrary() {
        #if !APP_STORE
            let benefits = SaneClickWelcomeCopy.proFeatures.map { $0.1 }
            let total = ScriptLibrary.availableAllScripts.count
            #expect(benefits.contains("\(total) built-in Finder actions"))
            #expect(benefits.contains { $0.localizedCaseInsensitiveContains("more built-in Finder actions") } == false)
        #endif
    }

    @Test("Running-process pattern matches the extension but never pgrep itself")
    func runningProcessPatternNeverSelfMatches() throws {
        let pattern = ExtensionStatusService.runningProcessPattern
        #expect(
            pattern.contains("SaneClickExtension") == false,
            "Pattern must not contain the literal target or concurrent pgrep runs match each other"
        )
        let regex = try NSRegularExpression(pattern: pattern)
        let appexCommandLine =
            "/Applications/SaneClick.app/Contents/PlugIns/SaneClickExtension.appex/Contents/MacOS/SaneClickExtension"
        let matches = regex.numberOfMatches(
            in: appexCommandLine,
            range: NSRange(appexCommandLine.startIndex..., in: appexCommandLine)
        )
        #expect(matches >= 1, "Pattern must still match the real extension process")
    }

    @Test("Blocking status check never runs inside view evaluation")
    func statusCheckNeverRunsInViewEvaluation() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let settingsSource = try String(
            contentsOf: projectRoot.appendingPathComponent("SaneClick/Views/SettingsView.swift"),
            encoding: .utf8
        )
        let appSource = try String(
            contentsOf: projectRoot.appendingPathComponent("SaneClick/SaneClickApp.swift"),
            encoding: .utf8
        )
        #expect(settingsSource.contains("@State private var extensionStatus: ExtensionStatus = .disabled"))
        #expect(settingsSource.contains("@State private var extensionStatus = ExtensionStatusService.checkStatus()") == false)
        #expect(appSource.contains("private let welcomePermissionConfig: WelcomeGatePermissionConfig"))
        #expect(appSource.contains("WelcomeGateState.initialPresentation()"))
        #expect(appSource.contains("permissionConfig: welcomePermissionConfig"))
        #expect(appSource.contains("permissionConfig: SaneClickWelcomePermission.make()") == false)
    }

    // MARK: - ScriptExecutionResult Tests

    @Test("ScriptExecutionResult success factory works")
    func successResultFactory() {
        let result = ScriptExecutionResult.success(scriptName: "Test", output: "Hello")

        #expect(result.scriptName == "Test")
        #expect(result.success == true)
        #expect(result.output == "Hello")
        #expect(result.error == nil)
    }

    @Test("ScriptExecutionResult failure factory works")
    func failureResultFactory() {
        let result = ScriptExecutionResult.failure(scriptName: "Test", error: "Something went wrong")

        #expect(result.scriptName == "Test")
        #expect(result.success == false)
        #expect(result.output == "")
        #expect(result.error == "Something went wrong")
    }

    // MARK: - ScriptError Tests

    @Test("ScriptError has correct descriptions")
    func scriptErrorDescriptions() {
        let launchError = ScriptError.launchFailed("Permission denied")
        #expect(launchError.errorDescription?.contains("Permission denied") == true)

        let execError = ScriptError.executionFailed("Exit code 1")
        #expect(execError.errorDescription?.contains("Exit code 1") == true)

        let workflowError = ScriptError.workflowNotFound("/path/to/workflow")
        #expect(workflowError.errorDescription?.contains("/path/to/workflow") == true)
    }
}

struct FinderWalkthroughTests {
    @Test("Registration alone never means the live extension is responding")
    func distinguishesRegistrationAndResponse() {
        #expect(ExtensionStatusService.resolvedStatus(enabled: true, responded: false) == .enabledNotRunning)
        #expect(ExtensionStatusService.resolvedStatus(enabled: true, responded: true) == .active)
        #expect(ExtensionStatusService.resolvedStatus(enabled: false, responded: true) == .active)
        #if APP_STORE
            #expect(ExtensionStatusService.resolvedStatus(enabled: false, responded: false) == .unconfirmed)
        #else
            #expect(ExtensionStatusService.resolvedStatus(enabled: false, responded: false) == .disabled)
        #endif
    }

    @Test("Sample verifies a genuine timestamped copy and preserves existing files")
    func datedSample() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let existing = directory.appendingPathComponent("Draft.txt")
        try Data("Customer file".utf8).write(to: existing)
        let sample = try FinderSample.create(in: directory)
        let second = try FinderSample.create(in: directory)
        #expect(sample.file != second.file)
        #expect(try sample.verifiedCopy() == nil)
        _ = try AppStoreNativeActionExecutor.execute(.duplicateWithTimestamp, paths: [sample.file.path])
        let result = try sample.verifiedCopy()
        let duplicate = try #require(result)
        #expect(duplicate != sample.file)
        #expect(try Data(contentsOf: existing) == Data("Customer file".utf8))
        #expect(try second.verifiedCopy() == nil)
        try Data("modified".utf8).write(to: duplicate)
        #expect(try sample.verifiedCopy() == nil)
        try FileManager.default.removeItem(at: duplicate)
        try FileManager.default.createSymbolicLink(at: duplicate, withDestinationURL: sample.file)
        #expect(try sample.verifiedCopy() == nil)
    }
}
