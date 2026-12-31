import Foundation

public enum AgentKind: String, Codable, Sendable {
    case codex
    case standard
}

public struct AgentConfiguration: Codable, Equatable, Sendable {
    public let kind: AgentKind
    public let path: String
    public let arguments: [String]
    public let additionalGuidance: String

    public init(kind: AgentKind = .codex, path: String = AgentConfiguration.defaultCodexPath, arguments: [String] = [], additionalGuidance: String = "") {
        self.kind = kind
        self.path = path
        self.arguments = arguments
        self.additionalGuidance = additionalGuidance
    }

    public init(kind: AgentKind, arguments: [String] = [], additionalGuidance: String = "") {
        self.init(
            kind: kind,
            path: kind == .codex ? Self.defaultCodexPath : Self.defaultStandardPath,
            arguments: arguments,
            additionalGuidance: additionalGuidance
        )
    }

    /// Trims user input and expands a leading `~` without invoking a shell.
    public static func normalizedExecutablePath(_ rawPath: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == "~" || trimmed.hasPrefix("~/") else { return trimmed }
        return (trimmed as NSString).expandingTildeInPath
    }

    public static var defaultCodexPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "\(home)/.local/bin/codex",
            "\(home)/bin/codex",
            "/usr/bin/codex"
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) ?? candidates[0]
    }

    /// Finds a locally installed generic CLI adapter without invoking a shell.
    /// The fallback remains the historical path so existing configurations keep
    /// the same behavior when no adapter is installed.
    public static var defaultStandardPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let searchDirectories = ((ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            + ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/bin", "/usr/bin"])
        return discoverStandardPath(searchDirectories: searchDirectories)
    }

    static func discoverStandardPath(searchDirectories: [String], fileManager: FileManager = .default) -> String {
        for directory in searchDirectories where !directory.isEmpty {
            for name in ["antigravity", "agent"] {
                let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name).path
                if fileManager.isExecutableFile(atPath: candidate) { return candidate }
            }
        }
        return "/usr/local/bin/agent"
    }
}

public struct AgentConfigurationStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = AgentConfigurationStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public func load() throws -> AgentConfiguration {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return AgentConfiguration() }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw AgentConfigurationStoreError.emptyFile }
        return try JSONDecoder().decode(AgentConfiguration.self, from: data)
    }

    public func save(_ configuration: AgentConfiguration) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("PromptCraft Studio/agent.json")
    }
}

public enum AgentConfigurationStoreError: Error, Equatable, Sendable {
    case emptyFile
}
