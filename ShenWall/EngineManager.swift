import Foundation

/// An engine reports observed prerequisites and performs an installation attempt.
/// None of the current private mechanisms can verify wallpaper activation.
protocol WallpaperEngine {
    var identifier: String { get }
    func probe() -> EngineProbe
    func install(file: URL, progress: (EngineProgress) -> Void) throws -> EngineInstallResult
}

struct EngineProbe: Sendable {
    let status: EngineManager.Status
    let serviceConnected: Bool
}

enum EngineProgress: Sendable { case extracting, installing }
struct EngineInstallResult: Sendable {
    let installed: Int
    let previousRemaining: Int
}

struct EngineManager: Sendable {
    enum Mode: String, CaseIterable, Hashable, Sendable { case automatic, manual }
    enum Status: Equatable, Sendable {
        case notChecked
        case initializationFailed(String)
        case needsSystemCapability
        case readyForAttempt
    }
    enum SelectionError: LocalizedError {
        case noReadyEngine
        var errorDescription: String? { String(localized: "engine_none_selected") }
    }
    static let legacyID = "hotd0g-posterboard"
    private(set) var mode: Mode
    private(set) var status: Status = .notChecked
    private(set) var selectedID: String?

    init(mode: Mode = .automatic) {
        self.mode = mode
        updateSelection()
    }
    mutating func setMode(_ newMode: Mode) {
        mode = newMode
        updateSelection()
    }
    mutating func update(status: Status) {
        self.status = status
        updateSelection()
    }
    /// Probe the actual registered implementation; unknown engines are never selected.
    mutating func probe(_ engine: WallpaperEngine) -> EngineProbe {
        guard engine.identifier == Self.legacyID else {
            let result = EngineProbe(status: .initializationFailed("Unknown engine"), serviceConnected: false)
            update(status: result.status)
            return result
        }
        let result = engine.probe()
        update(status: result.status)
        return result
    }
    /// Dispatch only to the selected, freshly probed implementation.
    func apply(_ file: URL, using engine: WallpaperEngine, progress: (EngineProgress) -> Void) throws -> EngineInstallResult {
        guard canAttempt, engine.identifier == selectedID else { throw SelectionError.noReadyEngine }
        return try engine.install(file: file, progress: progress)
    }
    private mutating func updateSelection() {
        // Manual selection can remain visible even if it becomes unavailable.
        // Automatic mode never selects an engine with failed or unrun probes.
        selectedID = mode == .manual || status == .readyForAttempt ? Self.legacyID : nil
    }
    var canAttempt: Bool { selectedID == Self.legacyID && status == .readyForAttempt }
}
