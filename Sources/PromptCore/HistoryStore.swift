import Foundation

public actor PromptHistoryStore {
    public let fileURL: URL
    public let maximumItems: Int
    private var items: [PromptHistoryItem]

    public init(fileURL: URL, maximumItems: Int = 50) throws {
        guard maximumItems > 0 else { throw HistoryStoreError.invalidMaximumItems }
        self.fileURL = fileURL
        self.maximumItems = maximumItems
        self.items = try Self.load(from: fileURL)
    }

    public init(maximumItems: Int = 50) throws {
        try self.init(fileURL: Self.defaultFileURL(), maximumItems: maximumItems)
    }

    public func all() -> [PromptHistoryItem] { items }

    @discardableResult
    public func append(input: String, result: RewriteResult, mode: RewriteMode = .automatic) throws -> PromptHistoryItem {
        let item = PromptHistoryItem(input: input, result: result, mode: mode)
        items.insert(item, at: 0)
        if items.count > maximumItems { items.removeLast(items.count - maximumItems) }
        try persist()
        return item
    }

    public func removeAll() throws {
        items.removeAll()
        try persist()
    }

    @discardableResult
    public func replace(with replacement: [PromptHistoryItem]) throws -> [PromptHistoryItem] {
        items = Array(replacement.prefix(maximumItems))
        try persist()
        return items
    }

    public func remove(id: UUID) throws {
        items.removeAll { $0.id == id }
        try persist()
    }

    private func persist() throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder.promptCore.encode(items)
        try data.write(to: fileURL, options: .atomic)
    }

    private static func load(from url: URL) throws -> [PromptHistoryItem] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { return [] }
        return try JSONDecoder.promptCore.decode([PromptHistoryItem].self, from: data)
    }

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("PromptCraft Studio/history.json")
    }
}

public enum HistoryStoreError: Error, Equatable {
    case invalidMaximumItems
}

private extension JSONEncoder {
    static var promptCore: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var promptCore: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
