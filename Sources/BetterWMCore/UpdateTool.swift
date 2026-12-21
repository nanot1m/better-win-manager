import Darwin
import Foundation

/// Runs a synchronous unpack or verification step on the updater's background queue.
public func runUpdateTool(_ tool: String, _ arguments: [String], timeout: TimeInterval = 120) throws {
    let process = Process()
    let executable = URL(fileURLWithPath: tool)
    process.executableURL = executable
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    let errors = Pipe()
    process.standardError = errors
    let reader = errors.fileHandleForReading
    defer { reader.closeFile() }
    let fd = reader.fileDescriptor
    guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }

    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    try process.run()
    let deadline = DispatchTime.now() + timeout
    var diagnostic = Data()
    var buffer = [UInt8](repeating: 0, count: 16384)
    // Keep draining after the diagnostic limit. Never wait for EOF from inherited writers.
    func drain() -> Bool {
        let count = read(fd, &buffer, buffer.count)
        guard count > 0 else { return false }
        diagnostic.append(contentsOf: buffer.prefix(min(count, 65536 - diagnostic.count)))
        return true
    }

    while exited.wait(timeout: .now()) == .timedOut {
        if DispatchTime.now() >= deadline {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut && process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                process.waitUntilExit()
            }
            throw NSError(domain: "BetterWM.Updater", code: Int(ETIMEDOUT),
                          userInfo: [NSLocalizedDescriptionKey: "\(executable.lastPathComponent) timed out after \(timeout) seconds"])
        }
        if !drain(), exited.wait(timeout: min(deadline, .now() + .milliseconds(10))) == .success {
            break
        }
    }
    guard process.terminationStatus == 0 else {
        while diagnostic.count < 65536 && drain() {}
        let message = String(decoding: diagnostic, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        throw NSError(domain: "BetterWM.Updater", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "\(executable.lastPathComponent) failed: \(message)"])
    }
}
