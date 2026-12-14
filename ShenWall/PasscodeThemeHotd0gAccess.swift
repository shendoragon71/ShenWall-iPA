import Foundation

/// Separate hotd0g adapter for passcode cache access. It neither changes nor
/// replaces the WallpaperEngine chosen for wallpaper themes.
struct Hotd0gPasscodeThemeAccess: PasscodeThemeSystemAccess {
    func beginAccess(to directory: URL) throws -> Int64? {
        let allowed = Set(["TelephonyUI-8", "TelephonyUI-9", "TelephonyUI-10"])
        guard allowed.contains(directory.lastPathComponent),
              directory.deletingLastPathComponent().standardizedFileURL.path ==
                PasscodeThemeSystemInstaller.systemCacheRoot.standardizedFileURL.path else {
            throw PasscodeThemeInstallerError.unexpectedTarget
        }
        let connection = hd_connect() as? [String: Any] ?? [:]
        guard (connection["ok"] as? NSNumber)?.boolValue == true else {
            throw PasscodeThemeInstallerError.backendUnavailable
        }

        let grant = hd_grant(directory.path) as? [String: Any] ?? [:]
        let handle = (grant["handle"] as? NSNumber)?.int64Value ?? -1
        var transferHandle = false
        defer {
            if !transferHandle, handle > 0 { hd_release_grant(handle) }
        }
        let status = hd_status(directory.path) as? [String: Any] ?? [:]
        guard (grant["ok"] as? NSNumber)?.boolValue == true,
              (status["exists"] as? NSNumber)?.boolValue == true,
              (status["isDir"] as? NSNumber)?.boolValue == true,
              (status["writable"] as? NSNumber)?.boolValue == true else {
            throw PasscodeThemeInstallerError.accessDenied(directory.lastPathComponent)
        }

        if let resolved = grant["resolvedPath"] as? String,
           !resolved.isEmpty,
           URL(fileURLWithPath: resolved).standardizedFileURL.path != directory.standardizedFileURL.path {
            throw PasscodeThemeInstallerError.unexpectedTarget
        }
        transferHandle = handle > 0
        return handle > 0 ? handle : nil
    }

    func endAccess(_ handle: Int64) {
        hd_release_grant(handle)
    }
}
