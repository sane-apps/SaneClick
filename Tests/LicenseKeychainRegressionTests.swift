import Foundation
@testable import SaneClick
import SaneUI
import Testing

struct LicenseKeychainRegressionTests {
    private struct KeychainNamespace: Equatable {
        let service: String?
        let accessGroup: String?
    }

    @MainActor
    @Test("Host app and Finder execution use the same direct license Keychain namespace")
    func directLicenseKeychainNamespaceIsShared() throws {
        #if DEBUG && !APP_STORE && !SETAPP
            let hostService = SaneClickApp().directLicenseServiceForTesting
            let finderService = ScriptExecutor.shared.currentLicenseServiceForTesting()
            let hostNamespace = try keychainNamespace(for: hostService)
            let finderNamespace = try keychainNamespace(for: finderService)

            #expect(hostNamespace.service == "com.saneclick.SaneClick")
            #expect(
                hostNamespace.accessGroup == nil,
                "The direct build must not depend on a data-protection access group"
            )
            #expect(
                finderNamespace == hostNamespace,
                "Finder-triggered actions read a different Keychain namespace than Settings"
            )
        #endif
    }

    @MainActor
    private func keychainNamespace(for service: LicenseService) throws -> KeychainNamespace {
        let serviceMirror = Mirror(reflecting: service)
        let keychain = try #require(
            serviceMirror.descendant("keychain") ?? serviceMirror.descendant("_keychain")
        )
        let mirror = Mirror(reflecting: keychain)
        return KeychainNamespace(
            service: mirror.descendant("service") as? String,
            accessGroup: mirror.descendant("accessGroup") as? String
        )
    }
}
