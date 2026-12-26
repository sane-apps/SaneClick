import AppKit
import Foundation
import SaneUI
import SwiftUI
import Testing
@testable import SaneClick

private final class ExtensionRefreshCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func increment() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}

struct ExtensionStatusRefreshRegressionTests {
    @MainActor
    @Test("Returning to SaneClick refreshes Finder extension status")
    func returningToSaneClickRefreshesExtensionStatus() async throws {
        #if DEBUG
            let center = NotificationCenter.default
            let counter = ExtensionRefreshCounter()
            let token = center.addObserver(
                forName: ExtensionStatusService.testRefreshNotification,
                object: nil,
                queue: .main
            ) { _ in
                counter.increment()
            }
            defer { center.removeObserver(token) }

            let licenseService = LicenseService(
                appName: "SaneClick",
                checkoutURL: LicenseService.directCheckoutURL(appSlug: "saneclick"),
                directCopy: LicenseService.DirectCopy.saneClick
            )
            let controller = NSHostingController(
                rootView: SettingsView(licenseService: licenseService, initialTab: .general)
                    .environment(ScriptStore.shared)
                    .environment(MonitoredFolderService.shared)
                    .preferredColorScheme(.dark)
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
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

            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            controller.view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(1200))
            let before = counter.count

            center.post(name: NSApplication.didBecomeActiveNotification, object: NSApplication.shared)
            try await Task.sleep(for: .milliseconds(400))

            #expect(counter.count > before, "Returning to the app did not refresh extension status")
        #endif
    }
}
