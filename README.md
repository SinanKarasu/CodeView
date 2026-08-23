# CodeView

`CodeView` is a SwiftUI-only source editor for macOS, iOS, and visionOS 26 or
newer. It uses SwiftUI's attributed `TextEditor`; the package imports neither
AppKit nor UIKit.

The source `String` is authoritative. Syntax colors and debugger line markers
are a derived `AttributedString` presentation.

```swift
CodeView(
    source: $source,
    highlighter: .regex(rules),
    lineMarkers: [CodeLineMarker(line: 12, kind: .execution)]
)
```

The line-marker model intentionally does not prescribe a gutter. A future
renderer can show the same `.breakpoint`, `.execution`, and `.diagnostic`
markers in a gutter, in the text background, or in a spatial presentation.
