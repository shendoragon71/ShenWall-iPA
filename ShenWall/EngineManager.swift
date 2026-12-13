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
    enum EngineChoice: String, CaseIterable, Hashable, Sendable, Identifiable {
        case class7AppGroup = "class7-app-group"
        case legacyHotd0g = "hotd0g-posterboard"
        var id: String { rawValue }
    }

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

    private(set) var selectedEngine: EngineChoice?
    private(set) var status: Status = .notChecked

    init(selectedEngine: EngineChoice? = nil) {
        self.selectedEngine = selectedEngine
    }

    mutating func select(_ engine: EngineChoice) {
        selectedEngine = engine
        status = .notChecked
    }

    mutating func probe(_ engine: WallpaperEngine) -> EngineProbe {
        guard selectedEngine?.rawValue == engine.identifier else {
            let result = EngineProbe(status: .initializationFailed("Engine does not match the manual selection"), serviceConnected: false)
            status = result.status
            return result
        }
        let result = engine.probe()
        status = result.status
        return result
    }

    /// Dispatch only to the explicitly selected and freshly probed implementation.
    func apply(_ file: URL, using engine: WallpaperEngine, progress: (EngineProgress) -> Void) throws -> EngineInstallResult {
        guard canAttempt, engine.identifier == selectedEngine?.rawValue else {
            throw SelectionError.noReadyEngine
        }
        return try engine.install(file: file, progress: progress)
    }

    var canAttempt: Bool { selectedEngine != nil && status == .readyForAttempt }
}
