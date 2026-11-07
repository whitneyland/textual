import SwiftUI
import UniformTypeIdentifiers

extension StructuredText {
  /// A proxy for a rendered code block that custom code block styles can use.
  public struct CodeBlockProxy {
    private let content: AttributedSubstring
    private let fullSource: String?

    internal init(_ content: AttributedSubstring, fullSource: String? = nil) {
      self.content = content
      self.fullSource = fullSource
    }

    var completeContent: AttributedString {
      guard let fullSource else { return AttributedString(content) }
      let text = fullSource.hasSuffix("\n") ? String(fullSource.dropLast()) : fullSource
      return AttributedString(text, attributes: content.runs.first?.attributes ?? .init())
    }

    /// Copies the code block contents to the system pasteboard.
    ///
    /// Textual writes both a plain-text and an HTML representation when possible.
    @available(tvOS, unavailable)
    @available(watchOS, unavailable)
    public func copyToPasteboard() {
      #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(AppKit) && !targetEnvironment(macCatalyst)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        let formatter = Formatter(completeContent)
        pasteboard.setString(formatter.plainText(), forType: .string)
        pasteboard.setString(formatter.html(), forType: .html)
      #elseif TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
        let formatter = Formatter(completeContent)
        UIPasteboard.general.setItems(
          [
            [
              UTType.plainText.identifier: formatter.plainText(),
              UTType.html.identifier: formatter.html(),
            ]
          ]
        )
      #endif
    }
  }
}
