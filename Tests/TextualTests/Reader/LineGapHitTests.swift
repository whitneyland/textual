#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI
  import Testing

  @testable import Textual

  struct LineGapHitTests {
    @Test(arguments: [3.0, 5.0, 8.0])
    func aGapResolvesToTheCloserLineAndTheMidpointResolvesToTheUpperLine(spacing: Double) {
      let upper = Self.makeLine(x: 20, y: 0, width: 40, range: 0..<1)
      let lower = Self.makeLine(x: 10, y: upper.typographicBounds.maxY + spacing, width: 40, range: 1..<2)
      let layout = MappedLayout("AB", lines: [upper, lower])
      let collection = LayoutCollection(layouts: [layout])
      let gapTop = upper.typographicBounds.maxY

      for (fraction, expected) in [(0.0, 20..<21), (0.25, 20..<21), (0.5, 20..<21), (0.75, 21..<22)] {
        let local = CGPoint(x: 35, y: gapTop + spacing * fraction)
        let global = layout.globalPoint(local)
        #expect(layout.sourceRange(at: local) == nil)
        #expect(collection.sourceRange(at: global) == nil)
        #expect(layout.sourceRange(at: local, includingLineGaps: true) == expected)
        #expect(collection.sourceRange(at: global, includingLineGaps: true) == expected)
      }

      for x in [15.0, 55.0] {
        let local = CGPoint(x: x, y: gapTop + spacing / 2)
        #expect(layout.sourceRange(at: local, includingLineGaps: true) == nil)
        #expect(collection.sourceRange(at: layout.globalPoint(local), includingLineGaps: true) == nil)
      }
    }

    @Test func aGapResolvesAcrossInternalSpacesAndExcludesTrailingSpaces() {
      let upper = Self.makeLine(x: 20, y: 0, width: 50, range: 0..<5)
      let lower = Self.makeLine(x: 10, y: 28, width: 70, range: 5..<6)
      let layout = MappedLayout("A  B C", lines: [upper, lower])

      #expect(layout.sourceRange(at: CGPoint(x: 31, y: 10), includingLineGaps: true) == 21..<22)
      #expect(layout.sourceRange(at: CGPoint(x: 31, y: 22), includingLineGaps: true) == 20..<21)
      #expect(layout.sourceRange(at: CGPoint(x: 49, y: 22), includingLineGaps: true) == 23..<24)
      #expect(layout.sourceRange(at: CGPoint(x: 65, y: 22), includingLineGaps: true) == nil)
    }

    @Test func aGapBetweenParagraphsDoesNotResolveToEitherParagraph() {
      let line = Self.makeLine(x: 20, y: 0, width: 40, range: 0..<1)
      let upper = MappedLayout("A", lines: [line])
      let lower = MappedLayout(
        "B",
        lines: [line],
        origin: CGPoint(x: upper.origin.x, y: upper.frame.maxY + 8)
      )
      let collection = LayoutCollection(layouts: [upper, lower])
      let point = CGPoint(x: upper.frame.midX, y: upper.frame.maxY + 4)
      #expect(collection.sourceRange(at: point, includingLineGaps: true) == nil)
    }

    @Test func aGapBesideALinkDoesNotActivateTheLink() throws {
      let url = try #require(URL(string: "https://example.com"))
      let link = Self.makeLine(x: 20, y: 0, width: 40, range: 0..<1, url: url)
      let lower = Self.makeLine(x: 20, y: link.typographicBounds.maxY + 8, width: 40, range: 1..<2)
      let layout = MappedLayout("AB", lines: [link, lower])
      let collection = LayoutCollection(layouts: [layout])
      let linkPoint = layout.globalPoint(CGPoint(x: 35, y: link.typographicBounds.midY))
      let gapPoint = layout.globalPoint(CGPoint(x: 35, y: link.typographicBounds.maxY + 2))

      #expect(collection.url(for: linkPoint) == url)
      #expect(collection.url(for: gapPoint) == nil)
      #expect(collection.sourceRange(at: gapPoint, includingLineGaps: true) == 20..<21)
    }

    @Test func excludingObjectsRejectsAnInlineImageAndTheGapAboveIt() throws {
      let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
      let decoded = Textual.Image(data: data)
      let image = try #require(decoded)
      let attachment = AnyAttachment(erasing: ImageAttachment(image: image, text: "Image"))
      let text = NSMutableAttributedString(string: "A\u{FFFC}")
      text.addAttribute(.textual.attachment, value: attachment, range: NSRange(1..<2))
      let upper = Self.makeLine(x: 20, y: 0, width: 40, range: 0..<1)
      let lower = Self.makeLine(x: 20, y: 28, width: 40, range: 1..<2)
      let layout = MappedLayout(text, lines: [upper, lower])
      let imagePoint = CGPoint(x: 35, y: lower.typographicBounds.midY)
      let gapPoint = CGPoint(x: 35, y: lower.typographicBounds.minY - 2)

      #expect(layout.sourceRange(at: imagePoint) == 21..<22)
      #expect(layout.sourceRange(at: imagePoint, excludingObjects: true, includingLineGaps: true) == nil)
      #expect(layout.sourceRange(at: gapPoint, excludingObjects: true, includingLineGaps: true) == nil)
      #expect(layout.objectAttachmentSourceRange(at: imagePoint) == 21..<22)
      #expect(LayoutCollection(layouts: [layout]).objectAttachmentSourceRange(at: layout.globalPoint(imagePoint)) == 21..<22)
      #expect(layout.objectAttachmentSourceRange(at: gapPoint) == nil)
      #expect(layout.objectAttachmentSourceRange(at: CGPoint(x: 35, y: upper.typographicBounds.midY)) == nil)
    }

    @Test func aLinkedInlineImageIsNotAnAttachmentTap() throws {
      let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
      let decoded = Textual.Image(data: data)
      let image = try #require(decoded)
      let attachment = AnyAttachment(erasing: ImageAttachment(image: image, text: "Image"))
      let text = NSMutableAttributedString(string: "\u{FFFC}")
      text.addAttribute(.textual.attachment, value: attachment, range: NSRange(0..<1))
      let url = try #require(URL(string: "https://example.com"))
      let line = Self.makeLine(x: 20, y: 0, width: 40, range: 0..<1, url: url)
      let layout = MappedLayout(text, lines: [line])
      #expect(layout.objectAttachmentSourceRange(at: CGPoint(x: 35, y: 10)) == nil)
    }

    private static func makeLine(
      x: CGFloat, y: CGFloat, width: CGFloat, range: Range<Int>, url: URL? = nil
    ) -> CodableTextLine {
      let rect = CGRect(x: x, y: y, width: width, height: 20)
      let sliceWidth = width / CGFloat(range.count)
      let slices = range.enumerated().map { index, character in
        CodableTextRunSlice(
          typographicBounds: CGRect(
            x: x + CGFloat(index) * sliceWidth, y: y, width: sliceWidth, height: rect.height
          ),
          characterRange: character..<(character + 1)
        )
      }
      let run = CodableTextRun(isRightToLeft: false, typographicBounds: rect, url: url, _slices: slices)
      return CodableTextLine(origin: rect.origin, typographicBounds: rect, _runs: [run])
    }

    private struct MappedLayout: TextLayout {
      let attributedString: NSAttributedString
      let origin: CGPoint
      let lines: [any TextLine]
      let sourceMap: TextSourceMap?

      var bounds: CGRect {
        lines.map(\.typographicBounds).reduce(.null, CGRectUnion)
      }

      init(_ text: String, lines: [any TextLine], origin: CGPoint = CGPoint(x: 37, y: 41)) {
        self.init(NSAttributedString(string: text), lines: lines, origin: origin)
      }

      init(_ text: NSAttributedString, lines: [any TextLine], origin: CGPoint = CGPoint(x: 37, y: 41)) {
        attributedString = text
        self.origin = origin
        self.lines = lines
        sourceMap = TextSourceMap(sourceStart: 20, runs: [(text.length, text.length)])
      }

      func globalPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + origin.x, y: point.y + origin.y)
      }
    }

    private struct LayoutCollection: TextLayoutCollection {
      let layouts: [any TextLayout]

      func isEqual(to other: any TextLayoutCollection) -> Bool { false }
      func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool { false }
      func index(of layout: Text.Layout) -> Int? { nil }
    }
  }
#endif
