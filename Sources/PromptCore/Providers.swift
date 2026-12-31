import Foundation

public struct AgentRequestContext: Codable, Sendable {
    public let source: String
    public let history: [PromptHistoryItem]
    public let mode: RewriteMode

    public init(source: String, history: [PromptHistoryItem] = [], mode: RewriteMode = .automatic) {
        self.source = source
        self.history = history
        self.mode = mode
    }

    private enum CodingKeys: String, CodingKey { case source, history, mode }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decode(String.self, forKey: .source)
        history = try container.decode([PromptHistoryItem].self, forKey: .history)
        mode = try container.decodeIfPresent(RewriteMode.self, forKey: .mode) ?? .automatic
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
        try await engine.rewrite(input, mode: context.mode)
    }
}
