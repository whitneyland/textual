#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  final class LiveTextLayoutCollection: TextLayoutCollection {
    private(set) lazy var layouts: [any TextLayout] = makeLayouts()

    private let base: Text.LayoutKey.Value
    private let attachments: [StandaloneAttachmentLayout]
    private let geometry: GeometryProxy

    init(base: Text.LayoutKey.Value, attachments: [StandaloneAttachmentBounds] = [], geometry: GeometryProxy) {
      self.base = base
      self.attachments = attachments.map { $0.resolve(in: geometry) }
        .sorted { $0.sourceRange.lowerBound < $1.sourceRange.lowerBound }
      self.geometry = geometry
    }

    func isEqual(to other: any TextLayoutCollection) -> Bool {
      guard let other = other as? LiveTextLayoutCollection else { return false }
      return base == other.base && attachments == other.attachments
    }

    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool {
      guard let other = other as? LiveTextLayoutCollection else { return true }
      // A change to frames alone keeps the order and positions of the selection elements.
      return base.map(\.layout) != other.base.map(\.layout)
        || attachments.map(\.sourceRange) != other.attachments.map(\.sourceRange)
    }

    func index(of layout: Text.Layout) -> Int? {
      layouts.firstIndex { textLayout in
        (textLayout as? LiveTextLayout)?.base == layout
      }
    }

    private func makeLayouts() -> [any TextLayout] {
      let textLayouts = base
        // We are only interested in text fragments
        .filter(\.layout.isTextFragment)
        .map { anchoredLayout in
          LiveTextLayout(
            anchoredLayout: anchoredLayout,
            geometry: geometry
          )
        }

      guard !attachments.isEmpty else { return textLayouts }

      var result: [any TextLayout] = []
      var remainingAttachments = attachments[...]
      for text in textLayouts {
        if let sourceStart = text.sourceMap?.sourceRange.lowerBound {
          while let attachment = remainingAttachments.first, attachment.sourceRange.lowerBound < sourceStart {
            result.append(attachment)
            remainingAttachments.removeFirst()
          }
        }
        result.append(text)
      }
      for attachment in remainingAttachments {
        result.append(attachment)
      }
      return result
    }
  }

  final class LiveTextLayout: TextLayout {
    var attributedString: NSAttributedString {
      joinedAttributedString.joined
    }

    let origin: CGPoint

    private(set) lazy var leadingLayoutOnlyLength: Int = {
      guard
        attributedString.length > 0,
        base.first?.contains(where: { $0[FirstLineIndentAttribute.self] != nil }) == true
      else { return 0 }

      return 1
    }()

    var sourceMap: TextSourceMap? {
      base.sourceMap
    }

    var smallCapsReplacements: [SmallCapsFallback.Replacement] {
      base.smallCapsReplacements
    }

    private(set) lazy var bounds: CGRect = makeBounds()
    private(set) lazy var lines: [any TextLine] = makeLines()

    let base: Text.Layout

    private lazy var contents = base.materializeContents()
    private lazy var joinedAttributedString = contents.attributedStrings.joined()

    convenience init(
      anchoredLayout: Text.LayoutKey.AnchoredLayout,
      geometry: GeometryProxy
    ) {
      self.init(
        base: anchoredLayout.layout,
        origin: geometry[anchoredLayout.origin]
      )
    }

    init(base: Text.Layout, origin: CGPoint) {
      self.base = base
      self.origin = origin
    }

    private func makeBounds() -> CGRect {
      base.map(\.typographicBounds.rect)
        .reduce(CGRect.null, CGRectUnion)
    }

    private func makeLines() -> [any TextLine] {
      guard contents.attributedStrings.count > 1 else {
        return base.filter { !$0.isFirstLineIndentOnly }.map {
          LiveTextLine(base: $0)
        }
      }

      // Get the offset mappings on the layout strings to maintain object identity
      let (_, characterOffsets) = contents.layoutAttributedStrings.joined()

      return zip(base, contents.lineFragments).compactMap { line, lineFragment in
        guard !line.isFirstLineIndentOnly,
          let offset = characterOffsets[.init(lineFragment.attributedString)]
        else {
          return nil
        }

        return LiveTextLine(base: line, offset: offset)
      }
    }
  }

  final class LiveTextLine: TextLine {
    var origin: CGPoint {
      base.origin
    }

    var typographicBounds: CGRect {
      base.typographicBounds.rect
    }

    private(set) lazy var runs: [any TextRun] = makeRuns()

    let base: Text.Layout.Line
    let offset: Int

    init(base: Text.Layout.Line, offset: Int = 0) {
      self.base = base
      self.offset = offset
    }

    private func makeRuns() -> [any TextRun] {
      if base.isEmpty {
        // Return a newline run for empty lines
        return [
          EmptyRun(
            typographicBounds: base.typographicBounds.rect,
            slice: .init(
              typographicBounds: base.typographicBounds.rect,
              characterRange: offset..<(offset + 1)
            )
          )
        ]
      } else {
        return base.filter { $0[FirstLineIndentAttribute.self] == nil }.map { run in
          LiveTextRun(base: run, offset: offset)
        }.sorted {
          ($0.slices.map(\.characterRange.lowerBound).min() ?? 0)
            < ($1.slices.map(\.characterRange.lowerBound).min() ?? 0)
        }
      }
    }
  }

  final class LiveTextRun: TextRun {
    var layoutDirection: LayoutDirection {
      base.layoutDirection
    }

    var typographicBounds: CGRect {
      base.typographicBounds.rect
    }

    var url: URL? {
      base.url
    }

    private(set) lazy var slices: [any TextRunSlice] = makeRunSlices()

    let base: Text.Layout.Run
    let offset: Int

    init(base: Text.Layout.Run, offset: Int) {
      self.base = base
      self.offset = offset
    }

    private func makeRunSlices() -> [any TextRunSlice] {
      zip(base, base.characterRanges).map { slice, characterRange in
        LiveTextRunSlice(
          base: slice,
          characterRange: characterRange.offset(by: offset)
        )
      }.sorted { $0.characterRange.lowerBound < $1.characterRange.lowerBound }
    }
  }

  extension Text.Layout.Line {
    fileprivate var isFirstLineIndentOnly: Bool {
      count == 1 && first?[FirstLineIndentAttribute.self] != nil
    }
  }

  struct EmptyRun: TextRun {
    let layoutDirection: LayoutDirection = .localeBased()
    let typographicBounds: CGRect
    let url: URL? = nil
    let slice: EmptyRunSlice

    var slices: [any TextRunSlice] {
      [slice]
    }
  }

  final class LiveTextRunSlice: TextRunSlice {
    var typographicBounds: CGRect {
      base.typographicBounds.rect
    }

    let characterRange: Range<Int>
    let base: Text.Layout.RunSlice

    init(base: Text.Layout.RunSlice, characterRange: Range<Int>) {
      self.base = base
      self.characterRange = characterRange
    }
  }

  struct EmptyRunSlice: TextRunSlice {
    let typographicBounds: CGRect
    let characterRange: Range<Int>
  }
#endif
