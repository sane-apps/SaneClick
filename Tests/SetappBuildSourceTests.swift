import Foundation
import Testing

/// Pins SaneClick's Setapp build: its own targets and scheme, the permanent `-setapp` bundle IDs,
/// the team-prefixed app group (no provisioning profile), the Setapp framework in the Setapp app
/// only, no Sparkle, no trial, licence key or purchase, Setapp usage events and release notes,
/// a build that refuses to run without SaneClick's own Setapp public key, and direct and App Store
/// targets that never see any of it.
struct SetappBuildSourceTests {
    static let appBundleID = "com.saneclick.SaneClick-setapp"
    static let extensionBundleID = "com.saneclick.SaneClick-setapp.FinderSync"

    private static var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func read(_ relativePath: String) throws -> String {
        try String(contentsOf: projectRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private static func plist(_ relativePath: String) throws -> [String: Any] {
        let data = try Data(contentsOf: projectRoot.appendingPathComponent(relativePath))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// The text of one target in project.yml, from its two-space heading to the next one.
    private static func yamlTarget(_ name: String, in yml: String) throws -> String {
        let body = try #require(yml.range(of: "\ntargets:\n"))
        let start = try #require(yml.range(of: "\n  \(name):\n", range: body.lowerBound ..< yml.endIndex))
        var text = ""
        for line in yml[start.upperBound...].split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("  "), !line.hasPrefix("   ") { break }
            text += line + "\n"
        }
        return text
    }

    /// The text of one `isa = PBXNativeTarget` block in the generated project, found by its name.
    private static func nativeTarget(named name: String, in project: String) throws -> String {
        let marker = "/* \(name) */ = {\n\t\t\tisa = PBXNativeTarget;"
        let start = try #require(project.range(of: marker))
        let end = try #require(project.range(of: "\n\t\t};", range: start.upperBound ..< project.endIndex))
        return String(project[start.lowerBound ..< end.upperBound])
    }

    @Test("project.yml adds Release-Setapp, Setapp 5.6.0 and two universal Setapp targets with the -setapp bundle IDs")
    func projectSpec() throws {
        let yml = try Self.read("project.yml")
        #expect(yml.contains("  Release-Setapp: release\n"))
        #expect(yml.contains("url: https://github.com/MacPaw/Setapp-framework.git\n    exactVersion: 5.6.0"))
        #expect(yml.contains("  SaneClickSetapp:\n    build:\n      targets:\n        SaneClickSetapp: all\n        SaneClickExtensionSetapp: all"))
        #expect(yml.contains("    archive:\n      config: Release-Setapp"))

        let app = try Self.yamlTarget("SaneClickSetapp", in: yml)
        #expect(app.contains("PRODUCT_BUNDLE_IDENTIFIER: \(Self.appBundleID)\n"))
        #expect(app.contains("PRODUCT_NAME: SaneClick\n"))
        #expect(app.contains("INFOPLIST_FILE: SaneClick/Info-Setapp.plist"))
        #expect(app.contains("CODE_SIGN_ENTITLEMENTS: SaneClick/SaneClickSetapp.entitlements"))
        #expect(app.contains("SWIFT_ACTIVE_COMPILATION_CONDITIONS: \"$(inherited) SETAPP\""))
        #expect(app.contains("ARCHS: \"$(ARCHS_STANDARD)\""))
        #expect(app.contains("ONLY_ACTIVE_ARCH: NO"))
        #expect(app.contains("ENABLE_HARDENED_RUNTIME: YES"))
        #expect(app.contains("CODE_SIGN_IDENTITY: \"Developer ID Application\""))
        #expect(app.contains("PROVISIONING_PROFILE_SPECIFIER: \"\""))
        #expect(app.contains("- target: SaneClickExtensionSetapp\n        embed: true"))
        #expect(app.contains("- package: Setapp"))
        #expect(app.contains("- package: SaneUI"))
        #expect(!app.contains("package: Sparkle"), "the Setapp app must not link Sparkle")
        #expect(app.contains("scripts/setapp_public_key_check.sh"))
        #expect(app.contains("${SRCROOT}/Setapp/setappPublicKey.pem"))
        #expect(app.contains("${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/setappPublicKey.pem"))

        let ext = try Self.yamlTarget("SaneClickExtensionSetapp", in: yml)
        #expect(ext.contains("productType: com.apple.product-type.finder-sync-extension"))
        #expect(ext.contains("PRODUCT_BUNDLE_IDENTIFIER: \(Self.extensionBundleID)\n"))
        #expect(ext.contains("PRODUCT_NAME: SaneClickExtension\n"))
        #expect(ext.contains("CODE_SIGN_ENTITLEMENTS: SaneClickExtension/SaneClickExtension.entitlements"))
        #expect(ext.contains("SWIFT_ACTIVE_COMPILATION_CONDITIONS: \"$(inherited) SETAPP\""))
        #expect(ext.contains("ARCHS: \"$(ARCHS_STANDARD)\""))
        #expect(!ext.contains("package:"))

        for name in ["SaneClick", "SaneClickAppStore", "SaneClickExtension", "SaneClickTests", "SaneClickAppStoreScreenshotTests"] {
            let target = try Self.yamlTarget(name, in: yml)
            #expect(!target.contains("SETAPP"), "\(name) must not set the SETAPP flag")
            #expect(!target.contains("package: Setapp"), "\(name) must not link Setapp")
            #expect(!target.contains("-setapp"), "\(name) must keep its own bundle ID")
            #expect(!target.contains("Release-Setapp"), "\(name) must not configure Release-Setapp")
        }
        // The existing app targets keep the Setapp Info.plist out of their Resources.
        for name in ["SaneClick", "SaneClickAppStore"] {
            #expect(try Self.yamlTarget(name, in: yml).contains("- \"Info-Setapp.plist\""))
        }
    }

    @Test("Generated project: only the Setapp app links Setapp, and it does not link Sparkle")
    func generatedProject() throws {
        let project = try Self.read("SaneClick.xcodeproj/project.pbxproj")
        let setappApp = try Self.nativeTarget(named: "SaneClickSetapp", in: project)
        #expect(setappApp.contains("/* Setapp */"))
        #expect(setappApp.contains("/* SaneUI */"))
        #expect(!setappApp.contains("/* Sparkle */"))
        #expect(setappApp.contains("Check and copy Setapp public key"))

        let direct = try Self.nativeTarget(named: "SaneClick", in: project)
        #expect(direct.contains("/* Sparkle */"))
        #expect(!direct.contains("/* Setapp */"))
        let appStore = try Self.nativeTarget(named: "SaneClickAppStore", in: project)
        #expect(!appStore.contains("/* Setapp */"))
        #expect(!appStore.contains("/* Sparkle */"))

        #expect(project.contains("PRODUCT_BUNDLE_IDENTIFIER = \"\(Self.appBundleID)\";")
            || project.contains("PRODUCT_BUNDLE_IDENTIFIER = \(Self.appBundleID);"))
        #expect(project.contains("PRODUCT_BUNDLE_IDENTIFIER = \(Self.extensionBundleID);")
            || project.contains("PRODUCT_BUNDLE_IDENTIFIER = \"\(Self.extensionBundleID)\";"))
        #expect(!project.contains("Info-Setapp.plist in Resources"), "Info-Setapp.plist must never be copied into an app bundle")

        let scheme = try Self.read("SaneClick.xcodeproj/xcshareddata/xcschemes/SaneClickSetapp.xcscheme")
        #expect(scheme.contains("buildConfiguration = \"Release-Setapp\""))
        #expect(scheme.contains("BlueprintName = \"SaneClickSetapp\""))

        let resolved = try Self.read("SaneClick.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
        #expect(resolved.contains("\"identity\" : \"setapp-framework\""))
        #expect(resolved.contains("\"version\" : \"5.6.0\""))
    }

    @Test("Info-Setapp.plist: no Sparkle keys, Setapp update policy, universal, keywords and category")
    func infoPlist() throws {
        let info = try Self.plist("SaneClick/Info-Setapp.plist")
        for key in info.keys {
            #expect(!key.hasPrefix("SU"), "Sparkle key \(key) must not ship to Setapp")
        }
        #expect(info["CFBundleIdentifier"] as? String == "$(PRODUCT_BUNDLE_IDENTIFIER)")
        #expect(info["LSApplicationCategoryType"] as? String == "public.app-category.productivity")
        #expect(info["SaneDistributionChannel"] as? String == "setapp")
        #expect(info["MPSupportedArchitectures"] as? [String] == ["arm64", "x86_64"])
        let keywords = try #require(info["MDItemKeywords"] as? [String])
        #expect(keywords.count >= 5)
        #expect(keywords.contains("Finder right-click menu"))
        let policy = try #require(info["NSUpdateSecurityPolicy"] as? [String: Any])
        let allow = try #require(policy["AllowProcesses"] as? [String: Any])
        #expect(allow["MEHY5QF425"] as? [String] == ["com.setapp.DesktopClient.SetappAgent"])
        #expect(info["NSAppleEventsUsageDescription"] != nil)
        #expect(info["NSAppDataUsageDescription"] != nil)

        // The direct build keeps its Sparkle feed; only the Setapp plist drops it.
        let direct = try Self.plist("SaneClick/Info.plist")
        #expect(direct["SUFeedURL"] as? String == "https://saneclick.com/appcast.xml")
    }

    @Test("Setapp entitlements: same team-prefixed app group as the extension, no profile-only keys")
    func entitlements() throws {
        let app = try Self.plist("SaneClick/SaneClickSetapp.entitlements")
        let ext = try Self.plist("SaneClickExtension/SaneClickExtension.entitlements")
        let group = "M78L6FXD48.group.com.saneclick.app"
        #expect(app["com.apple.security.application-groups"] as? [String] == [group])
        #expect(ext["com.apple.security.application-groups"] as? [String] == [group])
        #expect(app["com.apple.security.app-sandbox"] as? Bool == false)
        #expect(app["keychain-access-groups"] == nil)
        #expect(app["com.apple.developer.icloud-container-identifiers"] == nil)
        #expect(app["com.apple.security.get-task-allow"] == nil)
        // Same group string the app and extension code use.
        #expect(try Self.read("Shared/MonitoredFolders.swift").contains("static let appGroupID = \"\(group)\""))
    }

    @Test("Swift: Setapp licence backend, no Sparkle, no mover, launch counters off, usage events wired")
    func swiftGuards() throws {
        let app = try Self.read("SaneClick/SaneClickApp.swift")
        #expect(app.contains("#elseif SETAPP\n        /// Setapp manages access and updates"))
        #expect(app.contains("purchaseBackend: .setapp,\n                keychain: KeychainService(service: \"\(Self.appBundleID)\"),\n                userDefaults: AppPreferences.defaults\n            )\n            service.checkCachedLicense()\n            return service"))
        #expect(app.contains("#if !DEBUG && !APP_STORE && !SETAPP\n            if SaneAppMover.moveToApplicationsFolderIfNeeded"))
        #expect(app.contains("SetappIntegration.showReleaseNotesIfNeeded()"))
        #expect(app.contains("SetappIntegration.mainWindowOpened()"))
        #expect(app.contains("SetappIntegration.appMenuOpened()"))
        #expect(!app.contains("EventTracker"))
        #expect(app.contains("#if !APP_STORE && !SETAPP\n            CommandGroup(after: .appInfo)"))
        #expect(app.contains("#if !APP_STORE && !SETAPP\n        private var directUpdateAction"))
        #expect(app.contains("#elseif SETAPP\n            \"Included with Setapp\""))
        #expect(!app.contains("import Sparkle"))

        let welcomeSetapp = try #require(app.components(separatedBy: "#elseif SETAPP\n            let totalCount").dropFirst().first)
        let welcomeSetappList = welcomeSetapp.components(separatedBy: "#else").first ?? ""
        #expect(!welcomeSetappList.localizedCaseInsensitiveContains("14 days"))
        #expect(!welcomeSetappList.localizedCaseInsensitiveContains("trial"))

        let update = try Self.read("SaneClick/Services/UpdateService.swift")
        #expect(update.contains("#if !APP_STORE && !SETAPP\nimport AppKit"))
        #expect(try Self.read("SaneClick/Views/SaneSparkleRow.swift").contains("#if !APP_STORE && !SETAPP"))
        #expect(try Self.read("SaneClick/DirectDistributionSupport.swift").hasPrefix("#if os(macOS) && !APP_STORE && !SETAPP"))

        let settings = try Self.read("SaneClick/Views/SettingsView.swift")
        #expect(settings.contains("#if !APP_STORE && !SETAPP\n            case updates = \"Updates\""))
        #expect(settings.contains("#if APP_STORE || SETAPP\n                [.general, .visibility, .license, .about]"))
        #expect(settings.contains("#if !APP_STORE && !SETAPP\n        private var updatesTab"))
        #expect(settings.contains("#if !APP_STORE && !SETAPP\n                automaticallyChecksForUpdates = updateService.automaticallyChecksForUpdates"))
        // Every UpdateService/updateService use in Settings sits after a SETAPP-excluding guard.
        #expect(!settings.contains("#if !APP_STORE\n                automaticallyChecksForUpdates"))
        #expect(settings.contains("#if SETAPP\n        // The Setapp build does not include Sparkle"))

        let menu = try Self.read("SaneClick/Services/MenuBarController.swift")
        #expect(menu.contains("#if !APP_STORE && !SETAPP\n        private var directUpdateAction"))
        #expect(menu.contains("SetappIntegration.appMenuOpened()"))

        let executor = try Self.read("SaneClick/Services/ScriptExecutor.swift")
        #expect(executor.contains("SetappIntegration.finderActionRequested()\n                    guard self.canExecute(script: script)"))
        #expect(executor.contains("#elseif SETAPP\n            service = LicenseService(\n                appName: \"SaneClick\",\n                purchaseBackend: .setapp"))

        // Every preview LicenseService has a Setapp branch, because DirectCopy.saneClick is direct-only.
        for file in ["ContentView", "SettingsView", "ScriptLibraryView", "ImportExportView"] {
            let source = try Self.read("SaneClick/Views/\(file).swift")
            #expect(source.contains("#elseif SETAPP\n        LicenseService(appName: \"SaneClick\", purchaseBackend: .setapp)"), "\(file) preview")
        }

        let integration = try Self.read("SaneClick/Support/SetappIntegration.swift")
        #expect(integration.contains("#if SETAPP\n    import Setapp\n#endif"))
        #expect(integration.components(separatedBy: "reportUsageEvent(.userInteraction)").count - 1 == 3)
        #expect(integration.contains("showReleaseNotesWindowIfNeeded()"))
    }

    @Test("Finder extension and status check find the Setapp host and extension by their own IDs")
    func extensionIdentity() throws {
        let finderSync = try Self.read("SaneClickExtension/FinderSync.swift")
        #expect(finderSync.contains("#if SETAPP\n    private let hostAppBundleIdentifier = \"\(Self.appBundleID)\"\n#else\n    private let hostAppBundleIdentifier = \"com.saneclick.SaneClick\"\n#endif"))
        #expect(!finderSync.contains("withBundleIdentifier: \"com.saneclick.SaneClick\""))
        #expect(finderSync.components(separatedBy: "withBundleIdentifier: hostAppBundleIdentifier").count - 1 == 3)

        let status = try Self.read("SaneClick/Services/ExtensionStatusService.swift")
        #expect(status.contains("#if SETAPP\n        static let extensionBundleId = \"\(Self.extensionBundleID)\""))
        #expect(status.contains("#else\n        static let extensionBundleId = \"com.saneclick.SaneClick.FinderSync\""))
    }

    @Test("Key guard: the Setapp build refuses a missing, malformed or borrowed public key")
    func publicKeyGuard() throws {
        let script = try Self.read("scripts/setapp_public_key_check.sh")
        #expect(script.contains("[ -f \"${KEY}\" ] || fail \"missing ${KEY}\""))
        #expect(script.contains("openssl pkey -pubin -in \"${KEY}\" -noout"))
        #expect(script.contains("SETAPP-PUBLIC-KEY-PLACEHOLDER"))
        // Keys Setapp issued to SaneBar, SaneHosts and SaneClip (Mac and iOS) are refused.
        for sha in [
            "0060bda18f2078a1374f3584aeedaee0383d1c7792828128faeedd9d0a6c76e9",
            "b411699f9d7e98df60e4778e40666ddf3eb58dd5516a5987feed673e15bc0ee9",
            "2abe5ed68ab41580c571b75bd0b8047a0c5d31d6dd3c5316527882bf6e860768",
            "bcd5de7669bbd777b316fa374c238195cfe5bf02cedad9bfee898b9ec6a9c49c"
        ] {
            #expect(script.contains(sha))
        }
        #expect(try Self.read("Setapp/README.md").contains("setappPublicKey.pem"))
    }

    @Test("No channel sends usage pings or stores ping markers (owner, 17 Dec 2026)")
    func noChannelSendsUsagePings() throws {
        // Usage events are off in direct, App Store and Setapp builds alike. The pinned SaneUI
        // (389ec1f or later) makes EventTracker a no-op; the app must not call it or keep markers.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var checked = 0
        for folder in ["SaneClick", "SaneClickExtension", "Shared"] {
            let dir = root.appendingPathComponent(folder)
            guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                let text = try String(contentsOf: file, encoding: .utf8)
                #expect(!text.contains("EventTracker"), "\(file.lastPathComponent)")
                #expect(!text.contains("dist.saneapps.com"), "\(file.lastPathComponent)")
                #expect(!text.contains("api/event"), "\(file.lastPathComponent)")
                checked += 1
            }
        }
        #expect(checked > 20)
        #expect(try Self.read("project.yml").contains("revision: e5d476741efedbf86d76f7df65970692cc96ff88"))
    }

    @Test("Setapp targets are 1.3.9 build 1311; direct and App Store targets share one build, 1310 or later")
    func setappBuildNumberBumped() throws {
        let yml = try Self.read("project.yml")
        for target in ["SaneClickSetapp", "SaneClickExtensionSetapp"] {
            #expect(try Self.yamlTarget(target, in: yml).contains("CURRENT_PROJECT_VERSION: \"1311\""))
            #expect(try Self.yamlTarget(target, in: yml).contains("MARKETING_VERSION: \"1.3.9\""))
        }
        // Direct and App Store releases move on their own schedule (1.3.9 is build 1310);
        // they must agree with each other and never fall below it.
        var builds: Set<Int> = []
        for target in ["SaneClick", "SaneClickAppStore", "SaneClickExtension"] {
            let block = try Self.yamlTarget(target, in: yml)
            let marker = "CURRENT_PROJECT_VERSION: \""
            let start = try #require(block.range(of: marker)).upperBound
            let digits = block[start...].prefix { $0.isNumber }
            try builds.insert(#require(Int(digits)))
        }
        #expect(builds.count == 1)
        #expect((builds.first ?? 0) >= 1310)
    }

    @Test(".saneprocess carries a Setapp block with the bundle ID, scheme and restrictions")
    func saneprocessBlock() throws {
        let manifest = try Self.read(".saneprocess")
        let block = try #require(manifest.components(separatedBy: "\nsetapp:\n").dropFirst().first)
        #expect(block.contains("bundle_id: \(Self.appBundleID)"))
        #expect(block.contains("scheme: SaneClickSetapp"))
        #expect(block.contains("configuration: Release-Setapp"))
        #expect(block.contains("public_key_path: Setapp/setappPublicKey.pem"))
        #expect(block.contains("no_sparkle: true"))
        #expect(block.contains("no_license_keys: true"))
        #expect(block.contains("no_demo_or_trial_mode: true"))
        // The direct manifest bundle ID is unchanged.
        #expect(manifest.contains("\nbundle_id: com.saneclick.SaneClick\n"))
    }

    @Test("The welcome stays open when access turns on at launch")
    func welcomeDoesNotCloseItself() throws {
        let app = try Self.read("SaneClick/SaneClickApp.swift")
        let welcome = try #require(app.components(separatedBy: "WelcomeGateView(").dropFirst().first)
        #expect(welcome.prefix(900).contains("autoDismissOnPro: false"))
    }
}
