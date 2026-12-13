import Foundation
import Combine

struct WallpaperFile: Identifiable, Hashable, Sendable {
    let url: URL
    let formattedSize: String
    let modifiedAt: Date

    init(url: URL, fileSize: Int?, modifiedAt: Date) {
        self.url = url
        self.formattedSize = fileSize.map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } ?? "—"
        self.modifiedAt = modifiedAt
    }

    var id: String { url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

@MainActor
final class WallpaperLibrary: ObservableObject {
    @Published private(set) var files: [WallpaperFile] = []
    @Published var statusMessage = "" {
        didSet { if !statusMessage.isEmpty { appendLog(statusMessage) } }
    }
    @Published private(set) var logs: [String] = []
    @Published private(set) var isConnecting = false
    @Published private(set) var isImporting = false
    var isBusy: Bool { isApplying || isConnecting || isImporting }
    @Published private(set) var isApplying = false
    @Published private(set) var lastApplyCopied = false
    @Published private(set) var isConnected = false
    @Published private(set) var engineManager: EngineManager

    func selectEngine(_ engine: EngineManager.EngineChoice) {
        guard !isBusy else { return }
        engineManager.select(engine)
        UserDefaults.standard.set(engine.rawValue, forKey: "engineSelection")
        isConnected = false
        statusMessage = ""
        appendLog("Engine: manually selected \(engine.rawValue); no automatic engine discovery")
    }

    private let fileManager = FileManager.default
    private var refreshGeneration = 0
    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    init() {
        let savedChoice = UserDefaults.standard.string(forKey: "engineSelection")
            .flatMap { EngineManager.EngineChoice(rawValue: $0) }
        engineManager = EngineManager(selectedEngine: savedChoice)
        if UserDefaults.standard.bool(forKey: "saveLogs") {
            logs = UserDefaults.standard.stringArray(forKey: "savedLogs") ?? []
        }
        setupLogger()
        refresh()
    }

    func appendLog(_ line: String) {
        guard !line.isEmpty else { return }
        logs.append(line)
        if logs.count > 200 { logs.removeFirst(logs.count - 200) }
        if UserDefaults.standard.bool(forKey: "saveLogs") {
            UserDefaults.standard.set(logs, forKey: "savedLogs")
        }
    }

    func setLogPersistence(_ enabled: Bool) {
        if enabled { UserDefaults.standard.set(logs, forKey: "savedLogs") }
        else { UserDefaults.standard.removeObject(forKey: "savedLogs") }
    }

    func clearLogs() {
        logs.removeAll()
        UserDefaults.standard.removeObject(forKey: "savedLogs")
    }

    func connect() {
        guard !isBusy else { return }
        guard let selectedChoice = engineManager.selectedEngine else {
            statusMessage = String(localized: "engine_none_selected")
            return
        }
        isConnecting = true
        statusMessage = String(localized: "apply_connecting")
        appendLog("Engine: manually probing \(selectedChoice.rawValue) on \(ProcessInfo.processInfo.operatingSystemVersionString); compatibility is unverified")
        let current = engineManager
        Task.detached(priority: .userInitiated) {
            var manager = current
            let engine = Hotd0gWallpaperEngine(choice: selectedChoice)
            let probe = manager.probe(engine)
            let probedManager = manager
            let probeStatus = probe.status
            let serviceConnected = probe.serviceConnected
            let selectedID = manager.selectedEngine?.rawValue ?? "none"
            await MainActor.run {
                self.engineManager = probedManager
                self.isConnected = serviceConnected
                self.isConnecting = false
                switch probeStatus {
                case .readyForAttempt: self.statusMessage = String(localized: "engine_probe_ready")
                case .needsSystemCapability: self.statusMessage = String(localized: "engine_probe_store")
                case .initializationFailed(let reason): self.statusMessage = String(format: String(localized: "engine_probe_failed"), reason)
                case .notChecked: self.statusMessage = String(localized: "engine_probe_needed")
                }
                self.appendLog("Engine: probe=\(String(describing: probeStatus)), selected=\(selectedID)")
            }
        }
    }

    func openPosterBoard() {
        guard !isBusy else { return }
        let opened = hd_open_posterboard()
        statusMessage = opened ? String(localized: "posterboard_open_requested") : String(localized: "posterboard_open_failed")
    }

    private func setupLogger() {
        hd_set_logger { [weak self] line in
            guard let text = line, !text.isEmpty else { return }
            Task { @MainActor in
                self?.appendLog(text)
            }
        }
    }

    func refresh() {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let directory = documentsURL

        // Keep directory enumeration and metadata reads off the main actor. This is
        // especially noticeable after importing large archives or with a large library.
        Task.detached(priority: .utility) {
            do {
                let resourceKeys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
                let urls = try FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: Array(resourceKeys),
                    options: [.skipsHiddenFiles]
                )
                let discovered = urls.compactMap { url -> WallpaperFile? in
                    guard ["tendies", "zip"].contains(url.pathExtension.lowercased()),
                          let values = try? url.resourceValues(forKeys: resourceKeys),
                          values.isRegularFile == true else { return nil }
                    return WallpaperFile(
                        url: url,
                        fileSize: values.fileSize,
                        modifiedAt: values.contentModificationDate ?? .distantPast
                    )
                }
                .sorted { $0.modifiedAt > $1.modifiedAt }

                await MainActor.run {
                    guard self.refreshGeneration == generation else { return }
                    self.files = discovered
                }
            } catch {
                let message = error.localizedDescription
                await MainActor.run {
                    guard self.refreshGeneration == generation else { return }
                    self.statusMessage = message
                }
            }
        }
    }

    func add(url: URL) { add(urls: [url]) }

    func add(urls: [URL]) {
        guard !urls.isEmpty, !isBusy else { return }
        isImporting = true
        statusMessage = String(localized: "import_in_progress")
        appendLog("Import: received \(urls.count) selected URL(s)")
        // Start the security scope while still in the picker callback. It remains
        // held until the background coordinator has finished copying.
        let access = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
        appendLog("Import: security scope acquired for \(access.filter { $0.1 }.count) URL(s); unscoped URLs will still be attempted")
        let destination = documentsURL
        Task.detached(priority: .userInitiated) {
            var successes = 0
            var failures: [String] = []
            for (url, scoped) in access {
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    _ = try WallpaperImport.store(source: url, library: destination) { stage in
                        Task { @MainActor in self.appendLog(stage) }
                    }
                    successes += 1
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
            let successCount = successes
            let failureCount = failures.count
            let completionMessage: String
            if failures.isEmpty {
                completionMessage = String(localized: "import_success")
            } else {
                completionMessage = (successCount > 0 ? String(localized: "import_success") + "\n" : "") +
                    String(format: String(localized: "import_error_format"), failures.joined(separator: "\n"))
            }
            await MainActor.run {
                self.isImporting = false
                self.refresh()
                self.statusMessage = completionMessage
                self.appendLog("Import: completed \(successCount), failed \(failureCount)")
            }
        }
    }

    func remove(_ file: WallpaperFile) {
        do {
            try fileManager.removeItem(at: file.url)
            try? fileManager.removeItem(at: WallpaperImport.previewURL(for: file.url))
            refresh()
            statusMessage = String(localized: "delete_success")
            appendLog("ShenWall: removed " + file.url.lastPathComponent)
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func apply(_ file: WallpaperFile) {
        guard !isBusy else { return }
        guard let selectedChoice = engineManager.selectedEngine else {
            statusMessage = String(localized: "engine_none_selected")
            return
        }
        appendLog("Engine: installation requested with manual choice \(selectedChoice.rawValue); probing its capabilities")
        lastApplyCopied = false
        isApplying = true
        statusMessage = String(localized: "apply_connecting")
        let managerSnapshot = engineManager
        let source = file.url
        let name = file.name
        Task.detached(priority: .userInitiated) {
            let engine = Hotd0gWallpaperEngine(choice: selectedChoice)
            var manager = managerSnapshot
            let probe = manager.probe(engine)
            let probedManager = manager
            let probeStatus = probe.status
            let serviceConnected = probe.serviceConnected
            let selectedID = manager.selectedEngine?.rawValue ?? "none"
            await MainActor.run {
                self.engineManager = probedManager
                self.isConnected = serviceConnected
                self.appendLog("Engine: fresh probe=\(String(describing: probeStatus)), selected=\(selectedID)")
            }
            guard manager.canAttempt else {
                await MainActor.run {
                    self.isApplying = false
                    switch probeStatus {
                    case .initializationFailed(let reason): self.statusMessage = String(format: String(localized: "engine_probe_failed"), reason)
                    case .needsSystemCapability: self.statusMessage = String(localized: "engine_probe_store")
                    default: self.statusMessage = String(localized: "engine_none_selected")
                    }
                }
                return
            }
            do {
                let report = try manager.apply(source, using: engine) { progress in
                    Task { @MainActor in
                        guard self.isApplying else { return }
                        switch progress {
                        case .extracting: self.statusMessage = String(localized: "apply_extracting")
                        case .installing: self.statusMessage = String(localized: "apply_searching_posterboard")
                        }
                    }
                }
                await MainActor.run {
                    self.lastApplyCopied = true
                    self.isApplying = false
                    self.statusMessage = String(format: String(localized: "apply_success_format"), name)
                    self.appendLog("Engine: copied \(report.installed) descriptor(s); activation is not verified")
                    if report.previousRemaining > 0 {
                        self.statusMessage += "\n" + String(format: String(localized: "cleanup_incomplete_format"), report.previousRemaining)
                    }
                }
            } catch {
                let message = error.localizedDescription
                await MainActor.run {
                    self.isApplying = false
                    self.statusMessage = String(format: String(localized: "apply_error_format"), message)
                    self.appendLog("Engine: installation attempt failed")
                }
            }
        }
    }

}
