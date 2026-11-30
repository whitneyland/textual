import Foundation

// MARK: - Overview
//
// `TextSourceMap` connects one rendered text fragment to the source content of its
// `StructuredText`.
//
// Source offsets are UTF-16 offsets into the characters of the attributed string that the
// `StructuredText` displays, plus the source offset of that view. Layout offsets are UTF-16
// offsets into the string that SwiftUI lays out for the fragment.
//
// Most runs have the same characters in source and layout. Attachment runs do not: the text
// builder replaces each one with a single placeholder character. An opaque fragment, such as a
// math code block, replaces all of its source with its layout.
//
// The map is a complete, ordered partition of both ranges. Each segment is either an identity
// segment (same length, offsets map one to one) or an opaque segment (any offset inside maps to
// the full counterpart range).

struct TextSourceMap: Hashable, Sendable {
  struct Segment: Hashable, Sendable {
    /// Absolute source range.
    let source: Range<Int>
    /// Fragment-local layout range.
    let layout: Range<Int>

    let isIdentity: Bool

    init(source: Range<Int>, layout: Range<Int>, isIdentity: Bool? = nil) {
      self.source = source
      self.layout = layout
      self.isIdentity = isIdentity ?? (source.count == layout.count)
    }
  }

  let segments: [Segment]

  var sourceRange: Range<Int> {
    guard let first = segments.first, let last = segments.last else {
      return 0..<0
    }
    return first.source.lowerBound..<last.source.upperBound
  }

  var leadingUnmappedLayoutLength: Int {
    segments.prefix(while: { $0.source.isEmpty }).last?.layout.upperBound ?? 0
  }

  var layoutLength: Int {
    segments.last?.layout.upperBound ?? 0
  }

  init(segments: [Segment]) {
    self.segments = segments
  }

  /// A map for a fragment whose layout replaces all of its source.
  init(opaqueSource source: Range<Int>, layoutLength: Int) {
    self.segments = [.init(source: source, layout: 0..<layoutLength, isIdentity: false)]
  }

  /// Builds a map from run lengths, merging adjacent identity runs.
  init(sourceStart: Int, runs: [(sourceLength: Int, layoutLength: Int)]) {
    var segments: [Segment] = []
    var source = sourceStart
    var layout = 0

    for run in runs where run.sourceLength > 0 || run.layoutLength > 0 {
      let segment = Segment(
        source: source..<(source + run.sourceLength),
        layout: layout..<(layout + run.layoutLength)
      )

      if segment.isIdentity, let last = segments.last, last.isIdentity {
        segments[segments.count - 1] = Segment(
          source: last.source.lowerBound..<segment.source.upperBound,
          layout: last.layout.lowerBound..<segment.layout.upperBound
        )
      } else {
        segments.append(segment)
      }

      source += run.sourceLength
      layout += run.layoutLength
    }

    self.segments = segments
  }

  /// The source offset for a layout offset.
  ///
  /// An offset inside an opaque segment resolves to the segment's source start, or to its source
  /// end when `upperBound` is `true`.
  func sourceOffset(forLayoutOffset offset: Int, upperBound: Bool = false) -> Int {
    guard let segment = segment(containingLayoutOffset: offset) else {
      return offset <= 0 ? sourceRange.lowerBound : sourceRange.upperBound
    }

    if segment.isIdentity {
      return segment.source.lowerBound + (offset - segment.layout.lowerBound)
    }

    if offset == segment.layout.lowerBound {
      return segment.source.lowerBound
    }

    return upperBound || offset >= segment.layout.upperBound
      ? segment.source.upperBound
      : segment.source.lowerBound
  }

  /// The source range for a layout range. Opaque segments expand to their full source range.
  func sourceRange(forLayoutRange range: Range<Int>) -> Range<Int> {
    let lower = sourceOffset(forLayoutOffset: range.lowerBound)
    let upper = sourceOffset(forLayoutOffset: range.upperBound, upperBound: !range.isEmpty)
    return lower..<max(lower, upper)
  }

  /// The fragment-local layout range for a source range, or `nil` when the ranges do not overlap.
  ///
  /// An empty source range resolves to an empty layout range when it lies inside the fragment.
  func layoutRange(forSourceRange range: Range<Int>) -> Range<Int>? {
    let fragment = sourceRange

    if range.isEmpty {
      guard fragment.contains(range.lowerBound) else { return nil }
      let offset = layoutOffset(forSourceOffset: range.lowerBound, upperBound: false)
      return offset..<offset
    }

    let clamped = range.clamped(to: fragment)
    guard !clamped.isEmpty else { return nil }

    let lower = layoutOffset(forSourceOffset: clamped.lowerBound, upperBound: false)
    let upper = layoutOffset(forSourceOffset: clamped.upperBound, upperBound: true)
    return lower..<max(lower, upper)
  }

  private func layoutOffset(forSourceOffset offset: Int, upperBound: Bool) -> Int {
    for segment in segments {
      // A lower bound at a segment end belongs to the next segment.
      let contains =
        upperBound
        ? (segment.source.lowerBound < offset && offset <= segment.source.upperBound)
        : (segment.source.lowerBound <= offset && offset < segment.source.upperBound)

      guard contains else { continue }

      if segment.isIdentity {
        return segment.layout.lowerBound + (offset - segment.source.lowerBound)
      }

      return upperBound ? segment.layout.upperBound : segment.layout.lowerBound
    }

    return offset <= sourceRange.lowerBound ? 0 : layoutLength
  }

  private func segment(containingLayoutOffset offset: Int) -> Segment? {
    segments.first { $0.layout.lowerBound <= offset && offset < $0.layout.upperBound }
  }
}
