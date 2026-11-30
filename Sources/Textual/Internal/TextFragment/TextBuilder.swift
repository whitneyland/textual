import SwiftUI

// MARK: - Overview
//
// TextBuilder constructs SwiftUI.Text from attributed content with inline attachments.
// It caches Text values keyed by attachment sizes to avoid unnecessary rebuilds during
// resize. When the container size changes, attachment sizes are recomputed and the cache
// is consulted. If the new sizes hash to the same key, the cached Text is reused.
//
// The cache key is derived from the hash of [AttachmentKey: CGSize]. Since attachment
// sizes often remain constant or repeat during incremental resize (e.g., window resizing),
// this compact key enables effective caching without storing the full proposal or
// attributed string. The cache has a count limit of 10 to prevent unbounded growth.
//
// Runs with attachments are converted to placeholder images sized by the attachment's
// sizeThatFits(_:in:) result. Placeholders are tagged with AttachmentAttribute so overlays
// can identify and render the actual attachment views at the resolved layout positions.

extension TextFragment {
  @MainActor @Observable final class TextBuilder {
    var text: Text

    /// Source and layout UTF-16 lengths for each run of the content.
    @ObservationIgnored let runLengths: [(sourceLength: Int, layoutLength: Int)]
    @ObservationIgnored let smallCapsReplacements: [SmallCapsFallback.Replacement]

    @ObservationIgnored private let content: Content
    @ObservationIgnored private let cache: NSCache<KeyBox<[AttachmentKey: CGSize]>, Box<Text>>

    init(_ content: Content, environment: TextEnvironmentValues) {
      let attachmentSizes = content.attachmentSizes(for: .unspecified, in: environment)

      let built = Self.build(
        attributedString: content,
        attachmentSizes: attachmentSizes,
        in: environment
      )
      self.text = built.text
      self.content = content
      self.runLengths = built.runLengths
      self.smallCapsReplacements = built.smallCapsReplacements
      self.cache = NSCache()
      self.cache.countLimit = 10

      self.cache.setObject(Box(self.text), forKey: KeyBox(attachmentSizes))
    }

    func sizeChanged(_ size: CGSize, environment: TextEnvironmentValues) {
      let attachmentSizes = content.attachmentSizes(for: .init(size), in: environment)
      let cacheKey = KeyBox(attachmentSizes)

      if let text = cache.object(forKey: cacheKey) {
        self.text = text.wrappedValue
      } else {
        let text = Self.build(
          attributedString: content,
          attachmentSizes: attachmentSizes,
          in: environment
        ).text
        cache.setObject(Box(text), forKey: cacheKey)

        self.text = text
      }
    }
    private static func build(
      attributedString: some AttributedStringProtocol,
      attachmentSizes: [AttachmentKey: CGSize],
      in environment: TextEnvironmentValues
    ) -> (
      text: Text,
      runLengths: [(sourceLength: Int, layoutLength: Int)],
      smallCapsReplacements: [SmallCapsFallback.Replacement]
    ) {
      var lengths: [(sourceLength: Int, layoutLength: Int)] = []
      var smallCapsReplacements: [SmallCapsFallback.Replacement] = []
      let paragraphLayout = attributedString.runs.first?.textual.paragraphLayout
      let firstLineIndent = paragraphLayout?.firstLineIndent ?? 0
      let indent: Text?
      if firstLineIndent.isFinite, firstLineIndent > 0 {
        indent = Text(placeholderSize: .init(width: firstLineIndent, height: 1))
          .accessibilityLabel(Text(verbatim: ""))
          .customAttribute(FirstLineIndentAttribute())
        lengths.append((sourceLength: 0, layoutLength: 1))
      } else {
        indent = nil
      }
      var layoutOffset = indent == nil ? 0 : 1

      let textValues = attributedString.runs.map { run in
        let source = attributedString[run.range]
        let sourceLength = NSRange(run.range, in: attributedString).length
        var text: Text

        var runEnvironment = environment
        runEnvironment.font = run.font ?? environment.font

        let key = run.textual.attachment.map {
          AttachmentKey(attachment: $0, font: runEnvironment.font)
        }

        if let key, let size = attachmentSizes[key] {
          text = Text(placeholderSize: size)
            .accessibilityLabel(Text(key.attachment.description))
            .baselineOffset(key.attachment.baselineOffset(in: runEnvironment))
            .customAttribute(
              AttachmentAttribute(
                key.attachment,
                presentationIntent: run.presentationIntent
              )
            )
          lengths.append((sourceLength, 1))
          layoutOffset += 1
        } else if let fallback = SmallCapsFallback(source, in: environment, layoutOffset: layoutOffset) {
          text = Text(fallback.content)
            .accessibilityLabel(Text(verbatim: String(source.characters)))
          lengths.append(contentsOf: fallback.runLengths)
          smallCapsReplacements.append(contentsOf: fallback.replacements)
          layoutOffset += fallback.runLengths.reduce(0) { $0 + $1.layoutLength }
        } else {
          text = Text(AttributedString(source))
          lengths.append((sourceLength, sourceLength))
          layoutOffset += sourceLength
        }

        if let link = run.link {
          text = text.customAttribute(LinkAttribute(link))
        }

        return text
      }

      let text = Text(concatenating: textValues[...])
      let renderedText = indent.map { Text(concatenating: [$0, text][...]) } ?? text
      return (renderedText, lengths, smallCapsReplacements)
    }
  }
}

extension Text {
  // SwiftUI resolves a concatenated Text recursively, a few stack frames per `+`.
  // Folding runs left to right nests them one level per run, so a block with a
  // few hundred runs (e.g., syntax-highlighted code) exhausts the 1 MB main-thread
  // stack on iOS. Joining them as a balanced tree keeps the depth logarithmic.
  fileprivate init(concatenating texts: ArraySlice<Text>) {
    switch texts.count {
    case 0:
      self.init(verbatim: "")
    case 1:
      self = texts[texts.startIndex]
    default:
      let middle = texts.startIndex + texts.count / 2
      self =
        Text(concatenating: texts[..<middle])
        + Text(concatenating: texts[middle...])
    }
  }

  fileprivate init(placeholderSize size: CGSize) {
    self.init(SwiftUI.Image(size: size) { _ in })
  }
}

extension AttributedStringProtocol {
  fileprivate func attachmentSizes(
    for proposal: ProposedViewSize, in environment: TextEnvironmentValues
  ) -> [AttachmentKey: CGSize] {
    Dictionary(
      self.runs.compactMap { run in
        guard let attachment = run.textual.attachment else {
          return nil
        }
        var environment = environment
        environment.font = run.font ?? environment.font
        return (
          AttachmentKey(
            attachment: attachment,
            font: environment.font
          ),
          attachment.sizeThatFits(proposal, in: environment)
        )
      },
      uniquingKeysWith: { existing, _ in existing }
    )
  }
}

// The spacer participates in line wrapping but has no source character.
struct FirstLineIndentAttribute: TextAttribute {}

private struct AttachmentKey: Hashable {
  let attachment: AnyAttachment
  let font: Font?
}
