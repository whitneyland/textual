import CoreText
import SwiftUI

/// A display-only letter case: uppercase text, and small caps for a font without the matching
/// glyph feature. The source keeps its characters.
struct SmallCapsFallback {
  struct Replacement: Hashable, Sendable {
    let layoutRange: Range<Int>
    let original: String
  }

  let content: AttributedString
  let replacements: [Replacement]
  let runLengths: [(sourceLength: Int, layoutLength: Int)]

  init?(
    _ source: AttributedSubstring, in environment: TextEnvironmentValues,
    layoutOffset: Int
  ) {
    let uppercase = source.textual.inlineTypography?.uppercase == true
    let sourceAttributes = source.runs.first?.attributes ?? AttributeContainer()
    var capsAttributes = sourceAttributes
    var missingLowercase = false
    var missingUppercase = false
    #if compiler(>=6.2)
      if #available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *),
        let smallCaps = source.textual.inlineTypography?.smallCaps,
        let font = source.font
      {
        var fontEnvironment = EnvironmentValues()
        fontEnvironment.dynamicTypeSize = environment.dynamicTypeSize
        fontEnvironment.legibilityWeight = environment.legibilityWeight
        let resolvedFont = font.resolve(in: fontEnvironment.fontResolutionContext).ctFont
        let features = CTFontCopyFeatures(resolvedFont) as? [[String: Any]] ?? []
        func supports(type: Int, selector: Int) -> Bool {
          let feature = features.first { $0[kCTFontFeatureTypeIdentifierKey as String] as? Int == type }
          let selectors = feature?[kCTFontFeatureTypeSelectorsKey as String] as? [[String: Any]]
          return selectors?.contains { $0[kCTFontFeatureSelectorIdentifierKey as String] as? Int == selector } == true
        }
        missingLowercase = !supports(type: kLowerCaseType, selector: kLowerCaseSmallCapsSelector)
        missingUppercase = smallCaps == .all
          && !supports(type: kUpperCaseType, selector: kUpperCaseSmallCapsSelector)
        capsAttributes.font = font.smallCaps(false).scaled(by: 0.8)
      }
    #endif
    guard uppercase || missingLowercase || missingUppercase else { return nil }

    let locale = source.languageIdentifier.map(Locale.init(identifier:)) ?? Locale(identifier: "und")
    var content = AttributedString()
    var replacements: [Replacement] = []
    var runLengths: [(sourceLength: Int, layoutLength: Int)] = []
    var position = layoutOffset
    var buffer = ""
    var bufferIsCaps = false
    for character in source.characters {
      let original = String(character)
      // Uppercase text has no lowercase letters for small caps to change.
      let isCaps = (missingLowercase && !uppercase && character.isLowercase)
        || (missingUppercase && (character.isUppercase || (uppercase && character.isLowercase)))
      let rendered = isCaps || uppercase ? original.uppercased(with: locale) : original
      if isCaps != bufferIsCaps {
        if !buffer.isEmpty {
          content.append(AttributedString(buffer, attributes: bufferIsCaps ? capsAttributes : sourceAttributes))
        }
        buffer = ""
        bufferIsCaps = isCaps
      }
      buffer.append(rendered)

      let sourceLength = original.utf16.count
      let layoutLength = rendered.utf16.count
      let nextPosition = position + layoutLength
      if original != rendered {
        replacements.append(.init(layoutRange: position..<nextPosition, original: original))
      }
      if sourceLength == layoutLength, let last = runLengths.last, last.sourceLength == last.layoutLength {
        runLengths[runLengths.count - 1] = (last.sourceLength + sourceLength, last.layoutLength + layoutLength)
      } else {
        runLengths.append((sourceLength, layoutLength))
      }
      position = nextPosition
    }
    if !buffer.isEmpty {
      content.append(AttributedString(buffer, attributes: bufferIsCaps ? capsAttributes : sourceAttributes))
    }
    self.content = content
    self.replacements = replacements
    self.runLengths = runLengths
  }
}
