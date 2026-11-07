#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import Testing
  import UIKit
  @testable import Textual

  @Suite(.closesRenderedWindows)
  @MainActor
  struct ReaderGeometryTests {
    static let longWord = "pneumonoultramicroscopicsilicovolcanoconiosis"

    @Test func imageObjectsKeepSourceMappingWithoutOrdinaryTextTaps() async throws {
      let data = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
      let decoded = Textual.Image(data: data)
      let image = try #require(decoded)
      let attachments: [(AnyAttachment, Bool)] = [
        (AnyAttachment(erasing: ImageAttachment(image: image, text: "Mapped")), true),
        (AnyAttachment(erasing: MathAttachment(latex: "x", style: .inline)), false)
      ]
      for (attachment, object) in attachments {
        var content = AttributedString("Mapped")
        content.textual.attachment = attachment
        let collection = try await RenderedLayouts.captureCollection(
          StructuredText(parsed: content).textual.textSelection(.enabled).font(.body).frame(width: 300)
        )
        let layout = try #require(collection.layouts.first)
        let mapped = try #require(layout.sourceMap?.layoutRange(forSourceRange: 0..<6))
        let rect = try #require(layout.decorationRects(for: mapped).first)
        let point = CGPoint(x: rect.midX+layout.origin.x, y: rect.midY+layout.origin.y)
        #expect(collection.sourceRange(at: point) == 0..<6)
        #expect((collection.sourceRange(at: point, excludingObjects: true) == nil) == object)
      }
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func everyWrappedFragmentHitsInsideTheSameWord(size: DynamicTypeSize) async throws {
      let document = try AttributedStringMarkdownParser.markdown().attributedString(
        for: "pneumonoultra**microscopic**silicovolcanoconiosis"
      )
      #expect(String(document.characters) == Self.longWord)
      let expected = 0..<Self.longWord.utf16.count
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document)
          .textual.textSelection(.enabled)
          .font(.body)
          .dynamicTypeSize(size)
          .frame(width: 160, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rects = layout.decorationRects(for: range)
      #expect(Set(rects.map { Int($0.minY.rounded()) }).count >= 2)
      for rect in rects {
        #expect(rect.width > 0 && rect.height > 0)
        let point = CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
        let tapped = try #require(collection.sourceRange(at: point))
        #expect(tapped.lowerBound >= expected.lowerBound && tapped.upperBound <= expected.upperBound)
      }
    }

    @Test(arguments: ["🧑🏽‍🚀", "cafe\u{301}", "東京", "مرحبا"])
    func unicodeTargetsKeepTheirSourceRange(target: String) async throws {
      let text = "Before \(target) after."
      let document = AttributedString(text)
      let ns = (text as NSString).range(of: target)
      let expected = ns.location..<ns.upperBound
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document).textual.textSelection(.enabled)
          .font(.body).frame(width: 300, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rects = layout.decorationRects(for: range)
      #expect(!rects.isEmpty)
      for rect in rects {
        let point = CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
        let tapped = try #require(collection.sourceRange(at: point))
        #expect(tapped.overlaps(expected))
        let boundaries = Set(text.indices.map { $0.utf16Offset(in: text) } + [text.utf16.count])
        #expect(boundaries.contains(tapped.lowerBound) && boundaries.contains(tapped.upperBound))
        #expect(tapped.lowerBound >= expected.lowerBound && tapped.upperBound <= expected.upperBound)
      }
    }

    @Test(arguments: [0.2, 0.5, 0.8])
    func emojiWordSelectionKeepsTheTouchedCluster(fraction: Double) async throws {
      let document = AttributedString("Before 🧑🏽‍🚀, after.")
      let expected = 7..<14
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document).textual.textSelection(.enabled)
          .font(.body).frame(width: 300, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rect = try #require(layout.decorationRects(for: range).first)
      let point = CGPoint(x: rect.minX + rect.width * fraction + layout.origin.x, y: rect.midY + layout.origin.y)
      let model = TextSelectionModel(layoutCollection: collection)
      let view = UITextInteractionView(model: model, exclusionRects: [], openURL: OpenURLAction { _ in .handled })
      let interaction = UITextInteraction(for: .nonEditable)
      #expect(view.interactionShouldBegin(interaction, at: point))
      let position = try #require(view.closestPosition(to: point))
      let selected = try #require(view.rangeEnclosingPosition(position, with: .word, inDirection: .storage(.forward)) as? TextRangeBox)
      #expect(model.sourceRange(for: selected.wrappedValue) == expected)
      view.interactionDidEnd(interaction)
      let commaRange = try #require(layout.sourceMap?.layoutRange(forSourceRange: 14..<15))
      let comma = try #require(layout.decorationRects(for: commaRange).first)
      let commaPoint = CGPoint(x: comma.midX + layout.origin.x, y: comma.midY + layout.origin.y)
      #expect(view.interactionShouldBegin(interaction, at: commaPoint))
      let commaPosition = try #require(view.closestPosition(to: commaPoint))
      if let selected = view.rangeEnclosingPosition(commaPosition, with: .word, inDirection: .storage(.forward)) as? TextRangeBox {
        let source = try #require(model.sourceRange(for: selected.wrappedValue))
        #expect(source.lowerBound >= 14)
      }
      view.interactionDidEnd(interaction)
    }

    @Test(arguments: [0.2, 0.5, 0.8], [false, true])
    func arabicWordSelectionKeepsItsLogicalRange(fraction: Double, styled: Bool) async throws {
      let document = try AttributedStringMarkdownParser.markdown().attributedString(
        for: styled ? "Before مر**حب**ا after." : "Before مرحبا after."
      )
      let expected = 7..<12
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document).textual.textSelection(.enabled)
          .font(.body).frame(width: 300, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rect = layout.decorationRects(for: range).reduce(CGRect.null, CGRectUnion)
      let point = CGPoint(x: rect.minX + rect.width * fraction + layout.origin.x, y: rect.midY + layout.origin.y)
      let model = TextSelectionModel(layoutCollection: collection)
      let view = UITextInteractionView(model: model, exclusionRects: [], openURL: OpenURLAction { _ in .handled })
      let interaction = UITextInteraction(for: .nonEditable)
      #expect(view.interactionShouldBegin(interaction, at: point))
      let position = try #require(view.closestPosition(to: point))
      let selected = try #require(view.rangeEnclosingPosition(position, with: .word, inDirection: .storage(.forward)) as? TextRangeBox)
      #expect(model.sourceRange(for: selected.wrappedValue) == expected)
      #expect(model.text(in: selected.wrappedValue) == "مرحبا")
      let selection = model.selectionRects(for: selected.wrappedValue)
      #expect(selection.contains { $0.rect.width > 1 })
      let selectedBounds = selection.map(\.rect).reduce(CGRect.null, CGRectUnion)
      #expect(abs(selectedBounds.minX - rect.minX - layout.origin.x) < 1)
      #expect(abs(selectedBounds.width - rect.width) < 1)
      view.interactionDidEnd(interaction)
    }
  }
#endif
