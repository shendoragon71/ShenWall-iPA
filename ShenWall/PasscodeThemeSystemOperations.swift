import Foundation

@MainActor
extension PasscodeThemeLibrary {
    func applySystemTheme(_ theme: PasscodeThemeRecord) {
        guard !isSystemOperationInProgress, !isImporting, !hasSystemBackup,
              themes.contains(where: { $0.id == theme.id }) else { return }
        isSystemOperationInProgress = true
        statusMessage = nil
        let libraryRoot = self.root
        let backupRoot = self.backupRoot
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let report = try PasscodeThemeSystemInstaller.apply(
                    theme: theme,
                    libraryRoot: libraryRoot,
                    backupRoot: backupRoot,
                    access: Hotd0gPasscodeThemeAccess()
                )
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSystemOperationInProgress = false
                    self.hasSystemBackup = true
                    var message = String(format: String(localized: "passcode_apply_verified"),
                                         report.writtenFiles, report.installedTargets.joined(separator: ", "))
                    if !report.skippedIncompleteTargets.isEmpty {
                        message += " " + String(format: String(localized: "passcode_skipped_targets"),
                                                report.skippedIncompleteTargets.joined(separator: ", "))
                    }
                    self.statusMessage = message
                }
            } catch {
                let detail = error.localizedDescription
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSystemOperationInProgress = false
                    self.hasSystemBackup = PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot)
                    self.statusMessage = String(format: String(localized: "passcode_apply_failed"), detail)
                }
            }
        }
    }

    func restoreSystemTheme() {
        guard !isSystemOperationInProgress, !isImporting, hasSystemBackup else { return }
        isSystemOperationInProgress = true
        statusMessage = nil
        let backupRoot = self.backupRoot
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let report = try PasscodeThemeSystemInstaller.restore(
                    backupRoot: backupRoot,
                    access: Hotd0gPasscodeThemeAccess()
                )
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSystemOperationInProgress = false
                    self.hasSystemBackup = PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot)
                    self.statusMessage = String(format: String(localized: "passcode_restore_verified"), report.restoredEntries)
                }
            } catch {
                let detail = error.localizedDescription
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSystemOperationInProgress = false
                    self.hasSystemBackup = PasscodeThemeSystemInstaller.hasPendingRestore(backupRoot: backupRoot)
                    self.statusMessage = String(format: String(localized: "passcode_restore_failed"), detail)
                }
            }
        }
    }
}
