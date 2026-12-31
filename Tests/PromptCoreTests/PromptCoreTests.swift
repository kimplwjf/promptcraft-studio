import Testing
@testable import PromptCore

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
