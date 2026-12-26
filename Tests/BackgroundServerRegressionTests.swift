import AppKit
import Foundation
@testable import SaneClick
import Testing

struct BackgroundServerRegressionTests {
    @Test("Start Python Server returns without waiting for the background child")
    func backgroundServerReleasesOutputPipes() throws {
        let script = try #require(
            ScriptLibrary.developerScripts.first { $0.name == "Start Python Server" }
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("saneclick-server-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Replace the real server and browser with a child that writes to the
        // action's output streams. That output must not leak into the result.
        let child = "/bin/sh -c 'printf child-output; sleep 1'"
        let content = script.content
            .replacingOccurrences(of: "python3 -m http.server 8000", with: child)
            .replacingOccurrences(of: #"open "http://localhost:8000""#, with: "true")
        #expect(content != script.content)

        let result = ScriptExecutor.runProcess(
            executableURL: URL(fileURLWithPath: "/bin/bash"),
            arguments: ["-c", content, "bash", directory.path]
        )

        switch result {
        case let .success(output):
            #expect(!output.contains("child-output"))
        case let .failure(error):
            Issue.record("Background action did not finish cleanly: \(error)")
        }
    }
}
