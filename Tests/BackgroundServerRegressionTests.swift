import AppKit
import Foundation
@testable import SaneClick
import Testing

/// Runs the real action on a spare port, with `echo` standing in for the browser.
struct BackgroundServerRegressionTests {
    private func run(port: Int, server: String? = nil) throws -> Result<String, ScriptError> {
        let script = try #require(ScriptLibrary.libraryScript(named: "Start Python Server"))
        var content = script.content
            .replacingOccurrences(of: "PORT=8000", with: "PORT=\(port)")
            .replacingOccurrences(of: #"open "http"#, with: #"echo "OPENED http"#)
        #expect(content.contains("PORT=\(port)") && content.contains("OPENED"))
        if let server { content = content.replacingOccurrences(of: "python3 -m http.server", with: server) }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("saneclick-server-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        return ScriptExecutor.runProcess(
            executableURL: URL(fileURLWithPath: "/bin/bash"),
            arguments: ["-c", content, "bash", directory.path]
        )
    }

    @Test("Start Python Server opens the page, then says when the port is taken")
    func serverStartsOnceThenReportsAPortInUse() throws {
        let port = Int.random(in: 20000 ..< 40000)
        defer {
            _ = ScriptExecutor.runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/pkill"),
                arguments: ["-f", "http.server \(port) --bind 127.0.0.1"]
            )
        }
        #expect(try run(port: port).get().contains("OPENED http://127.0.0.1:\(port)"))
        guard case let .failure(error) = try run(port: port) else {
            Issue.record("A second server on the same port must fail")
            return
        }
        #expect(error.localizedDescription.contains("already in use"))
    }

    @Test("Start Python Server says so when the server cannot start")
    func serverThatStopsIsReported() throws {
        guard case let .failure(error) = try run(port: Int.random(in: 40000 ..< 49000), server: "/usr/bin/false") else {
            Issue.record("A server that stops at once must fail")
            return
        }
        #expect(error.localizedDescription.contains("did not start"))
    }
}
