import Foundation

public struct ProcessOutput: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public var stdoutString: String {
        String(data: stdout, encoding: .utf8) ?? ""
    }

    public var stderrString: String {
        String(data: stderr, encoding: .utf8) ?? ""
    }
}

public enum ProcessRunnerError: LocalizedError, Sendable {
    case nonZeroExit(code: Int32, stderrTail: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .nonZeroExit(code, stderrTail):
            if stderrTail.isEmpty {
                return "処理が終了コード \(code) で失敗しました。"
            }
            return "処理に失敗しました (code \(code)): \(stderrTail)"
        case .cancelled:
            return "処理がキャンセルされました。"
        }
    }
}

public final class ProcessCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var activeProcess: Process?
    private var isCancelledFlag = false

    public init() {}

    public func register(_ process: Process) {
        lock.lock()
        let alreadyCancelled = isCancelledFlag
        if !alreadyCancelled {
            activeProcess = process
        }
        lock.unlock()

        if alreadyCancelled {
            Self.terminate(process)
        }
    }

    public func clear(_ process: Process) {
        lock.lock()
        if activeProcess === process {
            activeProcess = nil
        }
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        isCancelledFlag = true
        let process = activeProcess
        lock.unlock()

        if let process {
            Self.terminate(process)
        }
    }

    private static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
            if process.isRunning && pid > 0 {
                kill(pid, SIGKILL)
            }
        }
    }
}

public enum ProcessRunner {
    public static func run(
        executable: URL,
        arguments: [String],
        cancellationBox: ProcessCancellationBox? = nil,
        onStdoutLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessOutput {
        try Task.checkCancellation()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try Task.checkCancellation()
                        let process = Process()
                        process.executableURL = executable
                        process.arguments = arguments
                        process.standardInput = FileHandle.nullDevice

                        let stdoutPipe = Pipe()
                        let stderrPipe = Pipe()
                        process.standardOutput = stdoutPipe
                        process.standardError = stderrPipe

                        let stdoutCollector = PipeCollector(onLine: onStdoutLine)
                        let stderrCollector = PipeCollector(onLine: nil)

                        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                            let data = handle.availableData
                            if data.isEmpty {
                                handle.readabilityHandler = nil
                            } else {
                                stdoutCollector.append(data)
                            }
                        }

                        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                            let data = handle.availableData
                            if data.isEmpty {
                                handle.readabilityHandler = nil
                            } else {
                                stderrCollector.append(data)
                            }
                        }

                        try process.run()
                        cancellationBox?.register(process)
                        process.waitUntilExit()
                        cancellationBox?.clear(process)

                        stdoutPipe.fileHandleForReading.readabilityHandler = nil
                        stderrPipe.fileHandleForReading.readabilityHandler = nil

                        let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        if !remainingOut.isEmpty {
                            stdoutCollector.append(remainingOut)
                        }
                        let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        if !remainingErr.isEmpty {
                            stderrCollector.append(remainingErr)
                        }
                        stdoutCollector.flush()
                        stderrCollector.flush()

                        if Task.isCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }

                        let output = ProcessOutput(
                            exitCode: process.terminationStatus,
                            stdout: stdoutCollector.data,
                            stderr: stderrCollector.data
                        )
                        continuation.resume(returning: output)
                    } catch is CancellationError {
                        continuation.resume(throwing: CancellationError())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancellationBox?.cancel()
        }
    }

    public static func runChecked(
        executable: URL,
        arguments: [String],
        cancellationBox: ProcessCancellationBox? = nil,
        onStdoutLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessOutput {
        let result = try await run(
            executable: executable,
            arguments: arguments,
            cancellationBox: cancellationBox,
            onStdoutLine: onStdoutLine
        )
        if result.exitCode != 0 {
            let tail = result.stderrString
                .split(separator: "\n")
                .suffix(6)
                .joined(separator: " | ")
            throw ProcessRunnerError.nonZeroExit(code: result.exitCode, stderrTail: tail)
        }
        return result
    }
}

private final class PipeCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var lineBuffer = Data()
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) {
        self.onLine = onLine
    }

    func append(_ chunk: Data) {
        var linesToEmit: [String] = []
        lock.lock()
        buffer.append(chunk)
        if onLine != nil {
            lineBuffer.append(chunk)
            while let newlineRange = lineBuffer.firstRange(of: Data([0x0A])) {
                let lineData = lineBuffer.subdata(in: 0..<newlineRange.lowerBound)
                lineBuffer.removeSubrange(0..<newlineRange.upperBound)
                if let str = String(data: lineData, encoding: .utf8) {
                    linesToEmit.append(str.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        lock.unlock()

        if let onLine {
            for line in linesToEmit where !line.isEmpty {
                onLine(line)
            }
        }
    }

    func flush() {
        var lastLine: String?
        lock.lock()
        if onLine != nil && !lineBuffer.isEmpty {
            lastLine = String(data: lineBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            lineBuffer.removeAll()
        }
        lock.unlock()

        if let onLine, let lastLine, !lastLine.isEmpty {
            onLine(lastLine)
        }
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }
}
