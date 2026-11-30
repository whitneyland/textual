#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  protocol TextLayoutCollection {
    var layouts: [any TextLayout] { get }

    func isEqual(to other: any TextLayoutCollection) -> Bool
    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool
    func index(of layout: Text.Layout) -> Int?
  }

  struct AnyTextLayoutCollection: TextLayoutCollection, Equatable {
    private let base: any TextLayoutCollection

    init(_ base: any TextLayoutCollection) {
      self.base = base
    }

    var layouts: [any TextLayout] {
      base.layouts
    }

    func isEqual(to other: any TextLayoutCollection) -> Bool {
      base.isEqual(to: other)
    }

    func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool {
      base.needsPositionReconciliation(with: other)
    }

    func index(of layout: Text.Layout) -> Int? {
      base.index(of: layout)
    }

    static func == (lhs: AnyTextLayoutCollection, rhs: AnyTextLayoutCollection) -> Bool {
      lhs.isEqual(to: rhs.base)
    }
  }

  protocol TextLayout {
    var attributedString: NSAttributedString { get }

    /// The UTF-16 length of a leading spacer that has no selectable text.
    var leadingLayoutOnlyLength: Int { get }
    var origin: CGPoint { get }
    var bounds: CGRect { get }
    var lines: [any TextLine] { get }
    var sourceMap: TextSourceMap? { get }
    var smallCapsReplacements: [SmallCapsFallback.Replacement] { get }
  }

  extension TextLayout {
    var leadingLayoutOnlyLength: Int { 0 }

    var selectableLength: Int {
      attributedString.length - leadingLayoutOnlyLength
    }

    var selectableAttributedString: NSAttributedString {
      let prefix = leadingLayoutOnlyLength
      let string = attributedString
      guard prefix > 0 else { return string }
      return string.attributedSubstring(from: NSRange(prefix..<string.length))
    }

    var smallCapsReplacements: [SmallCapsFallback.Replacement] { [] }

    var sourceMap: TextSourceMap? {
      nil
    }

    var frame: CGRect {
      bounds.offsetBy(dx: origin.x, dy: origin.y)
    }

    var runs: [any TextRun] {
      lines.flatMap(\.runs)
    }
  }

  protocol TextLine {
    var origin: CGPoint { get }
    var typographicBounds: CGRect { get }
    var runs: [any TextRun] { get }
  }

  protocol TextRun {
    var layoutDirection: LayoutDirection { get }
    var typographicBounds: CGRect { get }
    var url: URL? { get }
    var slices: [any TextRunSlice] { get }
  }

  protocol TextRunSlice {
    var typographicBounds: CGRect { get }
    var characterRange: Range<Int> { get }
  }

#endif
