import SwiftUI

extension StructuredText {
  struct TableCell: View {
    @Environment(\.tableCellStyle) private var tableCellStyle

    private let content: AttributedSubstring
    private let identifier: TableCell.Identifier

    init(
      _ content: AttributedSubstring, row: Int, column: Int, sourceRow: Int? = nil,
      isHeader: Bool? = nil
    ) {
      self.content = content
      self.identifier = .init(row: row, column: column, sourceRow: sourceRow, isHeader: isHeader)
    }

    var body: some View {
      let configuration = TableCellStyleConfiguration(
        label: .init(label),
        indentationLevel: indentationLevel,
        row: identifier.sourceRow,
        column: identifier.column,
        isHeader: identifier.isHeader
      )
      let resolvedStyle =
        tableCellStyle
        .resolve(configuration: configuration)
        .anchorPreference(key: BoundsKey.self, value: .bounds) { anchor in
          [identifier: anchor]
        }

      FiniteCellSize { AnyView(resolvedStyle) }
    }

    private var label: some View {
      WithInlineStyle(AttributedString(content)) {
        TextFragment($0, source: .init(content))
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}

/// Keeps the size of a table cell finite.
///
/// A grid proposes an unbounded width to measure a column. Text that is not leading-aligned and
/// has a forced line break then reports an infinite width, which is not a valid layout size.
/// The same text reports its natural width for a finite proposal.
private struct FiniteCellSize: Layout {
  private static let widthLimit: CGFloat = 100_000

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let cell = subviews.first else { return .zero }
    let size = cell.sizeThatFits(proposal)
    if size.width.isFinite, size.height.isFinite { return size }
    let height = proposal.height.flatMap { $0.isFinite ? $0 : nil }
    return cell.sizeThatFits(ProposedViewSize(width: Self.widthLimit, height: height))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
  }
}

extension StructuredText.TableCell {
  struct Identifier: Hashable {
    let row: Int
    let column: Int
    let sourceRow: Int
    let isHeader: Bool

    init(row: Int, column: Int, sourceRow: Int? = nil, isHeader: Bool? = nil) {
      self.row = row
      self.column = column
      self.sourceRow = sourceRow ?? row
      self.isHeader = isHeader ?? (self.sourceRow == 0)
    }
  }

  struct BoundsKey: PreferenceKey {
    static let defaultValue: [Identifier: Anchor<CGRect>] = [:]

    static func reduce(
      value: inout [Identifier: Anchor<CGRect>],
      nextValue: () -> [Identifier: Anchor<CGRect>]
    ) {
      value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
  }
}

extension StructuredText.TableCell {
  struct Spacing: Sendable, Hashable {
    let horizontal: CGFloat?
    let vertical: CGFloat?

    init(horizontal: CGFloat? = nil, vertical: CGFloat? = nil) {
      self.horizontal = horizontal
      self.vertical = vertical
    }
  }

  struct SpacingKey: PreferenceKey {
    static let defaultValue = Spacing()

    static func reduce(value: inout Spacing, nextValue: () -> Spacing) {
      value = nextValue()
    }
  }
}
