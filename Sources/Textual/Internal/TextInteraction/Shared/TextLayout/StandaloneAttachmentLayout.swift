#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  struct StandaloneAttachmentBounds {
    let bounds: Anchor<CGRect>
    let attachment: AnyAttachment
    let sourceRange: Range<Int>
    let url: URL?
    let presentationIntent: PresentationIntent?
    var layoutDirection: LayoutDirection = .localeBased()

    func resolve(in geometry: GeometryProxy) -> StandaloneAttachmentLayout {
      StandaloneAttachmentLayout(
        frame: geometry[bounds],
        attachment: attachment,
        sourceRange: sourceRange,
        url: url,
        presentationIntent: presentationIntent,
        layoutDirection: layoutDirection
      )
    }
  }

  struct StandaloneAttachmentBoundsKey: PreferenceKey {
    struct Value {
      var text: Text.LayoutKey.Value = []
      var attachments: [StandaloneAttachmentBounds] = []
    }

    static var defaultValue: Value { .init() }

    static func reduce(value: inout Value, nextValue: () -> Value) {
      let next = nextValue()
      value.text.append(contentsOf: next.text)
      value.attachments.append(contentsOf: next.attachments)
    }
  }

  struct StandaloneAttachmentLayout: TextLayout, Equatable {
    let frame: CGRect
    let attachment: AnyAttachment
    let sourceRange: Range<Int>
    let url: URL?
    let presentationIntent: PresentationIntent?
    let layoutDirection: LayoutDirection

    var origin: CGPoint { frame.origin }
    var bounds: CGRect { CGRect(origin: .zero, size: frame.size) }

    var sourceMap: TextSourceMap? {
      TextSourceMap(opaqueSource: sourceRange, layoutLength: 1)
    }

    // The replacement character exists only in the selection model. The formatter uses its
    // attachment attribute for the same plain text and HTML output as inline attachments.
    var attributedString: NSAttributedString {
      var attributes: [NSAttributedString.Key: Any] = [.textual.attachment: attachment]
      if let presentationIntent {
        attributes[.textual.presentationIntent] = presentationIntent
      }
      if let url {
        attributes[.link] = url
      }
      return NSAttributedString(string: "\u{FFFC}", attributes: attributes)
    }

    var lines: [any TextLine] {
      [StandaloneAttachmentLine(typographicBounds: bounds, layoutDirection: layoutDirection, url: url)]
    }
  }

  // One selection element occupies the entire attachment bounds at every level of layout traversal.
  private struct StandaloneAttachmentLine: TextLine, TextRun, TextRunSlice {
    let typographicBounds: CGRect
    let layoutDirection: LayoutDirection
    let url: URL?

    var origin: CGPoint { .zero }
    var characterRange: Range<Int> { 0..<1 }
    var runs: [any TextRun] { [self] }
    var slices: [any TextRunSlice] { [self] }
  }
#endif
