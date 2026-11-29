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
