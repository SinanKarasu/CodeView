import Foundation
import Testing
@testable import CodeView

@Suite
struct CodeViewTests {
    @Test func regexRulesRespectPriorityAndUTF16Ranges() {
        let highlighter = CodeHighlighter.regex([
            RegexHighlightRule(#"(?m)#.*$"#, kind: .comment),
            RegexHighlightRule(#"\b(?:if|else)\b"#, kind: .keyword),
        ])
        let source = "if x # else is a comment"
        let spans = highlighter.highlights(in: source)

        #expect(spans.count == 2)
        #expect(spans[0] == CodeHighlightSpan(range: NSRange(location: 0, length: 2), kind: .keyword))
        #expect(spans[1].kind == .comment)
        #expect((source as NSString).substring(with: spans[1].range) == "# else is a comment")
    }

    @Test func invalidRegularExpressionsAreIgnored() {
        let highlighter = CodeHighlighter.regex([
            RegexHighlightRule("[", kind: .keyword),
        ])

        #expect(highlighter.highlights(in: "anything").isEmpty)
    }
}
