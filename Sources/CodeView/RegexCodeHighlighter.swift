import Foundation

public struct RegexHighlightRule: Hashable, Sendable {
    public var pattern: String
    public var kind: CodeTokenKind
    public var caseInsensitive: Bool

    public init(
        _ pattern: String,
        kind: CodeTokenKind,
        caseInsensitive: Bool = false
    ) {
        self.pattern = pattern
        self.kind = kind
        self.caseInsensitive = caseInsensitive
    }
}

public extension CodeHighlighter {
    /// A small lexical highlighter suitable for prototypes and simple
    /// languages. Rules have priority in array order; later matches never
    /// overwrite characters already claimed by an earlier rule.
    static func regex(_ rules: [RegexHighlightRule]) -> CodeHighlighter {
        // Compile once when the highlighter is constructed. Highlighting is a
        // frequent projection operation and large source files otherwise pay
        // regex compilation cost on every edit or marker change.
        let compiledRules = rules.compactMap { rule -> (NSRegularExpression, CodeTokenKind)? in
            let options: NSRegularExpression.Options = rule.caseInsensitive
                ? [.caseInsensitive]
                : []
            guard let expression = try? NSRegularExpression(
                pattern: rule.pattern,
                options: options
            ) else { return nil }
            return (expression, rule.kind)
        }

        return CodeHighlighter { source in
            let sourceLength = (source as NSString).length
            let searchRange = NSRange(location: 0, length: sourceLength)
            var claimed = IndexSet()
            var spans: [CodeHighlightSpan] = []

            for (expression, kind) in compiledRules {
                for match in expression.matches(in: source, range: searchRange) {
                    let range = match.range
                    guard range.location != NSNotFound, range.length > 0 else { continue }
                    let indices = IndexSet(integersIn: range.location ..< NSMaxRange(range))
                    guard claimed.intersection(indices).isEmpty else { continue }
                    claimed.formUnion(indices)
                    spans.append(CodeHighlightSpan(range: range, kind: kind))
                }
            }

            return spans.sorted { lhs, rhs in
                if lhs.range.location == rhs.range.location {
                    return lhs.range.length > rhs.range.length
                }
                return lhs.range.location < rhs.range.location
            }
        }
    }
}
