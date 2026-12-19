import SwiftUI

extension StructuredText {
  struct TableCell: View {
    @Environment(\.tableCellStyle) private var tableCellStyle

    private let content: AttributedSubstring
    private let identifier: TableCell.Identifier
    private let keepsWordsWhole: Bool

    /// - Parameter keepsWordsWhole: If `true`, the minimum width of the cell is the width of its
    ///   longest word, so a narrow column does not break a line inside a word.
    init(
      _ content: AttributedSubstring, row: Int, column: Int, sourceRow: Int? = nil,
      isHeader: Bool? = nil, keepsWordsWhole: Bool = false
    ) {
      self.content = content
      self.identifier = .init(row: row, column: column, sourceRow: sourceRow, isHeader: isHeader)
      self.keepsWordsWhole = keepsWordsWhole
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
      WithInlineStyle(AttributedString(content)) { text in
        if keepsWordsWhole {
          WholeWordWidth {
            TextFragment(text, source: .init(content))
            // This text has no function but its width, which is the width of the longest word.
            Text(text.wordsOnLines())
              .fixedSize()
              .hidden()
              .accessibilityHidden(true)
              .transformPreference(Text.LayoutKey.self) { $0 = [] }
          }
        } else {
          TextFragment(text, source: .init(content))
        }
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}

/// Gives cell text a minimum width of its longest word.
///
/// The first subview is the cell text. The second subview is the words of the cell, one on each
/// line. Text that gets less width than a word breaks the line inside the word.
private struct WholeWordWidth: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let cell = subviews.first else { return .zero }
    return cell.sizeThatFits(resolved(proposal, subviews: subviews))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    subviews.dropFirst().first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
  }

  private func resolved(_ proposal: ProposedViewSize, subviews: Subviews) -> ProposedViewSize {
    guard let width = proposal.width, width.isFinite, let words = subviews.dropFirst().first else {
      return proposal
    }
    let minimum = words.sizeThatFits(.unspecified).width
    guard minimum.isFinite, minimum > width else { return proposal }
    return ProposedViewSize(width: minimum.rounded(.up), height: proposal.height)
  }
}

/// Limits the width of a table, but keeps the width that the minimum widths of its cells need.
struct TableWidthLimit: Layout {
  let maxWidth: CGFloat?

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let table = subviews.first else { return .zero }
    return TableMeasurement.size(resolved(proposal, table: table)) { table.sizeThatFits($0) }
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    TableMeasurement.place(subviews.first, in: bounds)
  }

  private func resolved(_ proposal: ProposedViewSize, table: LayoutSubview) -> ProposedViewSize {
    guard let maxWidth else { return proposal }
    let minimum = table.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
    let limit = max(maxWidth, TableMeasurement.isBounded(minimum) ? minimum : maxWidth)
    let width: CGFloat
    if let proposed = proposal.width, proposed.isFinite {
      width = min(proposed, limit)
    } else {
      let ideal = table.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height)).width
      width = ideal.isFinite ? min(ideal, limit) : limit
    }
    return ProposedViewSize(width: width, height: proposal.height)
  }
}

extension AttributedString {
  /// The words of this text, one on each line, with the attributes of the text.
  ///
  /// A line can break at white space, and after a hyphen, a dash, or a slash. A line can break
  /// between ideographs. A word longer than `limit` characters has no protection from a break.
  func wordsOnLines(limit: Int = 20) -> AttributedString {
    var result = AttributedString()
    var count = 0
    var lineIsEmpty = true
    for run in runs {
      var piece = ""
      func endLine() {
        if !lineIsEmpty { piece.append("\n") }
        lineIsEmpty = true
        count = 0
      }
      if run.textual.attachment != nil {
        endLine()
      } else {
        for character in self[run.range].characters {
          let value = character.unicodeScalars.first?.value ?? 0
          let keepsWordsTogether = value == 0xA0 || value == 0x202F || value == 0x2007 || value == 0x2060
          if (character.isWhitespace && !keepsWordsTogether) || value == 0x200B || value == 0xAD {
            endLine()
          } else if count < limit {
            piece.append(character)
            count += 1
            lineIsEmpty = false
            if Self.breaksAfter(value) { endLine() }
          }
        }
      }
      if run.textual.inlineTypography?.uppercase == true { piece = piece.uppercased() }
      if !piece.isEmpty { result.append(AttributedString(piece, attributes: run.attributes)) }
    }
    return result
  }

  private static func breaksAfter(_ value: UInt32) -> Bool {
    switch value {
    case 0x2D, 0x2F, 0x2010, 0x2013, 0x2014: true
    // Ideographs, kana, Hangul, full-width forms, and emoji.
    case 0x2E80...0xD7FF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF, 0x1F000...: true
    default: false
    }
  }
}

/// A grid can propose unbounded width to aligned text containing forced line breaks.
/// SwiftUI can return either infinity or greatestFiniteMagnitude. The latter overflows
/// when computing the column origin. Remeasure with a real width before placing it.
enum TableMeasurement {
  static func isBounded(_ length: CGFloat) -> Bool {
    length >= 0 && length < .greatestFiniteMagnitude
  }

  static func size(_ proposal: ProposedViewSize, measure: (ProposedViewSize) -> CGSize) -> CGSize {
    let size = measure(proposal)
    if isBounded(size.width), isBounded(size.height) { return size }
    let height = proposal.height.flatMap { isBounded($0) ? $0 : nil }
    let retry = measure(ProposedViewSize(width: 100_000, height: height))
    return CGSize(width: isBounded(retry.width) ? retry.width : 0,
                  height: isBounded(retry.height) ? retry.height : 0)
  }

  static func canPlace(in bounds: CGRect) -> Bool {
    bounds.origin.x.isFinite && bounds.origin.y.isFinite
      && isBounded(bounds.size.width) && isBounded(bounds.size.height)
  }

  static func place(_ child: LayoutSubview?, in bounds: CGRect) {
    // A parent can supply bounds independently of our size proposal. SwiftUI traps if
    // an unresolved grid passes its invalid origin through to the child.
    guard canPlace(in: bounds) else { return }
    child?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
  }
}

private struct FiniteCellSize: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let cell = subviews.first else { return .zero }
    return TableMeasurement.size(proposal) { cell.sizeThatFits($0) }
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    TableMeasurement.place(subviews.first, in: bounds)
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
