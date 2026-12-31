import Foundation

public enum AgentArgumentParserError: Error, Equatable, Sendable {
    case unterminatedQuote
    case danglingEscape
}

/// Parses the argument field without invoking a shell or performing expansion.
public enum AgentArgumentParser {
    public static func parse(_ text: String) throws -> [String] {
        var arguments: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false
        var hasContent = false

        for character in text {
            if escaping {
                current.append(character)
                escaping = false
                hasContent = true
                continue
            }

            if character == "\\" && quote != "'" {
                escaping = true
                hasContent = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                    hasContent = true
                }
                continue
            }

            if character == "'" || character == "\"" {
                quote = character
                hasContent = true
            } else if character.isWhitespace {
                if hasContent {
                    arguments.append(current)
                    current = ""
                    hasContent = false
                }
            } else {
                current.append(character)
                hasContent = true
            }
        }

        if escaping { throw AgentArgumentParserError.danglingEscape }
        if quote != nil { throw AgentArgumentParserError.unterminatedQuote }
        if hasContent { arguments.append(current) }
        return arguments
    }
}
