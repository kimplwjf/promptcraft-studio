import Foundation
import Darwin

public enum ProcessAgentProviderError: Error, Equatable, Sendable {
    case invalidInput
    case missingExecutable
    case timedOut
    case cancelled
    case failed(exitCode: Int32)
    case invalidOutput
}

public struct ProcessAgentProviderConfiguration: Sendable, Equatable {
    public let executableURL: URL
    public let arguments: [String]
    public let timeout: Duration
    public let structuredOutput: Bool
    public let additionalGuidance: String

    public init(executableURL: URL, arguments: [String] = [], timeout: Duration = .seconds(90), structuredOutput: Bool = false, additionalGuidance: String = "") {
        self.executableURL = executableURL
        self.arguments = arguments
        self.timeout = timeout
        self.structuredOutput = structuredOutput
        self.additionalGuidance = additionalGuidance
    }
}

/// Runs a configured local Agent CLI without invoking a shell.
private final class CompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !completed else { return false }
        completed = true
        return true
    }
}

private final class CancellableContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<RewriteResult, Error>?
    private var result: Result<RewriteResult, Error>?

    @discardableResult
    func install(_ continuation: CheckedContinuation<RewriteResult, Error>) -> Bool {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(with: result)
            return false
        } else {
            self.continuation = continuation
            lock.unlock()
            return true
        }
    }

    @discardableResult
    func finish(_ result: Result<RewriteResult, Error>) -> Bool {
        lock.lock()
        guard self.result == nil else {
            lock.unlock()
            return false
        }
        self.result = result
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
        return true
    }

    var isFinished: Bool {
        lock.lock(); defer { lock.unlock() }
        return result != nil
    }

    func launchIfActive(_ launch: () throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        guard result == nil else { throw ProcessAgentProviderError.cancelled }
        try launch()
    }
}

public final class ProcessAgentProvider: AgentProvider, @unchecked Sendable {
    private let configuration: ProcessAgentProviderConfiguration
    private let lock = NSLock()
    private var activeProcesses: [UUID: Process] = [:]

    public init(configuration: ProcessAgentProviderConfiguration) {
        self.configuration = configuration
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: configuration.executableURL.path)
    }

    public func rewrite(input: String, context: AgentRequestContext) async throws -> RewriteResult {
        let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { throw ProcessAgentProviderError.invalidInput }
        guard isAvailable else {
            throw ProcessAgentProviderError.missingExecutable
        }

        let requestID = UUID()
        return try await withTaskCancellationHandler {
            try await run(source: source, context: context, requestID: requestID)
        } onCancel: {
            self.stopActiveProcess(for: requestID)
        }
    }

    private func run(source: String, context: AgentRequestContext, requestID: UUID) async throws -> RewriteResult {
        let timeout = configuration.timeout
        let timeoutComponents = timeout.components
        let timeoutMilliseconds = max(1, Int(timeoutComponents.seconds * 1_000 + timeoutComponents.attoseconds / 1_000_000_000_000_000))
        let state = CancellableContinuation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<RewriteResult, Error>) in
                guard state.install(continuation) else { return }
                let worker = Task.detached(priority: .userInitiated) { [configuration, weak self] in
                    guard !state.isFinished else { return }
                    do {
                        let result = try Self.runProcess(configuration: configuration, source: source, context: context, owner: self, requestID: requestID, state: state)
                        _ = state.finish(.success(result))
                    } catch {
                        _ = state.finish(.failure(error))
                    }
                }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(timeoutMilliseconds)) { [weak self] in
                    guard state.finish(.failure(ProcessAgentProviderError.timedOut)) else { return }
                    self?.stopActiveProcess(for: requestID)
                    worker.cancel()
                }
            }
        } onCancel: {
            guard state.finish(.failure(ProcessAgentProviderError.cancelled)) else { return }
            self.stopActiveProcess(for: requestID)
        }
    }

    private static func runProcess(configuration: ProcessAgentProviderConfiguration, source: String, context: AgentRequestContext, owner: ProcessAgentProvider?, requestID: UUID, state: CancellableContinuation) throws -> RewriteResult {
        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        process.executableURL = configuration.executableURL
        process.arguments = configuration.arguments
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        owner?.setActiveProcess(process, for: requestID)
        defer {
            owner?.clearActiveProcess(process, for: requestID)
            try? inputPipe.fileHandleForWriting.close()
            try? outputPipe.fileHandleForReading.close()
        }

        do {
            try state.launchIfActive { try process.run() }
            let guidance = configuration.additionalGuidance.trimmingCharacters(in: .whitespacesAndNewlines)
            let mode = context.mode == .automatic ? "" : "目标模式：\(context.mode.displayName)\n\n"
            let prompt = guidance.isEmpty && mode.isEmpty
                ? source
                : (guidance.isEmpty ? "" : "附加指导：\n\(guidance)\n\n") + mode + "原话：\n\(source)"
            try inputPipe.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try inputPipe.fileHandleForWriting.close()
        } catch {
            stop(process)
            if let providerError = error as? ProcessAgentProviderError { throw providerError }
            throw ProcessAgentProviderError.failed(exitCode: -1)
        }
        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessAgentProviderError.failed(exitCode: process.terminationStatus)
        }
        guard let output = String(data: data, encoding: .utf8) else {
            throw ProcessAgentProviderError.invalidOutput
        }
        return try parse(output: output, source: source, structured: configuration.structuredOutput)
    }

    private static func parse(output: String, source: String, structured: Bool) throws -> RewriteResult {
        let value = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("\u{1B}"), !value.hasPrefix("```"), !value.lowercased().hasPrefix("error:") else {
            throw ProcessAgentProviderError.invalidOutput
        }
        if structured {
            guard let data = value.data(using: .utf8), let result = try? JSONDecoder().decode(RewriteResult.self, from: data), !result.body.isEmpty else {
                throw ProcessAgentProviderError.invalidOutput
            }
            return result
        }
        return RewriteResult(title: "联网改写", body: value, disposition: value == source ? .unchanged : .rewritten)
    }

    private func setActiveProcess(_ process: Process, for requestID: UUID) {
        lock.lock(); defer { lock.unlock() }
        activeProcesses[requestID] = process
    }

    private func clearActiveProcess(_ process: Process, for requestID: UUID) {
        lock.lock(); defer { lock.unlock() }
        if activeProcesses[requestID] === process { activeProcesses[requestID] = nil }
    }

    private func stopActiveProcess(for requestID: UUID) {
        lock.lock(); let process = activeProcesses.removeValue(forKey: requestID); lock.unlock()
        if let process { Self.stop(process) }
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        guard pid > 1 else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(500)) {
            guard process.isRunning else { return }
            let group = getpgid(pid)
            if group == pid, group > 1 {
                _ = kill(-group, SIGKILL)
            } else {
                _ = kill(pid, SIGKILL)
            }
        }
    }
}
