import Foundation
@testable import SaneClick
import Testing

@MainActor
@Suite(.serialized)
struct MonitoredFolderRegressionTests {
    #if DEBUG && !APP_STORE
        @Test("A fresh direct install seeds standard folders into empty monitoring storage")
        func freshDirectInstallSeedsStandardFolders() throws {
            try withFreshMonitoredFolderStore { home in
                let folders = MonitoredFolders.load()
                let paths = Set(folders.map { $0.url.standardizedFileURL.path })

                #expect(!folders.isEmpty)
                for name in ["Desktop", "Documents", "Downloads", "Pictures", "Movies"] {
                    let expected = home.appendingPathComponent(name, isDirectory: true).standardizedFileURL.path
                    #expect(paths.contains(expected), "Missing default folder \(name)")
                }
                #expect(!paths.contains { $0.hasPrefix(home.appendingPathComponent("Library").path + "/") })

                let reloadedPaths = Set(MonitoredFolders.load().map { $0.url.standardizedFileURL.path })
                #expect(reloadedPaths == paths)
            }
        }

        @Test("An emptied monitoring list stays empty until the user adds a folder")
        func userManagedMonitoringListIsNotReseeded() throws {
            try withFreshMonitoredFolderStore { home in
                try MonitoredFolders.save([])
                #expect(MonitoredFolders.load().isEmpty)

                let custom = home.appendingPathComponent("Client Work", isDirectory: true)
                try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: false)
                let added = try MonitoredFolders.addFolder(url: custom, to: [])
                let expected = custom.standardizedFileURL.path

                #expect(added.map { $0.url.standardizedFileURL.path } == [expected])
                #expect(MonitoredFolders.load().map { $0.url.standardizedFileURL.path } == [expected])
            }
        }

        private func withFreshMonitoredFolderStore(_ body: (URL) throws -> Void) throws {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("saneclick-folders-" + UUID().uuidString, isDirectory: true)
            let home = root.appendingPathComponent("home", isDirectory: true)
            let storage = root.appendingPathComponent("monitored_folders.json")
            let suiteName = "com.saneclick.tests.monitored." + UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suiteName))

            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            for name in ["Desktop", "Documents", "Downloads", "Pictures", "Movies"] {
                try FileManager.default.createDirectory(
                    at: home.appendingPathComponent(name, isDirectory: true),
                    withIntermediateDirectories: false
                )
            }

            defer {
                defaults.removePersistentDomain(forName: suiteName)
                try? FileManager.default.removeItem(at: root)
            }
            try MonitoredFolders.$testStore.withValue((storage, suiteName, home)) {
                try body(home)
            }
        }
    #endif
}
