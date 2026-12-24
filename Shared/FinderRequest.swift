import Foundation

/// Execution request the Finder extension writes to the App Group container and the
/// host app reads (DistributedNotificationCenter strips userInfo between processes).
struct ExecutionRequest: Codable {
    let scriptId: UUID
    let paths: [String]
    let timestamp: Date
    let requestId: UUID // Unique ID to prevent duplicate processing
    /// The app this request is for. The direct and Setapp copies share one container,
    /// so each must leave the other's requests alone. Nil in requests from 1.3.8 and earlier.
    let hostBundleIdentifier: String?

    /// A request older than this when it arrives is dropped.
    static let maximumAge: TimeInterval = 10

    init(
        scriptId: UUID,
        paths: [String],
        timestamp: Date = Date(),
        requestId: UUID = UUID(),
        hostBundleIdentifier: String? = nil
    ) {
        self.scriptId = scriptId
        self.paths = paths
        self.timestamp = timestamp
        self.requestId = requestId
        self.hostBundleIdentifier = hostBundleIdentifier
    }

    func isMeant(for bundleIdentifier: String?) -> Bool {
        hostBundleIdentifier == nil || hostBundleIdentifier == bundleIdentifier
    }

    func isStale(arrivingAt now: Date) -> Bool {
        now.timeIntervalSince(timestamp) > Self.maximumAge
    }

    /// True unless the data is clearly a request for another copy of the app.
    static func data(_ data: Data, isMeantFor bundleIdentifier: String?) -> Bool {
        guard let request = try? JSONDecoder().decode(ExecutionRequest.self, from: data) else { return true }
        return request.isMeant(for: bundleIdentifier)
    }
}

/// Which items a Finder menu acts on, and which actions suit them. Shared so the
/// extension and the app agree, and so the tests can check it.
enum FinderSelection {
    enum Click {
        case selectedItems
        /// The empty space of a window, or a folder in the sidebar.
        case folder
    }

    /// A folder click must never act on files that happen to be selected in the window.
    static func urls(for click: Click, targeted: URL?, selected: [URL]) -> [URL] {
        switch click {
        case .selectedItems where !selected.isEmpty:
            selected
        case .selectedItems, .folder:
            targeted.map { [$0] } ?? []
        }
    }

    /// Compares the end of the name, so "tar.gz" works. Projects and playgrounds are
    /// folders, so a folder with a listed extension counts; other folders are ignored.
    static func matches(_ urls: [URL], extensions: [String], requireAll: Bool) -> Bool {
        let suffixes = Set(extensions.map {
            "." + $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }).filter { $0.count > 1 }
        func hasListedExtension(_ url: URL) -> Bool {
            let name = url.lastPathComponent.lowercased()
            return suffixes.contains { name.hasSuffix($0) && name.count > $0.count }
        }

        let candidates = urls.filter { !$0.hasDirectoryPath || hasListedExtension($0) }
        guard !candidates.isEmpty else { return false }
        return requireAll ? candidates.allSatisfy(hasListedExtension) : candidates.contains(where: hasListedExtension)
    }
}
