import Foundation

public struct RestorationFailure: LocalizedError {
    public let backup: URL
    public let installError: Error
    public let restoreError: Error

    public var errorDescription: String? {
        "Installation failed: \(installError.localizedDescription)\n" +
        "Could not restore the original app: \(restoreError.localizedDescription)\n" +
        "Backup location: \(backup.path)"
    }
}

public func swapApp(at current: URL, with replacement: URL,
                    move: (URL, URL) throws -> Void = FileManager.default.moveItem(at:to:)) throws {
    // A previous failed restoration may still need its backup.
    let backup = current.deletingLastPathComponent().appendingPathComponent(".BetterWM-old-\(UUID().uuidString).app")
    try move(current, backup)
    do {
        try move(replacement, current)
    } catch let installError {
        do {
            // Leave any new occupant untouched.
            try move(backup, current)
        } catch {
            throw RestorationFailure(backup: backup, installError: installError, restoreError: error)
        }
        throw installError
    }
    try? FileManager.default.removeItem(at: backup)
}
