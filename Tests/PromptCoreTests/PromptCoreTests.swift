import Foundation
import Testing
@testable import PromptCore

private func makeFakeCodex(at directory: URL, response: String) throws -> URL {
    let scriptURL = directory.appendingPathComponent("fake-codex.sh")
    let escapedResponse = response.replacingOccurrences(of: "'", with: "'\\''")
    let script = """
    #!/bin/sh
    output=""
    previous=""
    for argument in "$@"; do
      if [ "$previous" = "--output-last-message" ]; then output="$argument"; fi
      previous="$argument"
    done
    printf '%s' '\(escapedResponse)' > "$output"
    """
    try script.write(to: scriptURL, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
    return scriptURL
}

@Test func performancePromptKeepsEvidence() async throws {
    let result = try await LocalRewriteEngine().rewrite("这个页面有点卡，帮我找找原因")
    #expect(result.disposition == .rewritten)
    #expect(result.body.contains("测量"))
    #expect(result.references.contains(.benchmark))
}

@Test func bugPromptKeepsNoChangeBoundary() async throws {
    let result = try await LocalRewriteEngine().rewrite("只看日志，不要改代码，查一下闪退原因")
    #expect(result.body.contains("保持代码不变"))
    #expect(result.references.contains(.repro))
}

@Test func smallTalkRemainsUnchanged() async throws {
    let result = try await LocalRewriteEngine().rewrite("早上好！")
    #expect(result.disposition == .unchanged)
    #expect(result.body == "早上好！")
}

@Test func vagueInputClarifies() async throws {
    let result = try await LocalRewriteEngine().rewrite("帮我弄一下")
    #expect(result.disposition == .clarification)
    #expect(result.body.contains("具体处理什么"))
}

@Test func localRewriteCoversDesignResearchAndWritingSignals() async throws {
    let engine = LocalRewriteEngine()

    let design = try await engine.rewrite("这个页面的按钮和布局需要优化")
    #expect(design.title == "优化视觉层级")
    #expect(design.references.contains(.reframe))

    let research = try await engine.rewrite("请核实这份调研的来源和证据")
    #expect(research.title == "提炼可核实结论")
    #expect(research.references.contains(.sharpen))

    let writing = try await engine.rewrite("帮我润色这封邮件")
    #expect(writing.title == "打磨表达")
    #expect(writing.references.contains(.raw))
}

@Test func rewriteModeForcesPlanningAndWritingStyles() async throws {
    let engine = LocalRewriteEngine()

    let planning = try await engine.rewrite("把这段话整理清楚", mode: .planning)
    #expect(planning.title == "拆清需求边界")
    #expect(planning.body.contains("最终交付物"))

    let writing = try await engine.rewrite("把这段话整理清楚", mode: .writing)
    #expect(writing.title == "打磨表达")
    #expect(writing.body.contains("读者"))
}

@Test func rewriteModeForcesEngineeringStyle() async throws {
    let result = try await LocalRewriteEngine().rewrite("把这个流程做得更稳定", mode: .engineering)
    #expect(result.title == "明确工程要求")
    #expect(result.body.contains("可重复路径"))
}

@Test func agentRequestContextDefaultsToAutomaticModeAndRoundTripsExplicitMode() throws {
    let automatic = AgentRequestContext(source: "测试")
    #expect(automatic.mode == .automatic)

    let context = AgentRequestContext(source: "测试", mode: .research)
    let data = try JSONEncoder().encode(context)
    let restored = try JSONDecoder().decode(AgentRequestContext.self, from: data)
    #expect(restored.mode == .research)
}

@Test func historyItemPersistsModeAndLegacyJSONDefaultsToAutomatic() throws {
    let item = PromptHistoryItem(
        input: "规划一个功能",
        result: RewriteResult(title: "结果", body: "正文", disposition: .rewritten),
        mode: .planning
    )
    let restored = try JSONDecoder().decode(PromptHistoryItem.self, from: JSONEncoder().encode(item))
    #expect(restored.mode == .planning)

    let legacy = #"{"id":"00000000-0000-0000-0000-000000000001","input":"旧请求","result":{"title":"结果","body":"正文","disposition":"rewritten","references":[]},"createdAt":0}"#
    let legacyItem = try JSONDecoder().decode(PromptHistoryItem.self, from: Data(legacy.utf8))
    #expect(legacyItem.mode == .automatic)
}

@Test func historyStoreAppendPersistsSelectedMode() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fileURL = directory.appendingPathComponent("history.json")
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = try PromptHistoryStore(fileURL: fileURL)
    let result = RewriteResult(title: "规划", body: "正文", disposition: .rewritten)
    _ = try await store.append(input: "规划一个功能", result: result, mode: .planning)

    let restored = try PromptHistoryStore(fileURL: fileURL)
    #expect(await restored.all().first?.mode == .planning)
}

@Test func planningPromptDefinesScopeAndAcceptance() async throws {
    let result = try await LocalRewriteEngine().rewrite("帮我开发一个带搜索的历史记录功能")
    #expect(result.title == "拆清需求边界")
    #expect(result.body.contains("范围"))
    #expect(result.body.contains("验收"))
    #expect(result.references.contains(.goalOutcome))
}

@Test func markdownExporterIncludesReferencesAndSanitizesFilename() {
    let result = RewriteResult(
        title: "性能/排查:方案",
        body: "先测量页面响应时间。",
        disposition: .rewritten,
        references: [Reference.benchmark]
    )

    let markdown = RewriteMarkdownExporter.render(result)

    #expect(RewriteMarkdownExporter.filename(for: result) == "性能-排查-方案.md")
    #expect(markdown.contains("# 性能/排查:方案"))
    #expect(markdown.contains("先测量页面响应时间。"))
    #expect(markdown.contains("## 方法参考"))
    #expect(markdown.contains("- 实测性能"))
}

@Test func agentServiceAcceptsInjectedProvider() async throws {
    struct StubProvider: AgentProvider {
        func rewrite(input: String, context: AgentRequestContext) async throws -> RewriteResult {
            RewriteResult(title: "stub", body: context.source, disposition: .rewritten)
        }
    }

    let result = try await AgentRewriteService(provider: StubProvider()).rewrite("测试请求")
    #expect(result.title == "stub")
    #expect(result.body == "测试请求")
}

@Test func historyStorePersistsAndCapsItems() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fileURL = directory.appendingPathComponent("history.json")
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = try PromptHistoryStore(fileURL: fileURL, maximumItems: 2)
    let engine = LocalRewriteEngine()
    _ = try await store.append(input: "第一个请求", result: engine.rewrite("第一个请求"))
    _ = try await store.append(input: "第二个请求", result: engine.rewrite("第二个请求"))
    _ = try await store.append(input: "第三个请求", result: engine.rewrite("第三个请求"))

    let saved = await store.all()
    #expect(saved.count == 2)
    #expect(saved.first?.input == "第三个请求")

    let restored = try PromptHistoryStore(fileURL: fileURL, maximumItems: 2)
    let loaded = await restored.all()
    #expect(loaded.map { $0.input } == ["第三个请求", "第二个请求"])
}

@Test func historyStoreRejectsInvalidLimit() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    do {
        _ = try PromptHistoryStore(fileURL: url, maximumItems: 0)
        #expect(Bool(false))
    } catch let error as HistoryStoreError {
        #expect(error == .invalidMaximumItems)
    }
}

@Test func historyStoreRejectsMalformedJSON() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fileURL = directory.appendingPathComponent("history.json")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("{invalid".utf8).write(to: fileURL)

    #expect(throws: DecodingError.self) {
        _ = try PromptHistoryStore(fileURL: fileURL)
    }
}

@Test func historyStoreReplacesAndCapsImportedItems() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fileURL = directory.appendingPathComponent("history.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try PromptHistoryStore(fileURL: fileURL, maximumItems: 2)
    let items = (0..<3).map { index in
        PromptHistoryItem(input: "输入 " + String(index), result: RewriteResult(title: "结果", body: "正文 " + String(index), disposition: .rewritten))
    }

    let saved = try await store.replace(with: items)

    #expect(saved.count == 2)
    #expect(saved.map(\.input) == ["输入 0", "输入 1"])
    let restored = try PromptHistoryStore(fileURL: fileURL, maximumItems: 2)
    #expect(await restored.all().map(\.input) == ["输入 0", "输入 1"])
}

@Test func historyStoreRemovesOneItemAndPersists() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fileURL = directory.appendingPathComponent("history.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try PromptHistoryStore(fileURL: fileURL, maximumItems: 3)
    let first = try await store.append(input: "第一条", result: RewriteResult(title: "结果", body: "正文一", disposition: .rewritten))
    _ = try await store.append(input: "第二条", result: RewriteResult(title: "结果", body: "正文二", disposition: .rewritten))

    try await store.remove(id: first.id)

    #expect(await store.all().map(\.input) == ["第二条"])
    let restored = try PromptHistoryStore(fileURL: fileURL, maximumItems: 3)
    #expect(await restored.all().map(\.input) == ["第二条"])
}

@Test func processProviderReadsStandardOutputWithoutShell() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/bin/cat"), timeout: .seconds(2)))
    #expect(provider.isAvailable)
    let result = try await provider.rewrite(input: "保留这句话", context: .init(source: "保留这句话"))
    #expect(result.body == "保留这句话")
    #expect(result.disposition == .unchanged)
}

@Test func processProviderPassesAdditionalGuidanceToStandardInput() async throws {
    let provider = ProcessAgentProvider(configuration: .init(
        executableURL: URL(fileURLWithPath: "/bin/cat"),
        timeout: .seconds(2),
        additionalGuidance: "保留数字和格式"
    ))
    let result = try await provider.rewrite(input: "整理这段话", context: .init(source: "整理这段话"))
    #expect(result.body == "附加指导：\n保留数字和格式\n\n原话：\n整理这段话")
}

@Test func processProviderPassesExplicitRewriteModeToStandardInput() async throws {
    let provider = ProcessAgentProvider(configuration: .init(
        executableURL: URL(fileURLWithPath: "/bin/cat"),
        timeout: .seconds(2)
    ))
    let result = try await provider.rewrite(
        input: "整理这段话",
        context: .init(source: "整理这段话", mode: .planning)
    )
    #expect(result.body == "目标模式：需求规划\n\n原话：\n整理这段话")
}

@Test func processProviderRejectsMissingExecutable() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/tmp/no-such-prompt-agent")))
    #expect(!provider.isAvailable)
    do {
        _ = try await provider.rewrite(input: "测试", context: .init(source: "测试"))
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .missingExecutable)
    }
}

@Test func processProviderRejectsNonZeroExit() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "exit 7"], timeout: .seconds(2)))
    do {
        _ = try await provider.rewrite(input: "测试", context: .init(source: "测试"))
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .failed(exitCode: 7))
    }
}

@Test func processProviderRejectsMalformedStructuredOutput() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/usr/bin/printf"), arguments: ["not-json"], timeout: .seconds(2), structuredOutput: true))
    do {
        _ = try await provider.rewrite(input: "测试", context: .init(source: "测试"))
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .invalidOutput)
    }
}

@Test func processProviderTimesOutAndStopsChild() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/bin/sleep"), arguments: ["2"], timeout: .milliseconds(50)))
    do {
        _ = try await provider.rewrite(input: "测试", context: .init(source: "测试"))
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .timedOut)
    }
}

@Test func processProviderCancellationReturnsPromptly() async throws {
    let provider = ProcessAgentProvider(configuration: .init(executableURL: URL(fileURLWithPath: "/bin/sleep"), arguments: ["2"], timeout: .seconds(5)))
    let startedAt = ContinuousClock.now
    let task = Task {
        try await provider.rewrite(input: "测试", context: .init(source: "测试"))
    }

    try await Task.sleep(for: .milliseconds(50))
    task.cancel()

    do {
        _ = try await task.value
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .cancelled)
    }
    #expect(ContinuousClock.now - startedAt < .seconds(1))
}

@Test func processProviderCancellationDoesNotStopAnotherRequest() async throws {
    let provider = ProcessAgentProvider(configuration: .init(
        executableURL: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", "sleep 0.3; cat"],
        timeout: .seconds(2)
    ))
    let first = Task {
        try await provider.rewrite(input: "第一个请求", context: .init(source: "第一个请求"))
    }
    try await Task.sleep(for: .milliseconds(50))
    let second = Task {
        try await provider.rewrite(input: "第二个请求", context: .init(source: "第二个请求"))
    }
    try await Task.sleep(for: .milliseconds(50))
    first.cancel()

    do {
        _ = try await first.value
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .cancelled)
    }
    let result = try await second.value
    #expect(result.body == "第二个请求")
}

@Test func codexProviderParsesStructuredResultAndReferences() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let response = #"{"disposition":"rewritten","title":"性能排查","body":"请先测量页面响应时间，再定位真正瓶颈。","references":[{"id":"benchmark","excerpt":"测量页面响应时间","application":"建立可比较的基准"}]}"#
    let executable = try makeFakeCodex(at: directory, response: response)
    let provider = CodexAgentProvider(configuration: .init(executableURL: executable, timeout: .seconds(5)))

    let result = try await provider.rewrite(input: "这个页面有点卡", context: .init(source: "这个页面有点卡"))

    #expect(result.disposition == .rewritten)
    #expect(result.title == "性能排查")
    #expect(result.references.map(\.id) == ["benchmark"])
}

@Test func codexProviderRejectsCitationOutsideBody() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let response = #"{"disposition":"rewritten","title":"性能排查","body":"请先定位真正瓶颈。","references":[{"id":"benchmark","excerpt":"正文中不存在","application":"建立可比较的基准"}]}"#
    let executable = try makeFakeCodex(at: directory, response: response)
    let provider = CodexAgentProvider(configuration: .init(executableURL: executable, timeout: .seconds(5)))

    do {
        _ = try await provider.rewrite(input: "这个页面有点卡", context: .init(source: "这个页面有点卡"))
        #expect(Bool(false))
    } catch let error as ProcessAgentProviderError {
        #expect(error == .invalidOutput)
    }
}

@Test func agentConfigurationStoreRoundTripsJSON() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = AgentConfigurationStore(fileURL: directory.appendingPathComponent("agent.json"))
    defer { try? FileManager.default.removeItem(at: directory) }
    let configuration = AgentConfiguration(kind: .standard, path: "/usr/local/bin/agent", arguments: ["--stdin"], additionalGuidance: "保留数字")
    try store.save(configuration)
    #expect(try store.load() == configuration)
}

@Test func missingAgentConfigurationUsesSafeDefault() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("agent.json")
    let loaded = try AgentConfigurationStore(fileURL: url).load()
    #expect(loaded.kind == .codex)
    #expect(loaded.path == AgentConfiguration.defaultCodexPath)
    #expect(loaded.arguments.isEmpty)
    #expect(!loaded.path.isEmpty)
}

@Test func agentExecutablePathNormalizesTildeAndWhitespace() {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    #expect(AgentConfiguration.normalizedExecutablePath("  ~/bin/agent  ") == "\(home)/bin/agent")
    #expect(AgentConfiguration.normalizedExecutablePath("/usr/local/bin/agent") == "/usr/local/bin/agent")
    #expect(AgentConfiguration.normalizedExecutablePath("   ") == "")
}

@Test func emptyAgentConfigurationIsReported() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = directory.appendingPathComponent("agent.json")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data().write(to: url)

    do {
        _ = try AgentConfigurationStore(fileURL: url).load()
        #expect(Bool(false))
    } catch let error as AgentConfigurationStoreError {
        #expect(error == .emptyFile)
    }
}

@Test func malformedAgentConfigurationStillSurfacesDecodeError() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = directory.appendingPathComponent("agent.json")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("{invalid".utf8).write(to: url)

    #expect(throws: DecodingError.self) {
        _ = try AgentConfigurationStore(fileURL: url).load()
    }
}

@Test func standardAgentConfigurationUsesStandardPathDiscovery() {
    let configuration = AgentConfiguration(kind: .standard)
    #expect(configuration.path == AgentConfiguration.defaultStandardPath)
    #expect(!configuration.path.isEmpty)
}

@Test func standardAgentPathDiscoveryPrefersAntigravityAndFallsBackSafely() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let firstDirectory = root.appendingPathComponent("first")
    let secondDirectory = root.appendingPathComponent("second")
    try FileManager.default.createDirectory(at: firstDirectory, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: secondDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let antigravity = secondDirectory.appendingPathComponent("antigravity")
    let agent = firstDirectory.appendingPathComponent("agent")
    try Data("#!/bin/sh\n".utf8).write(to: antigravity)
    try Data("#!/bin/sh\n".utf8).write(to: agent)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: antigravity.path)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: agent.path)

    let searchDirectories = [firstDirectory.path, secondDirectory.path]
    #expect(AgentConfiguration.discoverStandardPath(searchDirectories: searchDirectories) == antigravity.path)
    try FileManager.default.removeItem(at: antigravity)
    #expect(AgentConfiguration.discoverStandardPath(searchDirectories: searchDirectories) == agent.path)
    try FileManager.default.removeItem(at: agent)
    #expect(AgentConfiguration.discoverStandardPath(searchDirectories: searchDirectories) == "/usr/local/bin/agent")
}

@Test func agentArgumentParserPreservesQuotedArguments() throws {
    let arguments = try AgentArgumentParser.parse(#"--profile "local profile" --message 'hello world' path\ with\ spaces"#)
    #expect(arguments == ["--profile", "local profile", "--message", "hello world", "path with spaces"])
}

@Test func agentArgumentParserRejectsUnterminatedQuote() throws {
    do {
        _ = try AgentArgumentParser.parse(#"--profile "local"#)
        #expect(Bool(false))
    } catch let error as AgentArgumentParserError {
        #expect(error == .unterminatedQuote)
    }
}

@Test func agentArgumentParserRejectsDanglingEscape() throws {
    do {
        _ = try AgentArgumentParser.parse("--profile local\\")
        #expect(Bool(false))
    } catch let error as AgentArgumentParserError {
        #expect(error == .danglingEscape)
    }
}

@Test func agentArgumentParserKeepsEmptyQuotedArgument() throws {
    let arguments = try AgentArgumentParser.parse(#"--empty "" --single ''"#)
    #expect(arguments == ["--empty", "", "--single", ""])
}
