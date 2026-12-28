import Foundation

/// Reads Valve's KeyValues text format (libraryfolders.vdf, appmanifest_*.acf).
enum VDF {
    indirect enum Value {
        case text(String)
        case object([String: Value])

        subscript(key: String) -> Value? {
            guard case .object(let entries) = self else { return nil }
            return entries[key] ?? entries.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
        }

        var text: String? {
            if case .text(let value) = self { return value }
            return nil
        }

        var entries: [String: Value] {
            if case .object(let entries) = self { return entries }
            return [:]
        }
    }

    static func parse(_ url: URL) -> Value? {
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var tokens = tokenize(source)[...]
        var root: [String: Value] = [:]
        while let key = tokens.popFirst() {
            guard case .string(let name) = key, let value = parseValue(&tokens) else { break }
            root[name] = value
        }
        return .object(root)
    }

    private enum Token {
        case string(String)
        case open
        case close
    }

    private static func parseValue(_ tokens: inout ArraySlice<Token>) -> Value? {
        switch tokens.popFirst() {
        case .string(let value):
            return .text(value)
        case .open:
            var entries: [String: Value] = [:]
            while let token = tokens.popFirst() {
                guard case .string(let key) = token else { break }
                guard let value = parseValue(&tokens) else { break }
                entries[key] = value
            }
            return .object(entries)
        default:
            return nil
        }
    }

    private static func tokenize(_ source: String) -> [Token] {
        var tokens: [Token] = []
        var iterator = source.makeIterator()
        while let character = iterator.next() {
            switch character {
            case "{": tokens.append(.open)
            case "}": tokens.append(.close)
            case "\"":
                var value = ""
                while let next = iterator.next(), next != "\"" {
                    if next == "\\", let escaped = iterator.next() {
                        value.append(escaped == "n" ? "\n" : escaped == "t" ? "\t" : escaped)
                    } else {
                        value.append(next)
                    }
                }
                tokens.append(.string(value))
            case "/":
                // Comments run to the end of the line.
                while let next = iterator.next(), next != "\n" {}
            default:
                continue
            }
        }
        return tokens
    }
}
