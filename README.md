# CodeView

`CodeView` is a SwiftUI source editor for macOS, iOS, and visionOS 26 or newer.
It uses SwiftUI's attributed `TextEditor` and imports neither AppKit nor UIKit.

The source `String` is authoritative. Syntax colors and debugger line markers
are a derived `AttributedString` presentation.

```swift
CodeView(
    source: $source,
    highlighter: .regex(rules),
    lineMarkers: [CodeLineMarker(line: 12, kind: .execution)],
    showsLineNumbers: true,
    onLineNumberTap: { line in toggleBreakpoint(at: line) }
)
```

`CodeHighlighter` accepts UTF-16 `CodeHighlightSpan` values from any lexer or
parser. The included regex adapter is useful for prototypes: rules have array
order priority, invalid expressions are ignored, and claimed ranges are kept
as intervals so large documents do not pay per-character bookkeeping costs.
Highlighting is debounced and evaluated away from the main actor. A result is
applied only if it still belongs to the current source revision, so a generated
lexer can service a large document without blocking typing or repainting stale
text.

The optional gutter follows the editor's vertical scroll geometry and draws
only visible physical line numbers. Breakpoint, execution, and diagnostic
markers are projected into both the source background and gutter. The gutter
and editor share explicit typography and CoreText-derived line metrics, which
prevents line-number drift over long documents. A small baseline correction
accounts for the difference between Canvas's typographic centering and the
text system's baseline placement.

`CodeView` does not parse source and does not assign semantic meaning. A host
language service owns tokenization, diagnostics, completion, and semantic
classification, then maps its tokens to `CodeHighlightSpan` and its debugger
state to `CodeLineMarker`.
