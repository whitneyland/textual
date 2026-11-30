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
  let hiddenListMarkerIdentities: [Int]?

  init(
    range: Range<Int>, isOpaque: Bool = false, characters: String? = nil,
    hiddenListMarkerIdentities: [Int]? = nil
  ) {
    self.range = range
    self.isOpaque = isOpaque
    self.characters = characters
    self.hiddenListMarkerIdentities = hiddenListMarkerIdentities
  }

  init(_ content: AttributedSubstring, isOpaque: Bool = false) {
    self.init(range: content.utf16RangeInBase, isOpaque: isOpaque,
              characters: String(content.characters),
              hiddenListMarkerIdentities: content.runs.first?.textual.hiddenListMarkerIdentities)
  }

  func offset(by amount: Int) -> TextFragmentSource {
    .init(range: range.offset(by: amount), isOpaque: isOpaque, characters: characters,
          hiddenListMarkerIdentities: hiddenListMarkerIdentities)
  }
}

extension AttributedSubstring {
  /// The UTF-16 range of this substring in its base attributed string.
  var utf16RangeInBase: Range<Int> {
    let range = NSRange(startIndex..<endIndex, in: base)
    return range.location..<(range.location + range.length)
  }
}

extension EnvironmentValues {
  /// The source offset of the enclosing `StructuredText`.
  @Entry var textualSourceOffset: Int = 0
}
