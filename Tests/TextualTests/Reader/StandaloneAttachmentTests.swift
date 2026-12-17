#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI
  import Testing
  @testable import Textual

  @MainActor
  struct StandaloneAttachmentTests {
    @Test func detectsOnlyAnOptedInAttachmentAmongWhitespace() throws {
      var attachment = AttributedString("Wide map")
      attachment.textual.attachment = AnyAttachment(TestAttachment(description: "Wide map"))

      let isolated = AttributedString("  ") + attachment + AttributedString(" ")
      let standalone = try #require(isolated[isolated.startIndex..<isolated.endIndex].standaloneAttachment)
      #expect(standalone.content.utf16RangeInBase == 2..<10)

      var second = AttributedString("Small map")
      second.textual.attachment = AnyAttachment(TestAttachment(description: "Small map"))
      let mixed = attachment + AttributedString(" caption")
      let pair = attachment + second
      #expect(mixed[mixed.startIndex..<mixed.endIndex].standaloneAttachment == nil)
      #expect(pair[pair.startIndex..<pair.endIndex].standaloneAttachment == nil)

      let prose = AttributedString("Map caption")
      #expect(prose[prose.startIndex..<prose.endIndex].standaloneAttachment == nil)
    }

    @Test func contextMenuUsesThePressedSliceInAMixedRun() throws {
      let attachment = AnyAttachment(erasing: TestAttachment(description: "Map"))
      let attributedString = NSMutableAttributedString(string: "\u{FFFC}a\u{FFFC}")
      attributedString.addAttribute(.textual.attachment, value: attachment, range: NSRange(0..<1))
      attributedString.addAttribute(.textual.attachment, value: attachment, range: NSRange(2..<3))

      let bounds = CGRect(x: 0, y: 0, width: 90, height: 24)
      let slices = (0..<3).map { index in
        CodableTextRunSlice(
          typographicBounds: CGRect(x: CGFloat(index) * 30, y: 0, width: 30, height: 24),
          characterRange: index..<(index + 1)
        )
      }
      let run = CodableTextRun(
        isRightToLeft: false, typographicBounds: bounds, url: nil, _slices: slices
      )
      let line = CodableTextLine(origin: .zero, typographicBounds: bounds, _runs: [run])
      let layout = MultiSliceAttachmentLayout(
        attributedString: attributedString, origin: CGPoint(x: 10, y: 20), bounds: bounds,
        sourceMap: TextSourceMap(sourceStart: 50, runs: [(5, 1), (1, 1), (8, 1)]),
        lines: [line]
      )

      let first = try #require(layout.attachmentContextMenuTarget(at: CGPoint(x: 15, y: 12)))
      #expect(first.sourceRange == 50..<55)
      #expect(first.frame == CGRect(x: 10, y: 20, width: 30, height: 24))
      #expect(layout.attachmentContextMenuTarget(at: CGPoint(x: 45, y: 12)) == nil)
      let last = try #require(layout.attachmentContextMenuTarget(at: CGPoint(x: 75, y: 12)))
      #expect(last.sourceRange == 56..<64)
      #expect(last.frame == CGRect(x: 70, y: 20, width: 30, height: 24))
    }

    @Test func copyKeepsTheDescriptionAndLink() throws {
      let destination = try #require(URL(string: "https://example.com/map"))
      let layout = StandaloneAttachmentLayout(
        frame: CGRect(x: 12, y: 26, width: 140, height: 80),
        attachment: AnyAttachment(TestAttachment(description: "Wide map")),
        sourceRange: 39..<47,
        url: destination,
        presentationIntent: PresentationIntent(.paragraph, identity: 1),
        layoutDirection: .leftToRight
      )
      let formatter = Formatter(layout.attributedString)
      #expect(layout.sourceMap?.sourceRange(forLayoutRange: 0..<1) == 39..<47)
      #expect(layout.attributedString.string == "\u{FFFC}")
      #expect(formatter.plainText() == "Wide map")
      #expect(formatter.html() == #"<p><a href="https://example.com/map">Wide map</a></p>"#)
    }
  }

  private struct MultiSliceAttachmentLayout: TextLayout {
    let attributedString: NSAttributedString
    let origin: CGPoint
    let bounds: CGRect
    let sourceMap: TextSourceMap?
    let lines: [any TextLine]
  }

  private struct TestAttachment: Textual.Attachment {
    let description: String

    var body: some View { Color.blue }
    @MainActor var standaloneBody: AnyView? { AnyView(Color.blue.frame(width: 140, height: 80)) }

    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
      CGSize(width: 20, height: 10)
    }
  }
#endif

#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import UIKit

  @Suite(.closesRenderedWindows)
  @MainActor
  struct RenderedStandaloneAttachmentTests {
    @Test func standaloneAttachmentKeepsItsBoundsAndSourceOrder() async throws {
      var document = try Self.document("""
        Before.

        ![Wide map](https://example.com/map.png)

        After.
        """)
      let attachmentRun = try #require(document.runs.first { $0.textual.attachment != nil })
      let destination = try #require(URL(string: "https://example.com/map"))
      document[attachmentRun.range].link = destination
      let offset = 41
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document, sourceOffset: offset)
          .textual.textSelection(.enabled)
          .frame(width: 280, alignment: .leading)
      )

      let attachmentRange = (offset + 7)..<(offset + 15)
      let layout = try #require(collection.layouts.compactMap { $0 as? StandaloneAttachmentLayout }.first)
      #expect(collection.layouts.map { $0.sourceMap?.sourceRange } == [
        offset..<(offset + 7), attachmentRange, (offset + 15)..<(offset + 21)
      ])
      #expect(layout.frame.size == CGSize(width: 140, height: 80))
      #expect(collection.layouts[0].frame.maxY <= layout.frame.minY)
      #expect(layout.frame.maxY <= collection.layouts[2].frame.minY)

      let point = CGPoint(x: layout.frame.midX, y: layout.frame.midY)
      #expect(collection.sourceRange(at: point, excludingObjects: true) == attachmentRange)
      #expect(collection.url(for: point) == destination)
      let menuTarget = try #require(collection.attachmentContextMenuTarget(at: point))
      #expect(menuTarget.sourceRange == attachmentRange)
      #expect(menuTarget.frame == layout.frame)

      let selection = try #require(collection.characterRange(at: point))
      #expect(collection.sourceRange(for: selection) == attachmentRange)
      #expect(collection.firstRect(for: selection) == layout.frame)
      #expect(Formatter(collection.attributedText(in: selection)).plainText() == "Wide map")
    }

    @Test func nestedAndMixedAttachmentsStayInline() async throws {
      let document = try Self.document("""
        Before ![Inline map](https://example.com/inline.png) after.

        > ![Quoted map](https://example.com/quoted.png)

        - ![Listed map](https://example.com/list.png)
        """)
      let layouts = try await RenderedLayouts.capture(
        StructuredText(parsed: document).textual.textSelection(.enabled).frame(width: 280)
      )

      #expect(layouts.allSatisfy { !($0 is StandaloneAttachmentLayout) })
      let copied = layouts.map { Formatter($0.attributedString).plainText() }.joined()
      #expect(copied.contains("Inline map"))
      #expect(copied.contains("Quoted map"))
      #expect(copied.contains("Listed map"))
    }

    @Test func inlineContextMenuFindsOnlyThePressedAttachmentInATable() async throws {
      var document = try Self.document("""
        | Image | Description |
        | --- | --- |
        | ![Ordinary map](https://example.com/map.png) | Before ![Linked map](https://example.com/linked.png) after |
        """)
      let attachments = document.runs.compactMap { run -> Range<AttributedString.Index>? in
        run.textual.attachment == nil ? nil : run.range
      }
      #expect(attachments.count == 2)
      let linked = try #require(attachments.last)
      let sourceRanges = attachments.map { NSRange($0, in: document) }
      let destination = try #require(URL(string: "https://example.com/destination"))
      document[linked].link = destination
      let offset = 170
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document, sourceOffset: offset)
          .textual.overflowMode(.wrap)
          .textual.textSelection(.enabled)
          .frame(width: 350)
      )
      let model = TextSelectionModel(layoutCollection: collection)

      for (index, local) in sourceRanges.enumerated() {
        let source = (offset + local.location)..<(offset + local.location + local.length)
        let layout = try #require(collection.layouts.first { $0.sourceMap?.sourceRange.overlaps(source) == true })
        let layoutRange = try #require(layout.sourceMap?.layoutRange(forSourceRange: source))
        let run = try #require(layout.runs.first { $0.slices.contains { $0.characterRange == layoutRange } })
        let frame = run.typographicBounds.offsetBy(dx: layout.origin.x, dy: layout.origin.y)
        let point = CGPoint(x: frame.midX, y: frame.midY)

        model.setPageInteractionRange(nil)
        let target = try #require(model.attachmentContextMenuTarget(at: point))
        #expect(target.sourceRange == source)
        #expect(target.frame == frame)
        #expect(model.url(for: point) == (index == 0 ? nil : destination))
        model.setPageInteractionRange(source.lowerBound..<(source.upperBound - 1))
        #expect(model.attachmentContextMenuTarget(at: point) == nil)
      }
    }

    @MainActor @Observable final class DecorationOwner {
      var model = TextDecorationModel(coordinateSpace: .named("standalone-test"))
    }

    private struct DecoratedView: View {
      let document: AttributedString
      let owner: DecorationOwner

      var body: some View {
        StructuredText(parsed: document, sourceOffset: 41)
          .textual.textDecorations(owner.model)
          .frame(width: 280, alignment: .leading)
          .coordinateSpace(.named("standalone-test"))
      }
    }

    @Test func replacingDecorationModelTransfersStandaloneRegistrationAndFrames() async throws {
      let document = try Self.document("![Wide map](https://example.com/map.png)")
      let decoration = TextDecoration(id: "figure", range: 43..<45, style: .fill(.yellow), reportsFrames: true)
      let owner = DecorationOwner()
      let original = owner.model
      original.decorations = [decoration]
      let host = try await RenderedLayouts.host(DecoratedView(document: document, owner: owner))
      #expect(original.registeredFragmentCount == 1)
      #expect(original.frames[decoration.id]?.first?.size == CGSize(width: 140, height: 80))

      let replacement = TextDecorationModel(coordinateSpace: .named("standalone-test"))
      replacement.decorations = [decoration]
      owner.model = replacement
      try await RenderedLayouts.settle(host)

      #expect(original.registeredFragmentCount == 0)
      #expect(original.frames.isEmpty)
      #expect(replacement.registeredFragmentCount == 1)
      #expect(replacement.frames[decoration.id]?.first?.size == CGSize(width: 140, height: 80))
    }

    @Test func drawingTargetsKeepTextAndAttachmentFrames() async throws {
      let document = try Self.document("""
        Before.

        ![Wide map](https://example.com/map.png)
        """)
      let owner = DecorationOwner()
      owner.model = TextDecorationModel()
      let range = 41..<56
      let text = TextDecoration(id: "text", range: range, style: .fill(.yellow), reportsFrames: true, target: .text)
      let figure = TextDecoration(id: "figure", range: range, style: .fill(.yellow.opacity(0.16)),
                                  reportsFrames: true, target: .standaloneAttachment)
      owner.model.decorations = [text]

      let host = try await RenderedLayouts.host(DecoratedView(document: document, owner: owner))
      let attachmentSize = CGSize(width: 140, height: 80)
      let attachment = try #require(owner.model.frames[text.id]?.first { $0.size == attachmentSize })
      let center = host.view.convert(CGPoint(x: attachment.midX, y: attachment.midY), from: nil)
      let plainRed = try redComponent(at: center, in: host.view)

      owner.model.decorations = [text, figure]
      try await RenderedLayouts.settle(host)

      for id in [text.id, figure.id] {
        let frames = try #require(owner.model.frames[id])
        #expect(frames.count == 2)
        #expect(frames.contains { $0.size == attachmentSize })
      }
      #expect(owner.model.appliedNativeDecorations.map(\.id) == [text.id])

      let tintedRed = try redComponent(at: center, in: host.view)
      #expect(tintedRed > plainRed + 8)
      #expect(tintedRed < 180)
    }

    private func redComponent(at point: CGPoint, in view: UIView) throws -> Int {
      let size = CGSize(width: 1, height: 1)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
        context.cgContext.translateBy(x: 0.5 - point.x, y: 0.5 - point.y)
        view.layer.render(in: context.cgContext)
      }
      let source = try #require(image.cgImage)
      let bitmap = try #require(CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
      ))
      bitmap.draw(source, in: CGRect(origin: .zero, size: size))
      return Int(try #require(bitmap.data).load(as: UInt8.self))
    }

    @MainActor @Observable final class Offset {
      var height: CGFloat = 0
    }

    /// A block above the document whose height changes during layout.
    private enum Lead {
      case fixed(Offset)
      /// Grows by `step` in each layout pass until it reaches `height`.
      case growing(height: CGFloat, step: CGFloat)
    }

    private struct GrowingBlock: View {
      let height: CGFloat
      let step: CGFloat
      @State private var current: CGFloat = 0

      var body: some View {
        Color.clear
          .frame(height: current)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { measured in
            if measured < height { current = min(height, measured + step) }
          }
      }
    }

    private struct MovingView: View {
      let document: AttributedString
      let model: TextDecorationModel
      let lead: Lead

      var body: some View {
        VStack(alignment: .leading, spacing: 0) {
          switch lead {
          case .fixed(let offset): Color.clear.frame(height: offset.height)
          case .growing(let height, let step): GrowingBlock(height: height, step: step)
          }
          StructuredText(parsed: document, sourceOffset: 41)
            .textual.textDecorations(model)
            .frame(width: 280, alignment: .leading)
        }
        .coordinateSpace(.named("standalone-test"))
      }
    }

    private static let movingMarkdown = """
      # Heading

      ![Wide map](https://example.com/map.png)

      ---

      ```text
      first
      second
      ```

      | Name | Value |
      | --- | --- |
      | alpha | one |
      | omega | two |

      After.
      """

    private static let movingKinds: Set<TextViewportBreakUnit.Kind> = [
      .line, .attachment, .separator, .codeLine, .tableRow
    ]

    private func measuredUnits(_ lead: Lead) async throws -> (UIViewController, TextDecorationModel) {
      let model = TextDecorationModel(coordinateSpace: .named("standalone-test"))
      model.measuresPageBreaks = true
      let document = try Self.document(Self.movingMarkdown)
      let host = try await RenderedLayouts.host(MovingView(document: document, model: model, lead: lead))
      return (host, model)
    }

    /// Expects the same units, with each frame moved down by `dy` up to pixel alignment.
    private func expectUnits(_ actual: [TextViewportBreakUnit], match expected: [TextViewportBreakUnit],
                             movedBy dy: CGFloat) {
      #expect(actual.map(\.sourceRange) == expected.map(\.sourceRange))
      #expect(actual.map(\.kind) == expected.map(\.kind))
      for (expected, actual) in zip(expected, actual) {
        let label = "\(actual.kind) \(actual.sourceRange)"
        #expect(abs(actual.frame.height - expected.frame.height) <= 0.5, "\(label)")
        #expect(abs(actual.frame.minY - (expected.frame.minY + dy)) <= 0.5, "\(label)")
      }
    }

    @Test func breakUnitsFollowAMoveWithoutAResize() async throws {
      let offset = Offset()
      let (host, model) = try await measuredUnits(.fixed(offset))
      let sourceRange = 0..<400
      let before = model.breakUnits(in: sourceRange)
      #expect(Set(before.map(\.kind)) == Self.movingKinds)

      offset.height = 139
      try await RenderedLayouts.settle(host)
      expectUnits(model.breakUnits(in: sourceRange), match: before, movedBy: 139)
    }

    @Test func breakUnitsMatchAStaticLayoutAfterABlockGrowsDuringLayout() async throws {
      let offset = Offset()
      offset.height = 139
      let (_, reference) = try await measuredUnits(.fixed(offset))
      // The block above the heading grows in three layout passes.
      let (_, model) = try await measuredUnits(.growing(height: 139, step: 47))

      let sourceRange = 0..<400
      let expected = reference.breakUnits(in: sourceRange)
      #expect(Set(expected.map(\.kind)) == Self.movingKinds)
      expectUnits(model.breakUnits(in: sourceRange), match: expected, movedBy: 0)
    }

    private static func document(_ markdown: String) throws -> AttributedString {
      var document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
      let parsed = document
      for run in parsed.runs where run.imageURL != nil {
        let description = String(parsed[run.range].characters)
        document[run.range].imageURL = nil
        document[run.range].textual.attachment = AnyAttachment(TestAttachment(description: description))
      }
      return document
    }
  }
#endif
