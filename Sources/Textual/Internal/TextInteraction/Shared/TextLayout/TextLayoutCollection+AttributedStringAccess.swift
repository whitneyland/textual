#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  extension TextLayoutCollection {
    var stringLength: Int {
      layouts.map(\.attributedString.length).reduce(0, +)
    }

    func attributedText(in range: TextRange, restoringSource: Bool = false) -> NSAttributedString {
      guard contains(range), !range.isCollapsed else { return NSAttributedString() }

      let attributedText = NSMutableAttributedString()
      let start = range.start.indexPath.layout
      let end = range.end.indexPath.layout

      for layout in start...end {
        let fragment = layouts[layout]
        let attributedString = fragment.attributedString

        let lowerBound = max(
          layout == start ? localCharacterIndex(at: range.start) : 0,
          fragment.sourceMap?.leadingUnmappedLayoutLength ?? 0
        )
        let upperBound =
          (layout == end)
          ? localCharacterIndex(at: range.end)
          : attributedString.length

        if lowerBound < upperBound {
          let selection = lowerBound..<upperBound
          let replacements = restoringSource ? fragment.smallCapsReplacements : []
          attributedText.append(attributedString.substring(in: selection, restoring: replacements))
        }
      }

      return attributedText
    }
  }

  extension TextLayout {
    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func wordRange(containing characterIndex: Int) -> NSRange? {
      #if os(macOS)
        guard
          NSRange(location: 0, length: attributedString.length)
            .contains(characterIndex)
        else {
          return nil
        }
        return attributedString.doubleClick(at: characterIndex)
      #else
        nil
      #endif
    }
  }

  extension NSAttributedString {
    func substring(in range: Range<Int>, restoring replacements: [SmallCapsFallback.Replacement]) -> NSAttributedString {
      guard !replacements.isEmpty else { return attributedSubstring(from: NSRange(range)) }

      let restored = NSMutableAttributedString()
      var cursor = range.lowerBound
      for replacement in replacements where replacement.layoutRange.overlaps(range) {
        let start = max(cursor, replacement.layoutRange.lowerBound)
        if cursor < start {
          restored.append(attributedSubstring(from: NSRange(cursor..<start)))
        }
        // A selection that touches any part of an expanded grapheme copies the whole grapheme.
        restored.append(NSAttributedString(string: replacement.original, attributes: attributes(at: start, effectiveRange: nil)))
        cursor = min(range.upperBound, replacement.layoutRange.upperBound)
      }
      if cursor < range.upperBound {
        restored.append(attributedSubstring(from: NSRange(cursor..<range.upperBound)))
      }
      return restored
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func nextWord(from characterIndex: Int) -> Int {
      #if os(macOS)
        nextWord(from: characterIndex, forward: true)
      #else
        0
      #endif
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func previousWord(from characterIndex: Int) -> Int {
      #if os(macOS)
        nextWord(from: characterIndex, forward: false)
      #else
        0
      #endif
    }
  }
#endif
