import Foundation

public enum RewriteDisposition: String, Codable, Sendable {
    case rewritten
    case clarification
    case unchanged
}

public enum RewriteMode: String, Codable, CaseIterable, Sendable {
    case automatic
    case engineering
    case planning
    case writing
    case research

    public var displayName: String {
        switch self {
        case .automatic: return "自动识别"
        case .engineering: return "工程排查"
        case .planning: return "需求规划"
        case .writing: return "写作润色"
        case .research: return "资料研究"
        }
    }
}

public struct Reference: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let principle: String
    public let application: String

    public init(id: String, title: String, principle: String, application: String) {
        self.id = id
        self.title = title
        self.principle = principle
        self.application = application
    }
}

public struct RewriteResult: Codable, Sendable, Equatable {
    public let title: String
    public let body: String
    public let disposition: RewriteDisposition
    public let references: [Reference]

    public init(title: String, body: String, disposition: RewriteDisposition, references: [Reference] = []) {
        self.title = title
        self.body = body
        self.disposition = disposition
        self.references = references
    }
}

public protocol PromptRewriter: Sendable {
    func rewrite(_ input: String) async throws -> RewriteResult
}

public struct PromptHistoryItem: Identifiable, Codable, Sendable {
    public let id: UUID
    public let input: String
    public let result: RewriteResult
    public let createdAt: Date
    public let mode: RewriteMode

    public init(input: String, result: RewriteResult, createdAt: Date = .now, mode: RewriteMode = .automatic) {
        self.id = UUID()
        self.input = input
        self.result = result
        self.createdAt = createdAt
        self.mode = mode
    }

    private enum CodingKeys: String, CodingKey { case id, input, result, createdAt, mode }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        input = try container.decode(String.self, forKey: .input)
        result = try container.decode(RewriteResult.self, forKey: .result)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        mode = try container.decodeIfPresent(RewriteMode.self, forKey: .mode) ?? .automatic
    }
}
