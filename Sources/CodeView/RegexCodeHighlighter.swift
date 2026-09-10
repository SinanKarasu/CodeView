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
            // Earlier rules have priority. Keep the UTF-16 ranges they claimed
            // as a sorted, non-overlapping interval list rather than an
            // IndexSet of every individual character. On a large source file,
            // constructing/intersecting one IndexSet per token turns lexical
            // colouring into tens of seconds of character-level bookkeeping.
            var claimed: [NSRange] = []
            var spans: [CodeHighlightSpan] = []

            for (expression, kind) in compiledRules {
                var accepted: [NSRange] = []
                var claimedIndex = 0

                for match in expression.matches(in: source, range: searchRange) {
                    let range = match.range
                    guard range.location != NSNotFound, range.length > 0 else { continue }

                    while claimedIndex < claimed.count,
                          NSMaxRange(claimed[claimedIndex]) <= range.location {
                        claimedIndex += 1
                    }
                    guard claimedIndex == claimed.count
                            || claimed[claimedIndex].location >= NSMaxRange(range)
                    else { continue }

                    accepted.append(range)
                    spans.append(CodeHighlightSpan(range: range, kind: kind))
                }

                claimed = mergeSortedRanges(claimed, accepted)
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

/// Merge two already-sorted, internally non-overlapping range lists. Adjacent
/// ranges can be coalesced because `claimed` tracks occupancy, not token kind.
private func mergeSortedRanges(_ lhs: [NSRange], _ rhs: [NSRange]) -> [NSRange] {
    var result: [NSRange] = []
    result.reserveCapacity(lhs.count + rhs.count)
    var left = 0
    var right = 0

    func append(_ range: NSRange) {
        guard let last = result.last else {
            result.append(range)
            return
        }
        if NSMaxRange(last) >= range.location {
            result[result.count - 1] = NSRange(
                location: last.location,
                length: max(NSMaxRange(last), NSMaxRange(range)) - last.location)
        } else {
            result.append(range)
        }
    }

    while left < lhs.count || right < rhs.count {
        if right == rhs.count
            || (left < lhs.count && lhs[left].location <= rhs[right].location) {
            append(lhs[left])
            left += 1
        } else {
            append(rhs[right])
            right += 1
        }
    }
    return result
}
