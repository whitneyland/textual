import SwiftUI

// MARK: - Overview
//
// `TextFragmentSource` tells a `TextFragment` which part of its `StructuredText` content it
// renders. Block views create it from the attributed substring they display. The fragment adds
// the source offset of the enclosing `StructuredText` from the environment.

struct TextFragmentSource: Hashable, Sendable {
  /// UTF-16 range relative to the content of the enclosing `StructuredText`.
  let range: Range<Int>

  /// `true` when the fragment layout does not contain the source characters, for example a math
  /// code block rendered as one attachment.
  let isOpaque: Bool
  let characters: String?

  init(range: Range<Int>, isOpaque: Bool = false, characters: String? = nil) {
    self.range = range
    self.isOpaque = isOpaque
    self.characters = characters
  }

  init(_ content: AttributedSubstring, isOpaque: Bool = false) {
    self.init(range: content.utf16RangeInBase, isOpaque: isOpaque,
              characters: String(content.characters))
  }

  func offset(by amount: Int) -> TextFragmentSource {
    .init(range: range.offset(by: amount), isOpaque: isOpaque, characters: characters)
  }
}

extension AttributedSubstring {
  /// The UTF-16 range of this substring in its base attributed string.
  var utf16RangeInBase: Range<Int> {
    let range = NSRange(startIndex..<endIndex, in: base)
    return range.location..<(range.location + range.length)
  }
}

extension AttributedStringProtocol {
  /// The UTF-16 length of each run, paired with its length in the fragment layout.
  ///
  /// The text builder replaces each attachment run with one placeholder character.
  func layoutRunLengths() -> [(sourceLength: Int, layoutLength: Int)] {
    runs.map { run in
      let length = NSRange(run.range, in: self).length
      return (length, run.textual.attachment == nil ? length : 1)
    }
  }
}

extension EnvironmentValues {
  /// The source offset of the enclosing `StructuredText`.
  @Entry var textualSourceOffset: Int = 0
}
