#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import Testing
import UIKit
@testable import Textual

@Suite(.closesRenderedWindows, .serialized)
@MainActor
struct TableLineBreakLayoutTests {
  /// A table style with a background that reads the table geometry, as a host app can supply.
  struct MeasuredTable: StructuredText.TableStyle {
    func makeBody(configuration: Configuration) -> some View {
      Overflow { state in
        configuration.label
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: state.containerWidth.map { $0 * 1.5 }, alignment: .leading)
          .textual.tableBackground { layout in
            Canvas { context, _ in
              for divider in layout.horizontalDividers() { context.fill(Path(divider), with: .color(.gray)) }
            }
          }
      }
    }
  }

  static func document(alignment: String) throws -> AttributedString {
    let letter = "Dear Sir, BR I have tested many of the well-known brands in the market, but find none which gives such"
      + " perfect satisfaction. BR BR Yours very truly, BR A cook."
    let markdown = "| A | B | C |\n| --- | \(alignment) | --- |\n| \(letter) | Made and bottled in BR NICE BR BR"
      + " The highest type | \(letter) |"
    var document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    // Markdown has no forced line break in a table cell. A document importer can supply one.
    while let range = document.range(of: " BR ") ?? document.range(of: "BR ") {
      var line = AttributedString("\n")
      if let attributes = document[range].runs.first?.attributes { line.setAttributes(attributes) }
      document.replaceSubrange(range, with: line)
    }
    return document
  }

  @Test(arguments: ["---", ":---:", "---:"], [0, StructuredText.defaultLargeTableRowThreshold])
  func cellsWithForcedLineBreaksHaveFiniteLayout(alignment: String, threshold: Int) async throws {
    let document = try Self.document(alignment: alignment)
    #expect(String(document.characters).contains("\n"))
    let host = try await RenderedLayouts.host(StructuredText(parsed: document)
      .textual.largeTableRowThreshold(threshold).textual.physicalTableColumnAlignment()
      .textual.textSelection(.enabled).textual.tableStyle(MeasuredTable())
      .frame(width: 350))
    defer { _ = host }
    let size = host.view.systemLayoutSizeFitting(CGSize(width: 350, height: UIView.layoutFittingCompressedSize.height))
    #expect(size.width.isFinite && size.height.isFinite)
    #expect(size.height > 40)
  }
}
#endif
