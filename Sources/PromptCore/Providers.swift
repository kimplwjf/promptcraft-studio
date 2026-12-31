import Foundation

public struct AgentRequestContext: Codable, Sendable {
    public let source: String
    public let history: [PromptHistoryItem]

    public init(source: String, history: [PromptHistoryItem] = []) {
        self.source = source
        self.history = history
    }
}

public protocol AgentProvider: Sendable {
    func rewrite(input: String, context: AgentRequestContext) async throws -> RewriteResult
}

public struct OfflineAgentProvider: AgentProvider {
    private let engine: LocalRewriteEngine

    public init(engine: LocalRewriteEngine = .init()) {
        self.engine = engine
    }

    public func rewrite(input: String, context: AgentRequestContext) async throws -> RewriteResult {
        try await engine.rewrite(input)
    }
}
