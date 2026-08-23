import Foundation
import SwiftUI

/// A SwiftUI-only attributed source editor.
///
/// `source` contains characters only. Highlighting and debugger markers are a
/// projection rebuilt over the editor's private `AttributedString`.
public struct CodeView: View {
    @Binding private var source: String
    private let highlighter: CodeHighlighter
    private let lineMarkers: [CodeLineMarker]
    private let theme: CodeViewTheme

    @State private var presentedText: AttributedString
    @State private var selection = AttributedTextSelection()

    public init(
        source: Binding<String>,
        highlighter: CodeHighlighter = .plain,
        lineMarkers: [CodeLineMarker] = [],
        theme: CodeViewTheme = .default
    ) {
        _source = source
        self.highlighter = highlighter
        self.lineMarkers = lineMarkers
        self.theme = theme
        _presentedText = State(initialValue: AttributedString(source.wrappedValue))
    }

    public var body: some View {
        TextEditor(text: $presentedText, selection: $selection)
            .font(.system(.body, design: .monospaced))
            .autocorrectionDisabled()
            .codeInputAutocapitalizationDisabled()
            .textInputFormattingControlVisibility(.hidden, for: .all)
            .onAppear {
                synchronizeFromSource(source)
            }
            .onChange(of: source) { _, newSource in
                synchronizeFromSource(newSource)
            }
            .onChange(of: String(presentedText.characters)) { _, editedSource in
                if source != editedSource {
                    source = editedSource
                }
                applyPresentation(to: editedSource)
            }
            .onChange(of: lineMarkers) { _, _ in
                applyPresentation(to: String(presentedText.characters))
            }
    }

    private func synchronizeFromSource(_ newSource: String) {
        if String(presentedText.characters) != newSource {
            presentedText = AttributedString(newSource)
        }
        applyPresentation(to: newSource)
    }

    private func applyPresentation(to plainSource: String) {
        let spans = highlighter.highlights(in: plainSource)
        let markerRanges = lineMarkerRanges(in: plainSource)

        presentedText.transform(updating: &selection) { text in
            guard text.startIndex != text.endIndex else { return }
            let fullRange = text.startIndex ..< text.endIndex
            text[fullRange].setAttributes(AttributeContainer())
            text[fullRange].foregroundColor = theme.text

            for span in spans {
                guard
                    let sourceRange = Range(span.range, in: plainSource),
                    let attributedRange = Range(sourceRange, in: text)
                else { continue }
                text[attributedRange].foregroundColor = theme.color(for: span.kind)
            }

            for markerRange in markerRanges {
                guard
                    let sourceRange = Range(markerRange.range, in: plainSource),
                    let attributedRange = Range(sourceRange, in: text)
                else { continue }
                text[attributedRange].backgroundColor = theme.background(for: markerRange.kind)
            }
        }
    }

    private func lineMarkerRanges(in source: String) -> [(range: NSRange, kind: CodeLineMarkerKind)] {
        guard !source.isEmpty else { return [] }
        let nsSource = source as NSString
        var starts: [Int] = [0]

        for offset in 0 ..< nsSource.length where nsSource.character(at: offset) == 10 {
            starts.append(offset + 1)
        }

        return lineMarkers.compactMap { marker in
            guard marker.line > 0, marker.line <= starts.count else { return nil }
            let start = starts[marker.line - 1]
            let end = marker.line < starts.count ? starts[marker.line] : nsSource.length
            return (NSRange(location: start, length: max(0, end - start)), marker.kind)
        }
    }
}

private extension View {
    @ViewBuilder
    func codeInputAutocapitalizationDisabled() -> some View {
#if os(iOS) || os(visionOS)
        textInputAutocapitalization(.never)
#else
        self
#endif
    }
}
