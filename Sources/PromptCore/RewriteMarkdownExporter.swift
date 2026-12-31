import Foundation

public enum RewriteMarkdownExporter {
    public static func filename(for result: RewriteResult) -> String {
        let safeTitle = result.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return (safeTitle.isEmpty ? "promptcraft-result" : safeTitle) + ".md"
    }

    public static func render(_ result: RewriteResult) -> String {
        var markdown = "# \(result.title)\n\n\(result.body)\n"
        if !result.references.isEmpty {
            markdown += "\n## 方法参考\n\n"
            markdown += result.references.map { "- \($0.title) · \($0.application)" }.joined(separator: "\n")
            markdown += "\n"
        }
        return markdown
    }
}
