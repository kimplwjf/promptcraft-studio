import Foundation
import Darwin

public struct CodexAgentConfiguration: Sendable, Equatable {
    public let executableURL: URL
    public let timeout: Duration
    public let additionalGuidance: String

    public init(executableURL: URL = URL(fileURLWithPath: "/opt/homebrew/bin/codex"), timeout: Duration = .seconds(90), additionalGuidance: String = "") {
        self.executableURL = executableURL
        self.timeout = timeout
        self.additionalGuidance = additionalGuidance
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

public final class CodexAgentProvider: AgentProvider, @unchecked Sendable {
    private let configuration: CodexAgentConfiguration
    private let lock = NSLock()
    private var activeProcesses: [UUID: Process] = [:]

    public init(configuration: CodexAgentConfiguration = .init()) {
        self.configuration = configuration
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: configuration.executableURL.path)
    }

    public func rewrite(input: String, context: AgentRequestContext) async throws -> RewriteResult {
        let source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { throw ProcessAgentProviderError.invalidInput }
        guard isAvailable else { throw ProcessAgentProviderError.missingExecutable }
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

    private static func runProcess(configuration: CodexAgentConfiguration, source: String, context: AgentRequestContext, owner: CodexAgentProvider?, requestID: UUID, state: CancellableContinuation) throws -> RewriteResult {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent("promptcraft-codex-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }

        let schemaURL = directory.appendingPathComponent("result-schema.json")
        let instructionsURL = directory.appendingPathComponent("instructions.txt")
        let resultURL = directory.appendingPathComponent("result.json")
        try schemaData().write(to: schemaURL, options: .atomic)
        try instructions(configuration.additionalGuidance).write(to: instructionsURL, atomically: true, encoding: .utf8)
        guard files.createFile(atPath: resultURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw ProcessAgentProviderError.invalidOutput }

        let process = Process()
        let stdin = Pipe()
        process.executableURL = configuration.executableURL
        process.arguments = [
            "exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
            "--sandbox", "read-only", "--disable", "shell_tool", "--disable", "plugins",
            "--disable", "apps", "--disable", "browser_use", "--disable", "computer_use",
            "--disable", "multi_agent", "--disable", "image_generation", "--disable", "view_image",
            "--disable", "unified_exec", "--enable", "skip_host_skill_discovery",
            "-c", "project_doc_max_bytes=0", "-c", "web_search=\"disabled\"",
            "-c", "model_instructions_file=\(instructionsURL.path)", "-c", "model_reasoning_effort=\"low\"",
            "--output-schema", schemaURL.path, "--output-last-message", resultURL.path, "-"
        ]
        process.standardInput = stdin
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment.filter { key, _ in
            ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "PATH", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "ALL_PROXY", "https_proxy", "http_proxy", "no_proxy", "all_proxy"].contains(key)
        }
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        owner?.setActiveProcess(process, for: requestID)
        defer {
            owner?.clearActiveProcess(process, for: requestID)
            try? stdin.fileHandleForWriting.close()
        }

        do {
            try state.launchIfActive { try process.run() }
            let mode = context.mode == .automatic ? "" : "目标模式：\(context.mode.displayName)。"
            let prompt = "\(mode)请把下面的原话改写成可执行的中文 AI 提示词，只返回符合 schema 的 JSON。原话如下\n\n\(source)\n"
            try stdin.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try stdin.fileHandleForWriting.close()
        } catch {
            stop(process)
            if let providerError = error as? ProcessAgentProviderError { throw providerError }
            throw ProcessAgentProviderError.failed(exitCode: -1)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ProcessAgentProviderError.failed(exitCode: process.terminationStatus)
        }
        guard let data = try? Data(contentsOf: resultURL) else { throw ProcessAgentProviderError.invalidOutput }
        return try parse(data: data, source: source)
    }

    private struct Citation: Decodable {
        let id: String
        let excerpt: String
        let application: String
    }

    private struct Response: Decodable {
        let disposition: RewriteDisposition
        let title: String
        let body: String
        let references: [Citation]
    }

    private static func parse(data: Data, source: String) throws -> RewriteResult {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw ProcessAgentProviderError.invalidOutput }
        let title = response.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = response.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty || response.disposition == .unchanged else { throw ProcessAgentProviderError.invalidOutput }
        guard response.references.count <= 3 else { throw ProcessAgentProviderError.invalidOutput }
        if response.disposition == .unchanged {
            guard response.references.isEmpty else { throw ProcessAgentProviderError.invalidOutput }
            return RewriteResult(title: "保留原句", body: source, disposition: .unchanged)
        }
        guard !body.isEmpty else { throw ProcessAgentProviderError.invalidOutput }
        let references = try response.references.map { citation -> Reference in
            let excerpt = citation.excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
            let application = citation.application.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !excerpt.isEmpty, body.contains(excerpt), !application.isEmpty else { throw ProcessAgentProviderError.invalidOutput }
            guard let reference = reference(for: citation.id) else { throw ProcessAgentProviderError.invalidOutput }
            return Reference(id: reference.id, title: reference.title, principle: reference.principle, application: application)
        }
        return RewriteResult(title: title, body: body, disposition: response.disposition, references: references)
    }

    private static func reference(for id: String) -> Reference? {
        [Reference.benchmark, .repro, .rootCause, .prove, .raw, .sharpen, .reframe, .goalOutcome].first { $0.id == id }
    }

    private static func schemaData() throws -> Data {
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "disposition": ["type": "string", "enum": ["rewritten", "clarification", "unchanged"]],
                "title": ["type": "string"],
                "body": ["type": "string"],
                "references": ["type": "array", "items": ["type": "object", "properties": ["id": ["type": "string"], "excerpt": ["type": "string"], "application": ["type": "string"]], "required": ["id", "excerpt", "application"], "additionalProperties": false]]
            ],
            "required": ["disposition", "title", "body", "references"],
            "additionalProperties": false
        ]
        return try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys])
    }

    private static func instructions(_ additionalGuidance: String) -> String {
        """
        你是提示词编辑器。只处理输入文字，不执行任务，不调用工具，不联网。保留原文中的事实、数字、限制、专有名词和最后一次明确纠正。根据输入选择 disposition。rewritten 返回可执行正文，clarification 只返回一个能推进任务的关键问题，unchanged 用于闲聊或明确要求原样保留。references 最多三条，excerpt 必须逐字出现在 body 中。\n\(additionalGuidance)
        """
    }

    private func setActiveProcess(_ process: Process, for requestID: UUID) { lock.lock(); activeProcesses[requestID] = process; lock.unlock() }
    private func clearActiveProcess(_ process: Process, for requestID: UUID) { lock.lock(); if activeProcesses[requestID] === process { activeProcesses[requestID] = nil }; lock.unlock() }
    private func stopActiveProcess(for requestID: UUID) { lock.lock(); let process = activeProcesses.removeValue(forKey: requestID); lock.unlock(); if let process { Self.stop(process) } }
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
