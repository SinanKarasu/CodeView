import CoreText
import Foundation
import SwiftUI

/// Typography shared by the editable text and the independently drawn gutter.
///
/// A gutter cannot follow a `TextEditor` by guessing its line pitch: even a
/// small error accumulates visibly over a long source file. Keep the point size
/// explicit and derive the line fragment height from the corresponding system
/// font metrics instead.
enum CodeTypography {
    static let pointSize: CGFloat = 13
    static let editorFont = Font.system(size: pointSize, design: .monospaced)
    static let lineHeight: CGFloat = {
        guard let font = CTFontCreateUIFontForLanguage(.system, pointSize, nil) else {
            return 16
        }
        return ceil(
            CTFontGetAscent(font)
                + CTFontGetDescent(font)
                + CTFontGetLeading(font))
    }()

    /// SwiftUI's text editor begins its first line eight points below its top
    /// edge on the supported Apple platforms.
    static let topInset: CGFloat = 8

    /// Canvas centers a resolved `Text` by its typographic bounds, whereas the
    /// text system places glyphs on a baseline. Correct the resulting optical
    /// difference so gutter digits share the editor's apparent baseline.
    static let gutterBaselineCorrection: CGFloat = -1
}

/// A SwiftUI-only attributed source editor.
///
/// `source` contains characters only. Highlighting and debugger markers are a
/// projection rebuilt over the editor's private `AttributedString`.
public struct CodeView: View {
    @Binding private var source: String
    private let highlighter: CodeHighlighter
    private let lineMarkers: [CodeLineMarker]
    private let theme: CodeViewTheme
    private let showsLineNumbers: Bool
    private let onLineNumberTap: ((Int) -> Void)?

    @State private var presentedText: AttributedString
    @State private var selection = AttributedTextSelection()
    @State private var presentedMarkers: [PresentedLineMarker] = []
    @State private var verticalScrollOffset: CGFloat = 0
    @State private var highlightRevision = 0
    @State private var highlightTask: Task<Void, Never>?

    public init(
        source: Binding<String>,
        highlighter: CodeHighlighter = .plain,
        lineMarkers: [CodeLineMarker] = [],
        theme: CodeViewTheme = .default,
        showsLineNumbers: Bool = false,
        onLineNumberTap: ((Int) -> Void)? = nil
    ) {
        _source = source
        self.highlighter = highlighter
        self.lineMarkers = lineMarkers
        self.theme = theme
        self.showsLineNumbers = showsLineNumbers
        self.onLineNumberTap = onLineNumberTap
        _presentedText = State(initialValue: AttributedString(source.wrappedValue))
    }

    public var body: some View {
        HStack(spacing: 0) {
            if showsLineNumbers {
                CodeLineNumberGutter(
                    source: source,
                    markers: lineMarkers,
                    verticalScrollOffset: verticalScrollOffset,
                    onTap: onLineNumberTap
                )
                Divider()
            }

            textEditor
        }
    }

    private var textEditor: some View {
        TextEditor(text: $presentedText, selection: $selection)
        .font(CodeTypography.editorFont)
        .autocorrectionDisabled()
        .codeInputAutocapitalizationDisabled()
        .textInputFormattingControlVisibility(.hidden, for: .all)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, geometry.contentOffset.y + geometry.contentInsets.top)
        } action: { _, newOffset in
            verticalScrollOffset = newOffset
        }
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
            schedulePresentation(for: editedSource)
        }
        .onChange(of: lineMarkers) { _, _ in
            applyMarkerProjection(to: String(presentedText.characters))
        }
        .onDisappear {
            highlightTask?.cancel()
        }
    }

    private func synchronizeFromSource(_ newSource: String) {
        if String(presentedText.characters) != newSource {
            presentedText = AttributedString(newSource)
        }
        schedulePresentation(for: newSource)
    }

    /// Lexer-backed highlighters can take noticeable time on a large source
    /// file. Debounce edits, perform classification away from the main actor,
    /// and accept a result only when it still describes the current revision.
    private func schedulePresentation(for plainSource: String) {
        highlightRevision += 1
        let revision = highlightRevision
        highlightTask?.cancel()
        let highlighter = highlighter

        highlightTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }

            let spans = await Task.detached(priority: .userInitiated) {
                highlighter.highlights(in: plainSource)
            }.value
            guard !Task.isCancelled,
                  revision == highlightRevision,
                  String(presentedText.characters) == plainSource
            else { return }
            applyPresentation(spans, to: plainSource)
        }
    }

    private func applyPresentation(_ spans: [CodeHighlightSpan], to plainSource: String) {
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

/// A SwiftUI-only source gutter. `TextEditor` remains the sole owner of the
/// document and its scrolling; the gutter observes that scroll geometry and
/// draws only the visible physical line numbers in a Canvas. One spatial tap
/// is enough for thousands of lines, so a large source file does not create a
/// button view for every line.
private struct CodeLineNumberGutter: View {
    let source: String
    let markers: [CodeLineMarker]
    let verticalScrollOffset: CGFloat
    let onTap: ((Int) -> Void)?

    private let lineHeight = CodeTypography.lineHeight
    private let topInset = CodeTypography.topInset

    private var lineCount: Int { CodeLineLayout.lineCount(in: source) }

    private var width: CGFloat {
        CGFloat(max(3, String(lineCount).count)) * 8 + 20
    }

    var body: some View {
        Canvas { context, size in
            let visible = CodeLineLayout.visibleLines(
                lineCount: lineCount,
                height: size.height,
                contentOffset: verticalScrollOffset,
                lineHeight: lineHeight,
                topInset: topInset)
            let markerKinds = markerKindByLine

            for line in visible {
                let kind = markerKinds[line]
                let lineCenterY = topInset
                    + CGFloat(line - 1) * lineHeight
                    - verticalScrollOffset
                    + lineHeight / 2

                if kind == .breakpoint {
                    let highlight = CGRect(
                        x: 5,
                        y: lineCenterY - lineHeight / 2 + 1,
                        width: size.width - 10,
                        height: lineHeight - 2)
                    context.fill(
                        Path(roundedRect: highlight, cornerRadius: 4),
                        with: .color(.green.opacity(0.18)))
                }

                let color: Color = switch kind {
                case .breakpoint: .green
                case .execution: .yellow
                case .diagnostic: .orange
                case nil: .secondary
                }
                let weight: Font.Weight = kind == nil ? .regular : .semibold
                let number = Text(String(line))
                    .font(.system(
                        size: CodeTypography.pointSize,
                        weight: weight,
                        design: .monospaced))
                    .foregroundStyle(color)
                context.draw(
                    number,
                    at: CGPoint(
                        x: size.width - 8,
                        y: lineCenterY + CodeTypography.gutterBaselineCorrection
                    ),
                    anchor: .trailing
                )
            }
        }
        .frame(width: width)
        .background(.background.secondary)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { value in
            guard let onTap else { return }
            let line = CodeLineLayout.line(
                at: value.location.y,
                lineCount: lineCount,
                contentOffset: verticalScrollOffset,
                lineHeight: lineHeight,
                topInset: topInset)
            if let line { onTap(line) }
        })
        .accessibilityLabel("Source line numbers")
        .help(onTap == nil ? "Source line numbers" : "Click an executable line to toggle a breakpoint")
    }

    private var markerKindByLine: [Int: CodeLineMarkerKind] {
        var result: [Int: CodeLineMarkerKind] = [:]
        for marker in markers where marker.line > 0 && marker.line <= lineCount {
            if CodeLineLayout.priority(marker.kind) >= CodeLineLayout.priority(result[marker.line]) {
                result[marker.line] = marker.kind
            }
        }
        return result
    }
}

enum CodeLineLayout {
    static func lineCount(in source: String) -> Int {
        guard !source.isEmpty else { return 1 }
        return source.utf8.reduce(into: 1) { count, byte in
            if byte == 10 { count += 1 }
        }
    }

    static func line(
        at y: CGFloat,
        lineCount: Int,
        contentOffset: CGFloat,
        lineHeight: CGFloat,
        topInset: CGFloat
    ) -> Int? {
        let contentY = y + contentOffset - topInset
        guard contentY >= 0 else { return nil }
        let line = Int(contentY / lineHeight) + 1
        return (1...lineCount).contains(line) ? line : nil
    }

    static func visibleLines(
        lineCount: Int,
        height: CGFloat,
        contentOffset: CGFloat,
        lineHeight: CGFloat,
        topInset: CGFloat
    ) -> ClosedRange<Int> {
        let first = min(
            lineCount,
            max(1, Int(floor((contentOffset - topInset) / lineHeight)) + 1))
        let last = min(
            lineCount,
            max(first, Int(ceil((contentOffset + height - topInset) / lineHeight)) + 1))
        return first...last
    }

    static func priority(_ kind: CodeLineMarkerKind?) -> Int {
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
