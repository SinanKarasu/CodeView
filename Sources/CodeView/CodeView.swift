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
    @State private var presentedMarkers: [PresentedLineMarker] = []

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
                // A source synchronization replaces the attributed value and
                // arrives here too. It has already been highlighted by
                // `synchronizeFromSource`; only actual character edits need a
                // second presentation pass.
                guard source != editedSource else { return }
                source = editedSource
                applyPresentation(to: editedSource)
            }
            .onChange(of: lineMarkers) { _, _ in
                applyMarkerProjection(to: String(presentedText.characters))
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
        presentedMarkers = markerRanges
    }

    /// Change only line backgrounds when debugger state advances. Syntax
    /// colours are a projection of the source and do not need to be rebuilt
    /// merely because execution moved from one line to the next.
    private func applyMarkerProjection(to plainSource: String) {
        let nextMarkers = lineMarkerRanges(in: plainSource)
        guard nextMarkers != presentedMarkers else { return }

        let previousByRange = Dictionary(uniqueKeysWithValues:
            presentedMarkers.map { ($0.range, $0.kind) })
        let nextByRange = Dictionary(uniqueKeysWithValues:
            nextMarkers.map { ($0.range, $0.kind) })
        let changedRanges = Set(previousByRange.keys).union(nextByRange.keys).filter {
            previousByRange[$0] != nextByRange[$0]
        }

        presentedText.transform(updating: &selection) { text in
            for range in changedRanges {
                guard
                    let sourceRange = Range(range, in: plainSource),
                    let attributedRange = Range(sourceRange, in: text)
                else { continue }
                text[attributedRange].backgroundColor = nil
            }

            for marker in nextMarkers where changedRanges.contains(marker.range) {
                guard
                    let sourceRange = Range(marker.range, in: plainSource),
                    let attributedRange = Range(sourceRange, in: text)
                else { continue }
                text[attributedRange].backgroundColor = theme.background(for: marker.kind)
            }
        }
        presentedMarkers = nextMarkers
    }

    private func lineMarkerRanges(in source: String) -> [PresentedLineMarker] {
        guard !source.isEmpty else { return [] }
        let nsSource = source as NSString
        var starts: [Int] = [0]

        for offset in 0 ..< nsSource.length where nsSource.character(at: offset) == 10 {
            starts.append(offset + 1)
        }

        // A line may simultaneously carry a diagnostic, breakpoint, and the
        // execution cursor. Present the most immediate state deterministically
        // so the differential update has one value per range.
        var kindByLine: [Int: CodeLineMarkerKind] = [:]
        for marker in lineMarkers where marker.line > 0 && marker.line <= starts.count {
            if Self.priority(marker.kind) >= Self.priority(kindByLine[marker.line]) {
                kindByLine[marker.line] = marker.kind
            }
        }

        return kindByLine.sorted { $0.key < $1.key }.map { line, kind in
            let start = starts[line - 1]
            let end = line < starts.count ? starts[line] : nsSource.length
            return PresentedLineMarker(
                range: NSRange(location: start, length: max(0, end - start)),
                kind: kind)
        }
    }

    private static func priority(_ kind: CodeLineMarkerKind?) -> Int {
        switch kind {
        case .diagnostic: return 1
        case .breakpoint: return 2
        case .execution: return 3
        case nil: return 0
        }
    }
}

private struct PresentedLineMarker: Hashable {
    let range: NSRange
    let kind: CodeLineMarkerKind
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
