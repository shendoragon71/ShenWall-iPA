import Foundation
import Combine

struct WallpaperFile: Identifiable, Hashable {
    let url: URL
    var id: String { url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var formattedSize: String {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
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
    @Published private(set) var engineManager = EngineManager(mode: EngineManager.Mode(rawValue: UserDefaults.standard.string(forKey: "engineMode") ?? "automatic") ?? .automatic)

    func setEngineMode(_ mode: EngineManager.Mode) {
        engineManager.setMode(mode)
        UserDefaults.standard.set(mode.rawValue, forKey: "engineMode")
        appendLog("Engine: selection mode changed to \(mode.rawValue)")
    }

    private let fileManager = FileManager.default
    private var documentsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    init() {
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
        isConnecting = true
        statusMessage = String(localized: "apply_connecting")
        appendLog("Engine: probing hotd0g / PosterBoard on \(ProcessInfo.processInfo.operatingSystemVersionString); model/OS compatibility is unverified")
        let current = engineManager
        Task.detached(priority: .userInitiated) {
            var manager = current
            let probe = manager.probe(Hotd0gWallpaperEngine())
            await MainActor.run {
                self.engineManager = manager
                self.isConnected = probe.serviceConnected
                self.isConnecting = false
                switch probe.status {
                case .readyForAttempt: self.statusMessage = String(localized: "engine_probe_ready")
                case .needsSystemCapability: self.statusMessage = String(localized: "engine_probe_store")
                case .initializationFailed(let reason): self.statusMessage = String(format: String(localized: "engine_probe_failed"), reason)
                case .notChecked: self.statusMessage = String(localized: "engine_probe_needed")
                }
                self.appendLog("Engine: probe=\(String(describing: probe.status)), selected=\(manager.selectedID ?? "none")")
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
        do {
            let urls = try fileManager.contentsOfDirectory(
                at: documentsURL,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            files = urls
                .filter { url in
                    ["tendies", "zip"].contains(url.pathExtension.lowercased()) &&
                    (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                }
                .map(WallpaperFile.init(url:))
                .sorted {
                    let lhs = (try? $0.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let rhs = (try? $1.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return lhs > rhs
                }
        } catch {
            statusMessage = error.localizedDescription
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
            await MainActor.run {
                self.isImporting = false
                self.refresh()
                if failures.isEmpty {
                    self.statusMessage = String(localized: "import_success")
                } else {
                    self.statusMessage = (successes > 0 ? String(localized: "import_success") + "\n" : "") +
                        String(format: String(localized: "import_error_format"), failures.joined(separator: "\n"))
                }
                self.appendLog("Import: completed \(successes), failed \(failures.count)")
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
        appendLog("Engine: installation requested; probing current capabilities")
        lastApplyCopied = false
        isApplying = true
        statusMessage = String(localized: "apply_connecting")
        let managerSnapshot = engineManager
        let source = file.url
        let name = file.name
        Task.detached(priority: .userInitiated) {
            let engine = Hotd0gWallpaperEngine()
            var manager = managerSnapshot
            let probe = manager.probe(engine)
            await MainActor.run {
                self.engineManager = manager
                self.isConnected = probe.serviceConnected
                self.appendLog("Engine: fresh probe=\(String(describing: probe.status)), selected=\(manager.selectedID ?? "none")")
            }
            guard manager.canAttempt else {
                await MainActor.run {
                    self.isApplying = false
                    switch probe.status {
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
                await MainActor.run {
                    self.isApplying = false
                    self.statusMessage = String(format: String(localized: "apply_error_format"), error.localizedDescription)
                    self.appendLog("Engine: installation attempt failed")
                }
            }
        }
    }

}
