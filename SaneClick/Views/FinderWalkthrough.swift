import AppKit
import SaneUI
import SwiftUI

/// A separate, user-visible folder for each run. Never overwrite, rename or
/// delete customer files. Finder performs the real action on just this sample.
struct FinderSample {
    let file: URL
    private let contents: Data

    static func create(in folder: URL) throws -> FinderSample {
        let folderName = "SaneClick Sample " + UUID().uuidString.prefix(8)
        let directory = folder.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let url = directory.appendingPathComponent("Draft.txt")
        let data = Data("A practice file from SaneClick. You can delete this folder after the demo.\n".utf8)
        try data.write(to: url, options: .withoutOverwriting)
        return FinderSample(file: url, contents: data)
    }

    func verifiedCopy() throws -> URL? {
        let folder = file.deletingLastPathComponent()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        func isSample(_ url: URL) throws -> Bool {
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, values.isSymbolicLink == false, values.fileSize == contents.count else { return false }
            return try Data(contentsOf: url) == contents
        }
        guard try isSample(file) else { return nil }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return try files.first { url in
            guard url.lastPathComponent.range(of: #"^Draft_\d{8}_\d{6}\.txt$"#, options: .regularExpression) != nil else {
                return false
            }
            return try isSample(url)
        }
    }
}

struct FinderWalkthrough: View {
    let licenseService: LicenseService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ScriptStore.self) private var scripts
    @Environment(MonitoredFolderService.self) private var folders
    @State private var status: ExtensionStatus?
    @State private var sample: FinderSample?
    @State private var copyName: String?
    @State private var hint: String?
    @State private var checking = false
    @State private var showingBatch = false
    @State private var showBenefits = false

    private let sampleNames = ["Cover.jpg", "Intro.jpg", "Notes.jpg"]

    private var duplicateEnabled: Bool {
        guard let action = ScriptLibrary.libraryScript(named: "Duplicate with Timestamp") else { return false }
        return scripts.scripts.contains { $0.isEnabled && ActionCatalog.isLibraryRecord($0, matching: action) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Try SaneClick in Finder").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeFinderGuide")
            }
            Divider()
            finderCheck
            Divider()
            datedCopy
            Divider()
            batchPreview
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 560, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.saneNavy)
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: ScriptExecutor.executionCompletedNotification)) { _ in
            if sample != nil {
                checkCopy()
                Task { await refresh() }
            }
        }
        .sheet(isPresented: $showBenefits) {
            ProUpsellView(feature: ProFeature.organizationScripts, licenseService: licenseService)
                .preferredColorScheme(.dark)
        }
    }

    /// One icon column, so the three step titles start on the same line.
    private func stepTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 22)
            Text(title)
        }
    }

    private var finderCheck: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepTitle("1. Check Finder", icon: status?.icon ?? "hourglass")
                .font(.headline)
                .foregroundStyle(status == .active ? Color.green : Color.saneAccent)
            if status == .active {
                Text("The extension is responding. Try the sample to check the menu.")
            } else if status == .disabled {
                Text("Turn on SaneClick in Finder Extensions, then return here.")
            } else if status != nil {
                Text("Finder hasn’t responded. Check that SaneClick is enabled. If it is, relaunch Finder.")
            }
            HStack {
                if status != .active {
                    Button("Manage Finder Extension") { FinderControl.manageExtension() }
                        .accessibilityIdentifier("manageFinderExtension")
                    if status == .enabledNotRunning || status == .unconfirmed {
                        Button(FinderControl.repairLabel) {
                            Task {
                                await FinderControl.restartFinder()
                                await refresh()
                            }
                        }
                        .accessibilityIdentifier("guideRepairFinder")
                    }
                }
                Button(checking ? "Checking…" : "Check Again") { Task { await refresh() } }
                    .disabled(checking)
                    .accessibilityIdentifier("guideCheckFinder")
            }
        }
    }

    private var datedCopy: some View {
        VStack(alignment: .leading, spacing: 10) {
            stepTitle("2. Keep a dated copy", icon: "doc.on.doc")
                .font(.headline)
                .foregroundStyle(Color.saneAccent)
            if let copyName {
                Text("You kept Draft.txt and created \(copyName).")
                    .fontWeight(.medium).foregroundStyle(.green)
                Text("You can delete the sample folder in Finder.")
            } else if sample != nil {
                Text(SaneClickSharedDefaults.foldersInRightClickMenu()
                    ? "Right-click Draft.txt in Finder. Choose Duplicate with Timestamp under Essentials or your custom group, then return here."
                    : "Right-click Draft.txt in Finder. Choose Duplicate with Timestamp, then return here.")
            } else if !duplicateEnabled {
                Button("Enable Duplicate with Timestamp") {
                    if let script = ScriptLibrary.libraryScript(named: "Duplicate with Timestamp") {
                        scripts.setLibraryScript(script, isEnabled: true)
                    }
                }
                .accessibilityIdentifier("enableDatedCopy")
            } else {
                Text("Choose a monitored folder. We’ll create a sample folder with Draft.txt inside. You can delete it after the demo.")
            }
            HStack {
                if let sample {
                    Button("Show in Finder") { reveal(sample) }
                        .accessibilityIdentifier("revealFinderSample")
                    if copyName == nil {
                        Button("Check for Copy") { checkCopy() }
                            .accessibilityIdentifier("verifyDatedCopy")
                    }
                } else if duplicateEnabled {
                    if !folders.folders.isEmpty {
                        Menu("Create Sample In…") {
                            ForEach(folders.folders) { folder in
                                Button(folder.path) { createSample(in: folder.url) }
                                    .accessibilityIdentifier("sampleFolder-\(folder.id)")
                            }
                        }
                        .fixedSize()
                        .accessibilityIdentifier("createFinderSample")
                    }
                    Button("Add Monitored Folder…") { folders.addFolders() }
                        .accessibilityIdentifier("guideAddFolder")
                }
            }
            if let message = hint ?? folders.lastError {
                Text(message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var batchPreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                showingBatch.toggle()
            } label: {
                stepTitle("3. Preview batch rename", icon: showingBatch ? "chevron.down" : "chevron.right")
                    .font(.headline)
                    .foregroundStyle(Color.saneAccent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("previewBatchRename")
            if showingBatch {
                Text("Rename with Sequence numbers a whole set in one step. This preview leaves your files untouched.")
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 5) {
                    ForEach(sampleNames.indices, id: \.self) { index in
                        GridRow {
                            Text(sampleNames[index])
                            Image(systemName: "arrow.right").foregroundStyle(.white.opacity(0.9))
                            Text(String(format: "%03d.jpg", index + 1)).fontWeight(.semibold)
                        }
                    }
                }
                if licenseService.isPro {
                    Text("Find Rename with Sequence in Files & Folders.")
                } else {
                    Button("Unlock batch rename") { showBenefits = true }
                        .buttonStyle(.borderedProminent)
                        .tint(.saneAccentDeep)
                        .accessibilityIdentifier("unlockBatchRename")
                }
            }
        }
    }

    private func refresh() async {
        guard !checking else { return }
        checking = true
        status = await ExtensionStatusService.liveStatus()
        checking = false
        if sample != nil, copyName == nil { checkCopy() }
    }

    private func createSample(in folder: URL) {
        let scope = MonitoredFolders.beginAccess(for: [folder.path])
        defer { scope?.stop() }
        do {
            let created = try FinderSample.create(in: folder)
            sample = created
            hint = nil
            reveal(created)
        } catch {
            hint = "Couldn’t create a sample here. Check folder access or choose another folder."
        }
    }

    private func reveal(_ sample: FinderSample) {
        NSWorkspace.shared.activateFileViewerSelecting([sample.file])
    }

    private func checkCopy() {
        guard let sample else { return }
        let scope = MonitoredFolders.beginAccess(for: [sample.file.path])
        defer { scope?.stop() }
        do {
            copyName = try sample.verifiedCopy()?.lastPathComponent
            hint = copyName == nil ? "No matching copy yet. Check Finder above and enable Duplicate with Timestamp in the library." : nil
        } catch {
            hint = "Couldn’t read the sample. Check the folder and its access in Settings."
        }
    }
}
