import Foundation
import SwiftUI

enum CodeSyntaxRole: Equatable {
    case keyword
    case type
    case string
    case number
    case comment
}

struct CodeSyntaxToken: Equatable {
    let range: NSRange
    let role: CodeSyntaxRole
}

enum CodeSyntaxHighlighter {
    static func tokens(in code: String, language: String?) -> [CodeSyntaxToken] {
        let source = code as NSString
        let syntax = LanguageSyntax(language: language)
        var tokens: [CodeSyntaxToken] = []
        var offset = 0

        while offset < source.length {
            if syntax.blockComments, matches("/*", at: offset, in: source) {
                let end = endOfBlockComment(startingAt: offset, in: source)
                tokens.append(token(from: offset, to: end, role: .comment))
                offset = end
                continue
            }
            if let prefix = syntax.lineCommentPrefixes.first(
                where: { matches($0, at: offset, in: source) }
            ) {
                let end = endOfLine(startingAt: offset + prefix.utf16.count, in: source)
                tokens.append(token(from: offset, to: end, role: .comment))
                offset = end
                continue
            }

            let character = source.character(at: offset)
            if quote(character) {
                let end = endOfString(startingAt: offset, quote: character, in: source)
                tokens.append(token(from: offset, to: end, role: .string))
                offset = end
                continue
            }
            if digit(character) {
                let end = endOfNumber(startingAt: offset, in: source)
                tokens.append(token(from: offset, to: end, role: .number))
                offset = end
                continue
            }
            if identifierStart(character) {
                let end = endOfIdentifier(startingAt: offset, in: source)
                let range = NSRange(location: offset, length: end - offset)
                let word = source.substring(with: range)
                if syntax.keywords.contains(word) {
                    tokens.append(CodeSyntaxToken(range: range, role: .keyword))
                } else if syntax.types.contains(word) || startsWithUppercase(word) {
                    tokens.append(CodeSyntaxToken(range: range, role: .type))
                }
                offset = end
                continue
            }
            offset += 1
        }
        return tokens
    }

    static func attributedText(_ code: String, language: String?) -> AttributedString {
        var rendered = AttributedString()
        var offset = 0
        for token in tokens(in: code, language: language) {
            let prefixRange = NSRange(
                location: offset,
                length: token.range.location - offset
            )
            append(code, range: prefixRange, to: &rendered)
            var highlighted = attributedSubstring(code, range: token.range)
            highlighted.foregroundColor = color(token.role)
            rendered.append(highlighted)
            offset = token.range.location + token.range.length
        }
        let remaining = (code as NSString).length - offset
        append(code, range: NSRange(location: offset, length: remaining), to: &rendered)
        return rendered
    }

    private static func append(
        _ source: String,
        range: NSRange,
        to rendered: inout AttributedString
    ) {
        guard range.length > 0 else { return }
        rendered.append(attributedSubstring(source, range: range))
    }

    private static func attributedSubstring(_ source: String, range: NSRange) -> AttributedString {
        AttributedString((source as NSString).substring(with: range))
    }

    private static func color(_ role: CodeSyntaxRole) -> Color {
        switch role {
        case .keyword:
            return .purple
        case .type:
            return .teal
        case .string:
            return .red
        case .number:
            return .blue
        case .comment:
            return .green
        }
    }

    private static func endOfBlockComment(startingAt start: Int, in source: NSString) -> Int {
        let searchStart = min(start + 2, source.length)
        let searchRange = NSRange(location: searchStart, length: source.length - searchStart)
        let closing = source.range(of: "*/", options: [], range: searchRange)
        return closing.location == NSNotFound ? source.length : closing.location + closing.length
    }

    private static func endOfLine(startingAt start: Int, in source: NSString) -> Int {
        var offset = start
        while offset < source.length, source.character(at: offset) != 10 {
            offset += 1
        }
        return offset
    }

    private static func endOfString(
        startingAt start: Int,
        quote: unichar,
        in source: NSString
    ) -> Int {
        var offset = start + 1
        var escaped = false
        while offset < source.length {
            let character = source.character(at: offset)
            if escaped {
                escaped = false
            } else if character == 92 {
                escaped = true
            } else if character == quote {
                return offset + 1
            }
            offset += 1
        }
        return source.length
    }

    private static func endOfNumber(startingAt start: Int, in source: NSString) -> Int {
        var offset = start + 1
        while offset < source.length {
            let character = source.character(at: offset)
            guard digit(character) || character == 46 || character == 95 else { break }
            offset += 1
        }
        return offset
    }

    private static func endOfIdentifier(startingAt start: Int, in source: NSString) -> Int {
        var offset = start + 1
        while offset < source.length, identifierContinuation(source.character(at: offset)) {
            offset += 1
        }
        return offset
    }

    private static func token(from start: Int, to end: Int, role: CodeSyntaxRole) -> CodeSyntaxToken {
        CodeSyntaxToken(range: NSRange(location: start, length: end - start), role: role)
    }

    private static func matches(_ value: String, at offset: Int, in source: NSString) -> Bool {
        let length = value.utf16.count
        guard offset + length <= source.length else { return false }
        return source.substring(with: NSRange(location: offset, length: length)) == value
    }

    private static func quote(_ character: unichar) -> Bool {
        character == 34 || character == 39 || character == 96
    }

    private static func digit(_ character: unichar) -> Bool {
        character >= 48 && character <= 57
    }

    private static func identifierStart(_ character: unichar) -> Bool {
        character == 36 || character == 95 || scalar(character).map(CharacterSet.letters.contains) == true
    }

    private static func identifierContinuation(_ character: unichar) -> Bool {
        identifierStart(character) || digit(character)
    }

    private static func scalar(_ character: unichar) -> UnicodeScalar? {
        UnicodeScalar(UInt32(character))
    }

    private static func startsWithUppercase(_ word: String) -> Bool {
        word.unicodeScalars.first.map(CharacterSet.uppercaseLetters.contains) == true
    }
}

private struct LanguageSyntax {
    let keywords: Set<String>
    let types: Set<String>
    let lineCommentPrefixes: [String]
    let blockComments: Bool

    init(language: String?) {
        let identifier = Self.identifier(language)
        keywords = Self.keywords(identifier)
        types = Self.types(identifier)
        lineCommentPrefixes = Self.lineCommentPrefixes(identifier)
        blockComments = Self.blockComments(identifier)
    }

    private static func identifier(_ language: String?) -> String {
        let raw = language?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map(String.init) ?? ""
        switch raw {
        case "py", "python3":
            return "python"
        case "js", "jsx", "node":
            return "javascript"
        case "ts", "tsx":
            return "typescript"
        case "sh", "shell", "zsh":
            return "bash"
        case "yml":
            return "yaml"
        case "rs":
            return "rust"
        default:
            return raw
        }
    }

    private static func keywords(_ language: String) -> Set<String> {
        switch language {
        case "swift":
            return words(
                "actor associatedtype break case catch class continue default defer deinit "
                    + "do else enum extension fallthrough false fileprivate for func guard if import "
                    + "in init inout internal let nil open private protocol public repeat rethrows "
                    + "return self static struct subscript super switch throw throws true try typealias "
                    + "var where while"
            )
        case "python":
            return words(
                "and as assert async await break case class continue def del elif else except False "
                    + "finally for from global if import in is lambda match None nonlocal not or pass "
                    + "raise return True try while with yield"
            )
        case "javascript", "typescript":
            return words(
                "async await break case catch class const continue debugger default delete do else "
                    + "enum export extends false finally for from function if implements import in "
                    + "instanceof interface let new null of package private protected public return "
                    + "static super switch this throw true try typeof undefined var void while with yield"
            )
        case "bash":
            return words("case do done elif else esac export fi for function if in local then until while")
        case "rust":
            return words(
                "as async await break const continue crate dyn else enum extern false fn for if impl in "
                    + "let loop match mod move mut pub ref return self static struct super trait true "
                    + "type unsafe use where while"
            )
        case "sql":
            return words(
                "and as asc by create delete desc distinct drop from group having insert into join limit "
                    + "not null on or order select table union update values where"
            )
        default:
            return words(
                "break case catch class const continue else enum false for func function if import let "
                    + "nil null private public return static struct switch throw true try var while"
            )
        }
    }

    private static func types(_ language: String) -> Set<String> {
        switch language {
        case "swift":
            return words("Any Bool Character Data Date Double Error Float Int String URL Void")
        case "python":
            return words("bool bytes dict float int list object set str tuple")
        case "javascript", "typescript":
            return words("any bigint boolean never number object string symbol unknown void")
        case "rust":
            return words("bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize")
        default:
            return words("bool boolean char double float int long number object string void")
        }
    }

    private static func lineCommentPrefixes(_ language: String) -> [String] {
        switch language {
        case "python", "bash", "yaml", "ruby":
            return ["#"]
        case "sql":
            return ["--"]
        case "json":
            return []
        default:
            return ["//"]
        }
    }

    private static func blockComments(_ language: String) -> Bool {
        !["python", "bash", "yaml", "ruby", "json"].contains(language)
    }

    private static func words(_ value: String) -> Set<String> {
        Set(value.split(separator: " ").map(String.init))
    }
}
