import Foundation
import SwiftUI

public enum CodeTokenKind: String, Hashable, Sendable {
    case keyword
    case string
    case number
    case comment
    case type
    case identifier
    case `operator`
    case punctuation
    case directive
}

/// A UTF-16 source range and its semantic token classification.
///
/// UTF-16 matches `NSRange`, ANTLR token offsets, and Apple's text-system
/// coordinate space. Invalid or stale ranges are ignored by the view.
public struct CodeHighlightSpan: Hashable, Sendable {
    public var range: NSRange
    public var kind: CodeTokenKind

    public init(range: NSRange, kind: CodeTokenKind) {
        self.range = range
        self.kind = kind
    }
}

/// Type-erased syntax highlighting. Parsers and lexers can provide spans
/// without depending on SwiftUI.
public struct CodeHighlighter: Sendable {
    private let body: @Sendable (String) -> [CodeHighlightSpan]

    public init(_ body: @escaping @Sendable (String) -> [CodeHighlightSpan]) {
        self.body = body
    }

    public func highlights(in source: String) -> [CodeHighlightSpan] {
        body(source)
    }

    public static let plain = CodeHighlighter { _ in [] }
}

public enum CodeLineMarkerKind: String, Hashable, Sendable {
    case breakpoint
    case execution
    case diagnostic
}

/// A semantic annotation anchored to a one-based source line.
///
/// The debugger owns marker state. `CodeView` only presents it.
public struct CodeLineMarker: Identifiable, Hashable, Sendable {
    /// Semantic identity keeps an unchanged marker stable across SwiftUI body
    /// evaluations. A fresh UUID here makes `onChange(of: lineMarkers)` fire
    /// on every redraw and can repeatedly re-highlight a large document.
    public let id: String
    public var line: Int
    public var kind: CodeLineMarkerKind
    public var message: String?

    public init(
        id: String? = nil,
        line: Int,
        kind: CodeLineMarkerKind,
        message: String? = nil
    ) {
        self.id = id ?? "\(kind.rawValue):\(line):\(message ?? "")"
        self.line = line
        self.kind = kind
        self.message = message
    }
}

public struct CodeViewTheme: Sendable {
    public var text: Color
    public var keyword: Color
    public var string: Color
    public var number: Color
    public var comment: Color
    public var type: Color
    public var identifier: Color
    public var operatorColor: Color
    public var punctuation: Color
    public var directive: Color
    public var breakpointLine: Color
    public var executionLine: Color
    public var diagnosticLine: Color

    public init(
        text: Color,
        keyword: Color,
        string: Color,
        number: Color,
        comment: Color,
        type: Color,
        identifier: Color,
        operatorColor: Color,
        punctuation: Color,
        directive: Color,
        breakpointLine: Color,
        executionLine: Color,
        diagnosticLine: Color
    ) {
        self.text = text
        self.keyword = keyword
        self.string = string
        self.number = number
        self.comment = comment
        self.type = type
        self.identifier = identifier
        self.operatorColor = operatorColor
        self.punctuation = punctuation
        self.directive = directive
        self.breakpointLine = breakpointLine
        self.executionLine = executionLine
        self.diagnosticLine = diagnosticLine
    }

    public static let `default` = CodeViewTheme(
        text: .primary,
        keyword: Color(red: 0.72, green: 0.22, blue: 0.68),
        string: Color(red: 0.78, green: 0.25, blue: 0.18),
        number: Color(red: 0.16, green: 0.48, blue: 0.72),
        comment: .secondary,
        type: Color(red: 0.08, green: 0.55, blue: 0.54),
        identifier: .primary,
        operatorColor: Color(red: 0.58, green: 0.30, blue: 0.78),
        punctuation: .secondary,
        directive: Color(red: 0.80, green: 0.42, blue: 0.12),
        breakpointLine: Color.red.opacity(0.16),
        executionLine: Color.yellow.opacity(0.18),
        diagnosticLine: Color.orange.opacity(0.14)
    )

    func color(for kind: CodeTokenKind) -> Color {
        switch kind {
        case .keyword: keyword
        case .string: string
        case .number: number
        case .comment: comment
        case .type: type
        case .identifier: identifier
        case .operator: operatorColor
        case .punctuation: punctuation
        case .directive: directive
        }
    }

    func background(for kind: CodeLineMarkerKind) -> Color {
        switch kind {
        case .breakpoint: breakpointLine
        case .execution: executionLine
        case .diagnostic: diagnosticLine
        }
    }
}
