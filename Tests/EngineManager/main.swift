import Foundation
let restoredManual = EngineManager(mode: .manual)
precondition(restoredManual.selectedID == EngineManager.legacyID && !restoredManual.canAttempt)
var engine = EngineManager()
precondition(engine.selectedID == nil && !engine.canAttempt)
engine.update(status: .needsSystemCapability)
precondition(engine.selectedID == nil && !engine.canAttempt)
engine.setMode(.manual)
precondition(engine.selectedID == EngineManager.legacyID && !engine.canAttempt)
engine.update(status: .readyForAttempt)
precondition(engine.canAttempt)
engine.update(status: .initializationFailed("test"))
precondition(!engine.canAttempt)
engine.setMode(.automatic)
precondition(engine.selectedID == nil)
engine.update(status: .readyForAttempt)
precondition(engine.selectedID == EngineManager.legacyID && engine.canAttempt)
print("Engine selection policy tests passed")

final class TestEngine: WallpaperEngine {
    let identifier: String
    var result: EngineProbe
    var installations = 0
    init(id: String = EngineManager.legacyID, status: EngineManager.Status) {
        identifier = id
        result = EngineProbe(status: status, serviceConnected: status == .readyForAttempt)
    }
    func probe() -> EngineProbe { result }
    func install(file: URL, progress: (EngineProgress) -> Void) throws -> EngineInstallResult {
        installations += 1
        progress(.extracting)
        return EngineInstallResult(installed: 1, previousRemaining: 0)
    }
}
let localFile = URL(fileURLWithPath: "/tmp/test.tendies")
let stub = TestEngine(status: .needsSystemCapability)
var manager = EngineManager()
_ = manager.probe(stub)
do { _ = try manager.apply(localFile, using: stub) { _ in }; fatalError("unavailable engine dispatched") }
catch EngineManager.SelectionError.noReadyEngine { }
precondition(stub.installations == 0)
manager.setMode(.manual)
do { _ = try manager.apply(localFile, using: stub) { _ in }; fatalError("unavailable manual engine dispatched") }
catch EngineManager.SelectionError.noReadyEngine { }
stub.result = EngineProbe(status: .readyForAttempt, serviceConnected: true)
_ = manager.probe(stub)
var progressReceived = false
let installed = try manager.apply(localFile, using: stub) { _ in progressReceived = true }
precondition(progressReceived && installed.installed == 1 && stub.installations == 1)
let unknown = TestEngine(id: "not-registered", status: .readyForAttempt)
_ = manager.probe(unknown)
precondition(!manager.canAttempt)
do { _ = try manager.apply(localFile, using: unknown) { _ in }; fatalError("unknown engine dispatched") }
catch EngineManager.SelectionError.noReadyEngine { }
precondition(unknown.installations == 0)
print("Engine dispatch and failure tests passed")
