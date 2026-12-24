import AppKit
import Foundation
@testable import SaneClick
import SaneUI
import SwiftUI
import Testing

@MainActor
struct VisualVerificationRenderTests {

    @Test("Workspace releases a restored license-sized native window")
    func workspaceReleasesLicenseSizedWindow() async throws {
        let licenseService = LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            directCopy: LicenseService.DirectCopy.saneClick
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: LicenseGateLayoutPolicy.frameSize),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        SaneWindowContentSync.hug(window, to: LicenseGateLayoutPolicy.frameSize)
        window.contentViewController = NSHostingController(
            rootView: ContentView(licenseService: licenseService)
                .environment(ScriptStore.shared)
                .environment(MonitoredFolderService.shared)
                .preferredColorScheme(.dark)
        )
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        let deadline = Date().addingTimeInterval(1)
        while (window.contentView?.frame.width ?? 0) < 1040, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect((window.contentView?.frame.width ?? 0) >= 1040)
        #expect(window.minSize.width >= 800)
        #expect(!window.styleMask.contains(.fullSizeContentView))
    }

    @Test("Render settings and custom action surfaces")
    func renderSettingsAndCustomActionSurfaces() async throws {
        let session = try #require(SaneClickTestSession.current)
        let outputDirectory = session.directory.appendingPathComponent("visual", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: false)

        let licenseService = LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            directCopy: LicenseService.DirectCopy.saneClick
        )
        let scriptStore = ScriptStore.shared
        let originalScripts = Array(scriptStore.scripts)
        let monitoredFolderService = MonitoredFolderService.shared
        let customScript = Script(name: "Zip And Upload", content: "echo custom", icon: "shippingbox")
        let replaceSpacesScript = try #require(
            ScriptLibrary.allScripts.first(where: { $0.name == "Replace Spaces with Underscores" })
        )
        let defaults = try #require(SaneClickSharedDefaults.userDefaults)
        let key = SaneClickSharedDefaults.showOpenMainWindowMenuItemKey
        let hadStoredValue = defaults.object(forKey: key) != nil
        let originalFooterValue = SaneClickSharedDefaults.showOpenMainWindowMenuItem(in: defaults)

        defer {
            resetScripts(in: scriptStore, to: originalScripts)
            if hadStoredValue {
                defaults.set(originalFooterValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        resetScripts(in: scriptStore, to: [customScript])
        monitoredFolderService.refresh()

        defaults.set(true, forKey: key)
        try await renderPNG(
            SettingsView(licenseService: licenseService, initialTab: .general)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark),
            size: CGSize(width: 860, height: 600),
            to: outputDirectory.appendingPathComponent("settings-footer-on.png")
        )

        defaults.set(false, forKey: key)
        try await renderPNG(
            SettingsView(licenseService: licenseService, initialTab: .general)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark),
            size: CGSize(width: 860, height: 600),
            to: outputDirectory.appendingPathComponent("settings-footer-off.png")
        )

        try await renderPNG(
            ContentView(licenseService: licenseService)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark),
            size: CGSize(width: 1040, height: 720),
            to: outputDirectory.appendingPathComponent("content-custom-actions.png")
        )

        resetScripts(in: scriptStore, to: ScriptLibrary.availableAllScripts.map { $0.toScript() })

        try await renderPNG(
            ContentView(licenseService: licenseService)
                .environment(scriptStore)
                .environment(monitoredFolderService)
                .preferredColorScheme(.dark),
            size: CGSize(width: 1040, height: 720),
            to: outputDirectory.appendingPathComponent("content-all-actions.png")
        )

        try await renderPNG(
            ScriptLibraryView(licenseService: licenseService)
                .environment(scriptStore)
                .preferredColorScheme(.dark),
            size: CGSize(width: 780, height: 680),
            to: outputDirectory.appendingPathComponent("library-all-actions.png")
        )

        // Use the sheet's own measured height, including its controls.
        for count in [0, 1, 5, 7] {
            let examples = (0..<count).map { index in
                index == 0 ? customScript : Script(
                    name: ["Archive Selection", "Build PDF", "Rename Photos", "Convert Preview", "Group Receipts", "Collect Notes"][index - 1],
                    content: "echo fixture",
                    icon: "doc.on.doc"
                )
            }
            let manager = CustomActionsManagerView(
                scripts: examples, onToggle: { _ in }, onEdit: { _ in }, onDelete: { _ in }
            ).preferredColorScheme(.dark)
            let size = NSHostingView(rootView: manager).fittingSize
            #expect(abs(size.width - 620) < 2)
            #expect(size.height > 115 && size.height < 535)
            if count <= 1 { #expect(size.height < 235) }
            try await renderPNG(
                manager, size: size,
                to: outputDirectory.appendingPathComponent(
                    count == 1 ? "custom-actions-manager.png" : "custom-actions-manager-\(count).png"
                )
            )
        }

        try await renderPNG(
            ScriptRow(
                script: Script(
                    name: replaceSpacesScript.name,
                    type: replaceSpacesScript.type,
                    content: replaceSpacesScript.content,
                    isEnabled: true,
                    icon: replaceSpacesScript.icon,
                    appliesTo: replaceSpacesScript.appliesTo,
                    fileExtensions: replaceSpacesScript.fileExtensions
                ),
                categoryColor: .orange,
                onToggle: {},
                onEdit: {},
                onDelete: {}
            )
            .padding(20)
            .frame(width: 720, height: 120)
            .background(Color.saneNavy),
            size: CGSize(width: 720, height: 120),
            to: outputDirectory.appendingPathComponent("replace-spaces-row.png")
        )

        // The window that shows what an action returned, and its failure state.
        let longOutput = (1 ... 14).map { "Invoice-\($0).pdf: 1,204 words, 6 pages" }.joined(separator: "\n")
        for (name, output, error) in [
            ("result-window", longOutput, String?.none),
            ("result-window-error", "", "Get File Info could not read \"Quarterly report.pdf\". The file may have been moved or renamed.")
        ] {
            try await renderPNG(
                TestOutputView(
                    scriptName: "Get File Info", output: output, error: error,
                    completedTitle: "Action Completed", failedTitle: "Action Failed"
                )
                .background(Color(nsColor: .windowBackgroundColor))
                .preferredColorScheme(.dark),
                size: CGSize(width: 500, height: 350),
                to: outputDirectory.appendingPathComponent("\(name).png")
            )
            #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("\(name).png").path))
        }

        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("settings-footer-on.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("settings-footer-off.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("content-custom-actions.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("content-all-actions.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("library-all-actions.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("custom-actions-manager.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appendingPathComponent("replace-spaces-row.png").path))
    }

    @Test("Render the expired trial gate")
    func renderExpiredTrialGate() async throws {
        let session = try #require(SaneClickTestSession.current)
        let outputDirectory = session.directory.appendingPathComponent("visual-gate", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: false)
        let suite = "com.saneclick.testing." + UUID().uuidString + ".case"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Date().addingTimeInterval(-30 * 86400).timeIntervalSince1970, forKey: "saneclick.pro_trial.started_at")
        let licenseService = LicenseService(
            appName: "SaneClick",
            checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
            keychain: EmptyKeychain(),
            directCopy: LicenseService.DirectCopy.saneClick,
            proTrial: .init(storageKeyPrefix: "saneclick.pro_trial"),
            userDefaults: defaults
        )
        #expect(licenseService.hasExpiredProTrial)
        let url = outputDirectory.appendingPathComponent("expired-gate.png")
        try await renderPNG(
            LicenseGateView(
                licenseService: licenseService,
                appIcon: "cursorarrow.click.2",
                expiredDetail: "Finder actions are off. Buy once to turn them back on.",
                sinceTrialUpdates: [
                    "First launch and Settings stay stable",
                    "Sidebar counts match how many actions are on",
                    "Cancel unsaved custom-action edits",
                    "Finder folder guidance stays visible"
                ]
            )
            .preferredColorScheme(.dark),
            size: LicenseGateLayoutPolicy.frameSize,
            to: url
        )
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    private func resetScripts(in store: ScriptStore, to scripts: [Script]) {
        for script in Array(store.scripts) {
            store.deleteScript(script)
        }

        for script in scripts {
            store.addScript(script)
        }
    }

    private func renderPNG<Content: View>(_ view: Content, size: CGSize, to url: URL) async throws {
        let controller = NSHostingController(rootView: view.frame(width: size.width, height: size.height))

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        defer {
            window.orderOut(nil)
            window.close()
        }
        window.backgroundColor = .windowBackgroundColor
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
        // Yield to the view's MainActor refresh. A silent Finder takes 600 ms.
        let wait = url.lastPathComponent.hasPrefix("settings-") ? 850 : 350
        try await Task.sleep(for: .milliseconds(wait))
        window.displayIfNeeded()
        controller.view.layoutSubtreeIfNeeded()

        let renderView = controller.view

        guard let bitmap = renderView.bitmapImageRepForCachingDisplay(in: renderView.bounds) else {
            Issue.record("Failed to render screenshot for \(url.lastPathComponent)")
            return
        }

        renderView.cacheDisplay(in: renderView.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            Issue.record("Failed to encode screenshot for \(url.lastPathComponent)")
            return
        }

        try png.write(to: url, options: .atomic)
        #if compiler(>=6.2)
            if #available(macOS 26, *) {
                Attachment.record(png, named: url.lastPathComponent)
            }
        #endif
    }
}

/// Never reads or writes the real keychain.
private struct EmptyKeychain: KeychainServiceProtocol {
    func bool(forKey _: String) throws -> Bool? { nil }
    func set(_: Bool, forKey _: String) throws {}
    func string(forKey _: String) throws -> String? { nil }
    func set(_: String, forKey _: String) throws {}
    func delete(_: String) throws {}
}
