import Foundation

final class TestEngine: WallpaperEngine {
    let identifier: String
    var result: EngineProbe
    var probeCount = 0
    var installations = 0

    init(choice: EngineManager.EngineChoice, status: EngineManager.Status = .readyForAttempt) {
        identifier = choice.rawValue
        result = EngineProbe(status: status, serviceConnected: status == .readyForAttempt)
    }

    func probe() -> EngineProbe {
        probeCount += 1
        return result
    }

    func install(file: URL, progress: (EngineProgress) -> Void) throws -> EngineInstallResult {
        installations += 1
        progress(.extracting)
        return EngineInstallResult(installed: 1, previousRemaining: 0)
    }
}

let localFile = URL(fileURLWithPath: "/tmp/test.tendies")
let choices = EngineManager.EngineChoice.allCases
precondition(choices.count == 2)

var manager = EngineManager()
precondition(manager.selectedEngine == nil && !manager.canAttempt)
let class7 = TestEngine(choice: .class7AppGroup)
_ = manager.probe(class7)
precondition(class7.probeCount == 0 && !manager.canAttempt)

do {
    _ = try manager.apply(localFile, using: class7) { _ in }
    fatalError("an engine must not run without a manual selection and probe")
} catch EngineManager.SelectionError.noReadyEngine { }

manager.select(.class7AppGroup)
precondition(manager.selectedEngine == .class7AppGroup && !manager.canAttempt)
_ = manager.probe(class7)
precondition(manager.canAttempt)
var progressReceived = false
let class7Result = try manager.apply(localFile, using: class7) { _ in progressReceived = true }
precondition(progressReceived && class7Result.installed == 1 && class7.installations == 1)

let legacy = TestEngine(choice: .legacyHotd0g)
manager.select(.legacyHotd0g)
precondition(manager.selectedEngine == .legacyHotd0g && !manager.canAttempt)
_ = manager.probe(class7)
precondition(!manager.canAttempt && class7.probeCount == 1)
_ = manager.probe(legacy)
precondition(manager.canAttempt)
let legacyResult = try manager.apply(localFile, using: legacy) { _ in }
precondition(legacyResult.installed == 1 && legacy.installations == 1)

do {
    _ = try manager.apply(localFile, using: class7) { _ in }
    fatalError("the unselected engine must never receive the install request")
} catch EngineManager.SelectionError.noReadyEngine { }
precondition(class7.installations == 1)

let unavailable = TestEngine(choice: .legacyHotd0g, status: .needsSystemCapability)
manager.select(.legacyHotd0g)
_ = manager.probe(unavailable)
precondition(!manager.canAttempt)
do {
    _ = try manager.apply(localFile, using: unavailable) { _ in }
    fatalError("an unavailable selected engine must not receive the install request")
} catch EngineManager.SelectionError.noReadyEngine { }
precondition(unavailable.installations == 0)

print("Manual two-engine selection and dispatch tests passed")
