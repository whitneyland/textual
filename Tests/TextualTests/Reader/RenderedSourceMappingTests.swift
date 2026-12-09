#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import Testing
  import UIKit

  @testable import Textual

  // Renders parsed content through the production `StructuredText` path, then checks the source
  // maps against the resolved `Text.Layout` values.

  @Suite(.closesRenderedWindows)
  @MainActor
  struct RenderedSourceMappingTests {
    static let markdown = """
      # Heading one

      Plain **bold** and *italic* with a [link](https://example.com) and repeated word, \
      repeated word.

      Emoji 👍🏽 and café with combining cafe\u{301} plus مرحبا بالعالم mixed.

      Inline math $x^2$ then after math.

      ```swift
      let value = repeated
      ```

      | Name | Value |
      | --- | --- |
      | alpha | beta |
      """

    struct Target: CustomTestStringConvertible, Sendable {
      let word: String
      let occurrence: Int

      var testDescription: String { "\(word) #\(occurrence)" }
    }

    nonisolated static let targets: [Target] = [
      .init(word: "Heading", occurrence: 1),
      .init(word: "bold", occurrence: 1),
      .init(word: "repeated", occurrence: 2),
      .init(word: "👍🏽", occurrence: 1),
      .init(word: "cafe\u{301}", occurrence: 1),
      .init(word: "بالعالم", occurrence: 1),
      .init(word: "after", occurrence: 1),
      .init(word: "value", occurrence: 1),
      .init(word: "beta", occurrence: 1),
    ]

    static func document() throws -> AttributedString {
      try AttributedStringMarkdownParser.markdown(syntaxExtensions: [.math])
        .attributedString(for: markdown)
    }

    @Test(arguments: [false, true])
    func layoutStringsMatchSourceThroughTheMap(sectioned: Bool) async throws {
      let document = try Self.document()
      let source = NSString(string: String(document.characters[...]))
      let layouts = try await RenderedLayouts.capture(Self.view(document, sectioned: sectioned))

      #expect(!layouts.isEmpty)

      for layout in layouts {
        let map = try #require(layout.sourceMap, "Every StructuredText fragment has a source map")
        let layoutString = layout.attributedString.string as NSString

        #expect(
          map.layoutLength == layoutString.length,
          "Layout length differs for source \(map.sourceRange)"
        )

        for segment in map.segments where segment.isIdentity {
          let expected = source.substring(with: NSRange(segment.source))
          let actual = layoutString.substring(with: NSRange(segment.layout))
          #expect(actual == expected, "Segment \(segment.source) maps to different characters")
        }
      }
    }

    @Test(arguments: [false, true], targets)
    func highlightAndTapKnownWord(sectioned: Bool, target: Target) async throws {
      let document = try Self.document()
      let source = NSString(string: String(document.characters[...]))
      let wordRange = try #require(source.range(of: target.word, occurrence: target.occurrence))
      let collection = try await RenderedLayouts.captureCollection(
        Self.view(document, sectioned: sectioned)
      )

      let layout = try #require(
        collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: wordRange) != nil },
        "No fragment contains \(target.word)"
      )
      let layoutRange = try #require(layout.sourceMap?.layoutRange(forSourceRange: wordRange))
      let rects = layout.decorationRects(for: layoutRange)

      #expect(!rects.isEmpty, "No highlight rectangles for \(target.word)")

      let rect = try #require(rects.first)
      let point = CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
      let tapped = try #require(collection.sourceRange(at: point), "Tap is not on text")

      #expect(tapped.overlaps(wordRange), "Tap on \(target.word) resolved to \(tapped)")
    }

    @Test func attachmentPlaceholderMapsToItsSource() async throws {
      // Inline math parses to one U+FFFC character with an attachment, and renders as one
      // placeholder character.
      let document = try Self.document()
      let source = NSString(string: String(document.characters[...]))
      let attachmentLocation = source.range(of: "\u{FFFC}").location
      try #require(attachmentLocation != NSNotFound)
      let attachmentRange = attachmentLocation..<(attachmentLocation + 1)

      let layouts = try await RenderedLayouts.capture(Self.view(document, sectioned: false))
      let layout = try #require(
        layouts.first { $0.sourceMap?.layoutRange(forSourceRange: attachmentRange) != nil }
      )
      let layoutRange = try #require(layout.sourceMap?.layoutRange(forSourceRange: attachmentRange))
      let layoutString = layout.attributedString.string as NSString

      #expect(layoutRange.count == 1)
      #expect(layoutString.substring(with: NSRange(layoutRange)) == "\u{FFFC}")
      #expect(!layout.decorationRects(for: layoutRange).isEmpty)
    }

    @Test func syntheticSmallCapsMapExpandedGlyphsAndCopyOriginalText() async throws {
      guard #available(iOS 26, *) else { return }
      var source = AttributedString("Straße und Café")
      source.presentationIntent = .init(.paragraph, identity: 1)
      source.textual.inlineTypography = .init(smallCaps: .lowercase)
      source.languageIdentifier = "de"
      let collection = try await RenderedLayouts.captureCollection(
        Self.view(source, sectioned: false).font(.custom("Georgia", fixedSize: 20))
      )
      let layout = try #require(collection.layouts.first)
      let map = try #require(layout.sourceMap)
      let selection = TextRange(from: collection.startPosition, to: collection.endPosition)

      #expect(layout.attributedString.string == "STRASSE UND CAFÉ")
      #expect(map.layoutRange(forSourceRange: 4..<5) == 4..<6)
      #expect(map.sourceRange(forLayoutRange: 5..<6) == 4..<5)
      #expect(!layout.decorationRects(for: 4..<6).isEmpty)
      let copy = collection.attributedText(in: selection, restoringSource: true)
      #expect(Formatter(copy).plainText() == "Straße und Café")
      let partial = layout.attributedString.substring(in: 5..<6, restoring: layout.smallCapsReplacements)
      #expect(partial.string == "ß")
    }

    @Test func uppercaseTextMapsExpandedGlyphsAndCopiesOriginalText() async throws {
      var source = AttributedString("Chapter 1. Straße und Café")
      source.presentationIntent = .init(.paragraph, identity: 1)
      source.textual.inlineTypography = .init(uppercase: true)
      source.languageIdentifier = "de"
      let collection = try await RenderedLayouts.captureCollection(
        Self.view(source, sectioned: false).font(.custom("Georgia", fixedSize: 20))
      )
      let layout = try #require(collection.layouts.first)
      let map = try #require(layout.sourceMap)
      let selection = TextRange(from: collection.startPosition, to: collection.endPosition)

      // The page shows uppercase. The source, and the text that Copy gives, keep their characters.
      #expect(layout.attributedString.string == "CHAPTER 1. STRASSE UND CAFÉ")
      #expect(map.layoutRange(forSourceRange: 15..<16) == 15..<17)
      #expect(map.sourceRange(forLayoutRange: 16..<17) == 15..<16)
      #expect(map.layoutRange(forSourceRange: 17..<20) == 18..<21)
      #expect(!layout.decorationRects(for: 15..<17).isEmpty)
      let copy = collection.attributedText(in: selection, restoringSource: true)
      #expect(Formatter(copy).plainText() == "Chapter 1. Straße und Café")
    }

    @Test func descriptionDepthIndentsContainerOnceAndDoesNotRestoreHiddenMarker() async throws {
      let list = PresentationIntent(.unorderedList, identity: 2)
      let item = PresentationIntent(.listItem(ordinal: 1), identity: 3, parent: list)
      var term = AttributedString("Term")
      term.presentationIntent = .init(.paragraph, identity: 1)
      term.textual.descriptionListRole = .term
      var value = AttributedString("Value")
      value.presentationIntent = .init(.paragraph, identity: 4)
      value.textual.descriptionListRole = .value
      value.textual.descriptionListDepth = 1
      var nested = AttributedString("Nested list item")
      nested.presentationIntent = .init(.paragraph, identity: 5, parent: item)
      nested.textual.descriptionListBlockDepths = [2: 1]
      nested.textual.descriptionListDepth = 1
      nested.textual.hiddenListMarkerIdentities = [3]

      let collection = try await RenderedLayouts.captureCollection(
        Self.view(term + value + nested, sectioned: false).font(.system(size: 20))
      )
      let termLayout = try #require(collection.layouts.first { $0.attributedString.string == "Term" })
      let valueLayout = try #require(collection.layouts.first { $0.attributedString.string == "Value" })
      let nestedLayout = try #require(collection.layouts.first { $0.attributedString.string == "Nested list item" })
      var baseline = nested
      baseline.textual.descriptionListBlockDepths = nil
      baseline.textual.descriptionListDepth = nil
      let baselineLayouts = try await RenderedLayouts.capture(
        Self.view(baseline, sectioned: false).font(.system(size: 20))
      )
      let baselineLayout = try #require(baselineLayouts.first { $0.attributedString.string == "Nested list item" })
      #expect(abs(valueLayout.frame.minX - termLayout.frame.minX - 20) < 2)
      #expect(abs(nestedLayout.frame.minX - baselineLayout.frame.minX - 20) < 2)

      let selection = TextRange(from: collection.startPosition, to: collection.endPosition)
      let copy = collection.attributedText(in: selection, restoringSource: true)
      #expect(Formatter(copy).plainText() == "Term\n\nValue\n\n  Nested list item")
      #expect(Formatter(copy).html().contains(#"<li style="list-style-type:none">Nested list item</li>"#))
    }

    @Test func textLayoutInternalsAreReadable() async throws {
      // Textual reads `NSTextLineFragment` and `CTRun` through `Mirror` reflection. When this
      // test fails on a new OS, selection, highlight, and tap geometry do not work.
      let document = try Self.document()
      let layouts = try await RenderedLayouts.capture(Self.view(document, sectioned: false))

      for layout in layouts {
        let base = try #require((layout as? LiveTextLayout)?.base)
        for line in base {
          #expect(
            line.lineFragment != nil,
            "Mirror lookup of NSTextLineFragment failed. Check Layout+Internals.swift."
          )
          for run in line {
            #expect(run.ctRun != nil, "Mirror lookup of CTRun failed. Check Layout+Internals.swift.")
          }
        }
      }
    }

    @Test func decorationModelReportsFramesAndUpdatesOneFragment() async throws {
      let document = try Self.document()
      let source = NSString(string: String(document.characters[...]))
      let first = source.range(of: "repeated", occurrence: 1)!
      let second = source.range(of: "repeated", occurrence: 2)!
      let code = source.range(of: "value", occurrence: 1)!
      let model = TextDecorationModel(coordinateSpace: .named("document"))

      model.decorations = [
        .init(id: "word", range: first, style: .fill(.yellow), reportsFrames: true),
        // Code blocks scroll by default and have their own selection layouts. Decorations still
        // draw, because each fragment draws its own.
        .init(id: "code", range: code, style: .fill(.yellow), reportsFrames: true),
      ]

      let host = try await RenderedLayouts.host(
        Self.view(document, sectioned: true, overflowMode: .scroll)
          .textual.textDecorations(model)
          .coordinateSpace(.named("document"))
      )
      defer { _ = host }

      #expect(model.registeredFragmentCount > 1)
      let frames = try #require(model.frames["word"])
      #expect(!frames.isEmpty)
      #expect(!(model.frames["code"] ?? []).isEmpty)

      model.decorations = [
        .init(id: "word", range: second, style: .fill(.yellow), reportsFrames: true),
        .init(id: "code", range: code, style: .fill(.yellow), reportsFrames: true),
      ]
      #expect(model.lastUpdatedFragmentCount == 1)

      try await RenderedLayouts.settle(host)
      let movedFrames = try #require(model.frames["word"])
      #expect(movedFrames != frames)
    }

    @Test func viewportLineResolvesItsSourceOffsetAtTheNewWidth() async throws {
      let markdown = (0..<100).map { "word\($0)" }.joined(separator: " ")
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
      let sourceOffset = 400
      let target = try #require((markdown as NSString).range(of: "word40", occurrence: 1))
      let model = TextDecorationModel(coordinateSpace: .named("document"))
      func reader(width: CGFloat) -> some View {
        StructuredText(parsed: document, sourceOffset: sourceOffset)
          .font(.system(size: 16))
          .textual.textDecorations(model)
          .frame(width: width, alignment: .leading)
          .padding(.top, 60)
          .padding(.leading, 24)
          .coordinateSpace(.named("document"))
          .fixedSize(horizontal: false, vertical: true)
      }

      let host = try await RenderedLayouts.host(reader(width: 150))
      let narrow = try #require(model.line(at: sourceOffset + target.lowerBound))
      let viewport = CGRect(x: 0, y: narrow.frame.midY, width: 175, height: 1)
      let anchor = try #require(model.firstVisibleLine(in: viewport))
      #expect(anchor == narrow)
      let first = try #require(model.line(at: sourceOffset))
      #expect(first.frame.midY >= 60)
      // The host centers the view at a half point. The screen moves the text to its pixel grid.
      #expect(anchor.frame.minX >= 24 - 0.5)

      host.rootView = AnyView(reader(width: 300))
      try await RenderedLayouts.settle(host)
      let reflowed = try #require(model.line(at: anchor.sourceOffset))
      #expect(reflowed.frame.minY < anchor.frame.minY)
      #expect(reflowed.sourceOffset <= anchor.sourceOffset)
      #expect(model.firstVisibleLine(in: CGRect(x: 0, y: 0, width: 175, height: 60)) == nil)
    }

    @MainActor final class SizeHistory {
      var values: [CGSize] = []
    }

    @Test func parsedParagraphHasItsFullHeightOnFirstLayout() async throws {
      let markdown = (0..<200).map { "word\($0)" }.joined(separator: " ")
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
      let sizes = SizeHistory()
      let host = try await RenderedLayouts.host(
        StructuredText(parsed: document)
          .font(.body)
          .frame(width: 375, alignment: .leading)
          .onGeometryChange(for: CGSize.self, of: { $0.size }) { sizes.values.append($0) }
      )
      defer { _ = host }
      let first = try #require(sizes.values.first)
      let final = try #require(sizes.values.last)
      #expect(final.height > 200)
      #expect(
        abs(first.height - final.height) < 1,
        "A lazy scroll target must not start with placeholder height: \(sizes.values)"
      )
    }

    @Test(arguments: [false, true])
    func indentUsesVisibleTextOffsetsInUITextInput(hasSource: Bool) async throws {
      let firstText = "Alpha beta"
      var first = AttributedString(firstText)
      first.textual.paragraphLayout = .init(firstLineIndent: 24)
      var second = AttributedString("Gamma 👍🏽")
      second.textual.paragraphLayout = .init(firstLineIndent: 24)
      let collection = try await RenderedLayouts.captureCollection(
        VStack(alignment: .leading) {
          TextFragment(first, source: hasSource ? TextFragmentSource(first[first.startIndex..<first.endIndex]) : nil)
          TextFragment(second, source: hasSource ? TextFragmentSource(second[second.startIndex..<second.endIndex]) : nil)
            .environment(\.textualSourceOffset, firstText.utf16.count)
        }
        .coordinateSpace(.textContainer)
      )
      let model = TextSelectionModel(layoutCollection: collection)
      let input = UITextInteractionView(
        model: model, exclusionRects: [],
        openURL: OpenURLAction { _ in .handled }
      )
      let start = input.beginningOfDocument
      let end = input.endOfDocument
      let allText = firstText + "Gamma 👍🏽"
      let whole = try #require(input.textRange(from: start, to: end))
      #expect(input.offset(from: start, to: end) == allText.utf16.count)
      #expect(input.text(in: whole) == allText)

      let firstLetterEnd = try #require(input.position(from: start, offset: 1))
      let firstLetter = try #require(input.textRange(from: start, to: firstLetterEnd))
      #expect(input.text(in: firstLetter) == "A")

      let firstWord = try #require(input.tokenizer.rangeEnclosingPosition(
        firstLetterEnd, with: .word, inDirection: .storage(.forward)
      ))
      #expect(input.text(in: firstWord) == "Alpha")

      let nextWordEnd = try #require(input.position(from: start, offset: "Alpha betaGamma".utf16.count))
      let nextWord = try #require(input.tokenizer.rangeEnclosingPosition(
        nextWordEnd, with: .word, inDirection: .storage(.backward)
      ))
      #expect(input.text(in: nextWord) == "Gamma")
      let acrossBlocks = try #require(input.textRange(from: firstLetterEnd, to: nextWordEnd))
      #expect(input.text(in: acrossBlocks) == "lpha betaGamma")
      #expect(input.offset(from: firstLetterEnd, to: nextWordEnd) == "lpha betaGamma".utf16.count)
      if hasSource {
        let range = try #require(acrossBlocks as? TextRangeBox)
        #expect(model.sourceRange(for: range.wrappedValue) == 1..<"Alpha betaGamma".utf16.count)
      }
    }

    @Test func equalLengthChangedCharactersUseAnOpaqueMap() async throws {
      let original = AttributedString("first")
      let layouts = try await RenderedLayouts.capture(
        TextFragment(AttributedString("other"), source: .init(original[original.startIndex..<original.endIndex]))
          .coordinateSpace(.textContainer)
      )
      let map = try #require(layouts.first?.sourceMap)
      #expect(!map.segments[0].isIdentity)
      #expect(map.sourceRange(forLayoutRange: 1..<2) == 0..<5)
      #expect(map.layoutRange(forSourceRange: 1..<2) == 0..<5)
    }

    @MainActor @Observable final class DecorationOwner {
      var model = TextDecorationModel()
    }

    struct OwnedDecorationView: View {
      let owner: DecorationOwner
      let document: AttributedString
      var body: some View {
        StructuredText(parsed: document).textual.textDecorations(owner.model)
      }
    }

    @Test func replacingDecorationModelTransfersRegistration() async throws {
      let document = try Self.document()
      let owner = DecorationOwner()
      let old = owner.model
      let host = try await RenderedLayouts.host(OwnedDecorationView(owner: owner, document: document))
      #expect(old.registeredFragmentCount > 0)
      owner.model = TextDecorationModel()
      try await RenderedLayouts.settle(host)
      #expect(old.registeredFragmentCount == 0)
      #expect(owner.model.registeredFragmentCount > 0)
    }

    /// Wrap mode keeps code blocks and tables in the root layout collection, so that one
    /// collection can hit-test every target. Scroll mode gives them their own collections.
    static func view(
      _ document: AttributedString,
      sectioned: Bool,
      overflowMode: OverflowMode = .wrap
    ) -> some View {
      VStack(alignment: .leading, spacing: 12) {
        if sectioned {
          ForEach(document.structuredTextSections(targetLength: 40)) { section in
            StructuredText(section: section)
          }
        } else {
          StructuredText(parsed: document)
        }
      }
      .textual.textSelection(.enabled)
      .textual.overflowMode(overflowMode)
      .frame(width: 375, alignment: .topLeading)
    }
  }

  extension NSString {
    fileprivate func range(of string: String, occurrence: Int) -> Range<Int>? {
      var searchRange = NSRange(location: 0, length: length)
      var found = NSRange(location: NSNotFound, length: 0)

      for _ in 0..<occurrence {
        found = range(of: string, options: [], range: searchRange)
        guard found.location != NSNotFound else { return nil }
        searchRange = NSRange(
          location: found.upperBound, length: length - found.upperBound
        )
      }

      return found.location..<found.upperBound
    }
  }

  @MainActor
  enum RenderedLayouts {
    final class Box {
      var collection: (any TextLayoutCollection)?
    }

    static func capture(_ view: some View) async throws -> [any TextLayout] {
      try await captureCollection(view).layouts
    }

    static func captureCollection(_ view: some View) async throws -> any TextLayoutCollection {
      let box = Box()
      _ = try await host(
        view.overlayTextLayoutCollection { collection in
          box.collection = collection
          return Color.clear
        }
      )
      return try #require(box.collection)
    }

    static func host(_ view: some View) async throws -> UIHostingController<AnyView> {
      let controller = UIHostingController(rootView: AnyView(view.fixedSize(horizontal: false, vertical: true)))
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 3000))
      window.rootViewController = controller
      window.makeKeyAndVisible()
      // The window owns the controller. The test's registry owns the window until the test ends.
      let registry = try #require(
        RenderedWindowScope.registry, "Add the .closesRenderedWindows trait to the suite."
      )
      registry.windows.append(window)
      try await settle(controller)
      return controller
    }

    static func settle(_ controller: UIViewController) async throws {
      // Text builders, inline styles, and code highlighting resolve after the first pass.
      for _ in 0..<15 {
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(40))
      }
    }
  }

  /// Keeps the windows that one test makes, and closes them when the test ends. A window that
  /// stays visible keeps its SwiftUI content in layout for the remainder of the test process.
  @MainActor
  final class RenderedWindows: Sendable {
    var windows: [UIWindow] = []

    nonisolated init() {}

    func close() {
      for window in windows {
        window.isHidden = true
        window.rootViewController = nil
      }
      windows = []
    }
  }

  enum RenderedWindowScope {
    @TaskLocal static var registry: RenderedWindows?
  }

  struct ClosesRenderedWindows: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
      for test: Test, testCase: Test.Case?,
      performing function: @Sendable () async throws -> Void
    ) async throws {
      let registry = RenderedWindows()
      do {
        try await RenderedWindowScope.$registry.withValue(registry) { try await function() }
      } catch {
        await registry.close()
        throw error
      }
      await registry.close()
    }
  }

  extension Trait where Self == ClosesRenderedWindows {
    static var closesRenderedWindows: Self { Self() }
  }
#endif
