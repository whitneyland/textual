import Foundation

extension StructuredText {
  /// A display section of a parsed document.
  ///
  /// Long documents can show each section in its own ``StructuredText`` inside a lazy
  /// container. Create sections with
  /// ``Foundation/AttributedString/structuredTextSections(targetLength:largeTableRowThreshold:largeCodeBlockLineThreshold:tableSectionCellLimit:)``.
  /// A section contains complete top-level blocks, so lists and quotes are not divided. A large
  /// table can be divided between rows, when you request it.
  public struct Section: Identifiable, Hashable, Sendable {
    /// The index of the section in the document.
    public let id: Int

    /// The section content, with the attributes of the parsed document.
    public let content: AttributedString

    /// The UTF-16 range of the section in the document.
    public let sourceRange: Range<Int>

    /// `true` when this section continues a large table from the previous section.
    ///
    /// Show a continuation directly below the previous section, without spacing, so that the
    /// table rows look continuous.
    public let continuesTable: Bool

    /// `true` when this section continues the same code block. Show it without a gap.
    public let continuesCode: Bool

    public init(
      id: Int,
      content: AttributedString,
      sourceRange: Range<Int>,
      continuesTable: Bool = false,
      continuesCode: Bool = false
    ) {
      self.id = id
      self.content = content
      self.sourceRange = sourceRange
      self.continuesTable = continuesTable
      self.continuesCode = continuesCode
    }
  }
}

extension AttributedString {
  /// Divides parsed content into display sections between top-level blocks.
  ///
  /// The method adds top-level blocks to a section until the section has at least
  /// `targetLength` UTF-16 code units, then starts a new section. A top-level block that is at
  /// least `targetLength` long, such as a large paragraph, is a section of its own.
  ///
  /// When you set `largeTableRowThreshold`, a table with more rows than the threshold is a
  /// large table. The method divides it between rows into sections of about `targetLength`
  /// units, so that a lazy container loads only the visible rows. All sections of one table use
  /// the same column weights, computed from the whole table. A section scrolls horizontally
  /// when its minimum column widths exceed the viewport. Each
  /// section after the first sets ``StructuredText/Section/continuesTable``. Apply
  /// ``TextualNamespace/sharedTableScrolling()`` to the section container to share measured
  /// column minimums and horizontal scrolling.
  ///
  /// `tableSectionCellLimit` also bounds the cells in each large-table section. A complete
  /// pair of rows is the minimum unit, so a pair wider than the limit stays together.
  ///
  /// The division does not change the characters. Source ranges of all sections are contiguous
  /// and cover the full content.
  ///
  /// Large code blocks can also divide between complete lines. Tokenization keeps the full
  /// block as its context. Apply `.textual.sharedCodeBlockScrolling()` to the lazy container.
  ///
  /// - Parameters:
  ///   - targetLength: The minimum UTF-16 length of a section before a new one starts.
  ///   - largeTableRowThreshold: The row count, including the header row, above which a table
  ///     is divided between rows. When `nil`, tables are not divided.
  ///   - largeCodeBlockLineThreshold: Divide code blocks above this line count. When `nil`,
  ///     code blocks stay whole. Math code blocks always stay whole.
  ///   - tableSectionCellLimit: The cell limit for a large-table section, rounded down to
  ///     complete pairs of rows. At least one pair is kept in each section.
  public func structuredTextSections(
    targetLength: Int,
    largeTableRowThreshold: Int? = nil,
    largeCodeBlockLineThreshold: Int? = nil,
    tableSectionCellLimit: Int = 64
  ) -> [StructuredText.Section] {
    let blocks = blockRuns()

    guard !blocks.isEmpty else {
      return []
    }

    var sections: [StructuredText.Section] = []
    var sectionStart = blocks[0].range.lowerBound
    var sectionEnd = sectionStart
    var sectionLength = 0

    func appendSection(
      _ range: Range<AttributedString.Index>,
      largeTable: LargeTableLayout? = nil,
      continuesTable: Bool = false,
      code: LargeCodeBlockLayout? = nil
    ) {
      let utf16Range = NSRange(range, in: self)
      var content = AttributedString(self[range])

      if let largeTable {
        var attributes = AttributeContainer()
        attributes[LargeTableAttribute.self] = largeTable
        content.mergeAttributes(attributes)
      }

      if let code {
        content[LargeCodeBlockAttribute.self] = code
      }
      sections.append(
        .init(
          id: sections.count,
          content: content,
          sourceRange: utf16Range.location..<(utf16Range.location + utf16Range.length),
          continuesTable: continuesTable,
          continuesCode: code.map { !$0.isFirst } ?? false
        )
      )
    }

    func appendPendingSection() {
      if sectionLength > 0 {
        appendSection(sectionStart..<sectionEnd)
      }
      sectionLength = 0
    }

    for block in blocks {
      let blockLength = NSRange(block.range, in: self).length

      if let largeTableRowThreshold,
        case .table(let columns) = block.intent?.kind,
        case let tableContent = self[block.range],
        case let rows = tableContent.blockRuns(parent: block.intent),
        rows.count > largeTableRowThreshold
      {
        appendPendingSection()

        let layout = tableContent.largeTableLayout(
          rows: rows,
          columnCount: columns.count,
          tableID: block.intent?.identity ?? 0
        )
        let rowLimit = max(2, (tableSectionCellLimit / max(1, columns.count) / 2) * 2)
        var chunkStart = rows[0].range.lowerBound
        var chunkLength = 0
        var chunkRows = 0
        var isFirstChunk = true

        for row in rows {
          // Divide only after an even number of rows, so that row striping stays the same
          // across sections.
          if (chunkLength >= targetLength || chunkRows >= rowLimit),
            chunkRows.isMultiple(of: 2) {
            appendSection(
              chunkStart..<row.range.lowerBound,
              largeTable: layout,
              continuesTable: !isFirstChunk
            )
            isFirstChunk = false
            chunkStart = row.range.lowerBound
            chunkLength = 0
            chunkRows = 0
          }

          chunkLength += NSRange(row.range, in: self).length
          chunkRows += 1
        }

        appendSection(
          chunkStart..<block.range.upperBound,
          largeTable: layout,
          continuesTable: !isFirstChunk
        )

        sectionStart = block.range.upperBound
        sectionEnd = sectionStart
        continue
      }

      if let threshold = largeCodeBlockLineThreshold,
         case .codeBlock(let language) = block.intent?.kind,
         language?.lowercased() != "math" {
        let blockContent = self[block.range]
        var lines: [Range<AttributedString.Index>] = []
        var lineStart = block.range.lowerBound
        for index in blockContent.characters.indices where blockContent.characters[index].isNewline {
          let end = blockContent.characters.index(after: index)
          lines.append(lineStart..<end)
          lineStart = end
        }
        if lineStart < block.range.upperBound { lines.append(lineStart..<block.range.upperBound) }
        if lines.count > threshold {
          appendPendingSection()
          let source = String(blockContent.characters)
          let blockOffset = NSRange(block.range, in: self).location
          let scope = UUID()
          var start = block.range.lowerBound
          var length = 0
          func appendCode(_ range: Range<AttributedString.Index>) {
            let ns = NSRange(range, in: self)
            appendSection(range, code: .init(source: source, identity: block.intent?.identity ?? 0,
              scope: scope, range: (ns.location - blockOffset)..<(ns.upperBound - blockOffset)))
          }
          for line in lines {
            if length >= targetLength {
              appendCode(start..<line.lowerBound)
              start = line.lowerBound
              length = 0
            }
            length += NSRange(line, in: self).length
          }
          appendCode(start..<block.range.upperBound)
          sectionStart = block.range.upperBound
          sectionEnd = sectionStart
          continue
        }
      }

      // A full section ends here. A block that is longer than the target starts its own section.
      if sectionLength > 0, sectionLength >= targetLength || blockLength >= targetLength {
        appendPendingSection()
      }

      if sectionLength == 0 {
        sectionStart = block.range.lowerBound
      }

      sectionEnd = block.range.upperBound
      sectionLength += blockLength
    }

    appendPendingSection()
    return sections
  }
}
