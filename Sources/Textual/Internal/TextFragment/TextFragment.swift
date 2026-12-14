import SwiftUI

// MARK: - Overview
//
// TextFragment renders attributed content as SwiftUI.Text with support for inline
// attachments, links, and selection. It uses a TextBuilder to construct and cache
// Text values, minimizing rebuilds during resize by keying on attachment sizes.
//
// Attachments are represented as placeholder images tagged with AttachmentAttribute. The
// actual attachment views are rendered in an overlay using the resolved Text.Layout
// geometry. Three modifiers are applied at the fragment level:
//
// - TextSelectionBackground renders selection highlights on macOS
// - AttachmentOverlay draws attachments at their run locations with selection-aware dimming
// - TextLinkInteraction handles tap gestures on links
//
// These overlays use backgroundPreferenceValue and overlayPreferenceValue to access
// Text.Layout and render in fragment-local coordinates. Fragment-level overlays enable
// coordinate space isolation and keep scrollable regions interactive.
//
// An ancestor view must define a named coordinate space (.textContainer) for the text
// container. TextFragment uses onGeometryChange to observe the container size and rebuild
// Text when attachment sizes need to change.
//
// TextFragment is used by InlineText and StructuredText (via BlockContent) to render
// attributed content with inline attachments, links, and selection.

struct TextFragment<Content: AttributedStringProtocol>: View {
  @Environment(\.textEnvironment) private var textEnvironment
  @Environment(\.textualSourceOffset) private var sourceOffset
  @Environment(\.textSelectionActions) private var selectionActions
  @Environment(\.pageInteractionRange) private var pageRange
  @Environment(\.attachmentTapAction) private var attachmentTapAction
  @Environment(\.attachmentAccessibilityActionName) private var attachmentActionName
  @State private var textBuilder: TextBuilder?

  private let content: Content
  private let source: TextFragmentSource?

  init(_ content: Content, source: TextFragmentSource? = nil) {
    self.content = content
    self.source = source
  }

  var body: some View {
    // Lazy scroll targets need their actual text size on the first layout pass.
    let builder = textBuilder ?? TextBuilder(content, environment: textEnvironment)
    let sourceMap = sourceMap(builder: builder)

    builder.text
      .customAttribute(TextFragmentAttribute(
        sourceMap: sourceMap,
        hiddenListMarkerIdentities: source?.hiddenListMarkerIdentities,
        smallCapsReplacements: builder.smallCapsReplacements
      ))
      .onGeometryChange(for: CGSize?.self, of: \.textContainerSize) { size in
        guard let size, let textBuilder else { return }
        textBuilder.sizeChanged(size, environment: textEnvironment)
      }
      .onChange(of: content, initial: true) { _, newValue in
        self.textBuilder = TextBuilder(newValue, environment: textEnvironment)
      }
      // VoiceOver focuses the text element. After the overlays below, a focus request reaches
      // only the group around the text, and VoiceOver cannot focus that group.
      .modifier(FragmentAccessibilityFocus(range: sourceMap?.sourceRange))
      .modifier(FragmentLinksRotor(hasLinks: content.runs.contains { $0.link != nil }))
      .modifier(TextSelectionBackground())
      .modifier(TextDecorationBackground(sourceMap: sourceMap))
      .modifier(AttachmentOverlay(attachments: content.attachments()))
      .modifier(TextLinkInteraction())
      .modifier(FragmentPageVisibility(range: sourceMap?.sourceRange))
      .accessibilityActions {
        if let sourceRange = sourceMap?.sourceRange,
          case let range = pageRange.map({ sourceRange.clamped(to: $0) }) ?? sourceRange,
          !range.isEmpty {
          ForEach(selectionActions.filter { $0.isAvailable(for: range) }) { action in
            Button(action.title) { action.handler(range) }
          }
        }
        if let attachmentTapAction, let attachmentActionName, let sourceMap {
          ForEach(objectAttachmentRanges(in: sourceMap), id: \.lowerBound) { range in
            if pageRange.map({ range.clamped(to: $0) == range }) ?? true,
              let name = attachmentActionName(range) {
              Button(name) { attachmentTapAction(TextTap(sourceRange: range)) }
            }
          }
        }
      }
  }

  /// The source ranges of the inline object attachments, as a tap reports them. This includes
  /// attachments in links, which have an accessibility action but no tap action.
  private func objectAttachmentRanges(in sourceMap: TextSourceMap) -> [Range<Int>] {
    let start = sourceMap.sourceRange.lowerBound
    return content.runs.compactMap { run -> Range<Int>? in
      guard let attachment = run.textual.attachment,
        case .object = attachment.selectionStyle
      else { return nil }
      let local = NSRange(run.range, in: content)
      let range = (start + local.location)..<(start + local.location + local.length)
      // Each attachment lays out as one placeholder character. Another result means the
      // fragment does not keep its source offsets.
      guard sourceMap.layoutRange(forSourceRange: range)?.count == 1 else { return nil }
      return range
    }
  }

  private func sourceMap(builder: TextBuilder) -> TextSourceMap? {
    guard let source else {
      return nil
    }

    let fragmentSource = source.offset(by: sourceOffset)
    let runLengths = builder.runLengths
    let layoutLength = runLengths.reduce(0) { $0 + $1.layoutLength }

    guard !fragmentSource.isOpaque else {
      return TextSourceMap(opaqueSource: fragmentSource.range, layoutLength: layoutLength)
    }

    // Content that does not keep the source characters, for example after a transformation
    // that changes the text, maps as one opaque segment rather than with wrong offsets.
    let sourceLength = runLengths.reduce(0) { $0 + $1.sourceLength }
    guard sourceLength == fragmentSource.range.count,
      fragmentSource.characters.map({ $0 == String(content.characters) }) ?? true
    else {
      return TextSourceMap(opaqueSource: fragmentSource.range, layoutLength: layoutLength)
    }

    return TextSourceMap(sourceStart: fragmentSource.range.lowerBound, runs: runLengths)
  }
}

struct FragmentAccessibilityFocus: ViewModifier {
  @Environment(\.textAccessibilityFocus) private var focus
  @Environment(\.pageInteractionRange) private var pageRange
  @Environment(\.textRotorTargets) private var rotorTargets
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @AccessibilityFocusState(for: .voiceOver) private var isFocused: Bool
  @State private var visible = false
  let range: Range<Int>?

  func body(content: Content) -> some View {
    rotorTarget(focusable(content))
  }

  @ViewBuilder private func rotorTarget<Target: View>(_ content: Target) -> some View {
    if let rotorTargets, let range, let offset = rotorTargets.offset(in: range) {
      content.accessibilityRotorEntry(id: offset, in: rotorTargets.namespace)
    } else {
      content
    }
  }

  @ViewBuilder private func focusable(_ content: Content) -> some View {
    // A page host holds the entire section. Binding hidden fragments to
    // VoiceOver focus can keep SwiftUI laying out an SVG spread indefinitely.
    if voiceOverEnabled, let focus, let range, pageRange?.overlaps(range) != false {
      content
        .accessibilityFocused($isFocused)
        .onChange(of: isFocused) { _, focused in focus.focusChanged(range, focused: focused) }
        .onScrollVisibilityChange(threshold: 0.01) { shown in
          visible = shown
          if !shown, isFocused { focus.focusedTextLeftView(range) }
        }
        .onChange(of: visible ? focus.request : nil, initial: true) { _, request in
          guard let request, range.contains(request.offset),
            pageRange?.contains(request.offset) != false else { return }
          focus.requestWillFocus(range)
          if isFocused {
            // VoiceOver moved away without a change to this value. Set it again so that focus moves.
            isFocused = false
            Task { @MainActor in isFocused = true }
          } else {
            isFocused = true
          }
          focus.cancel()
        }
    } else {
      content
    }
  }
}

/// Replaces the Links rotor of a fragment that contains a link with the entries of its container.
struct FragmentLinksRotor: ViewModifier {
  @Environment(\.textLinksRotor) private var linksRotor
  let hasLinks: Bool

  func body(content: Content) -> some View {
    if let linksRotor, hasLinks {
      content.accessibilityRotor(.links) {
        ForEach(linksRotor.entries) { entry in
          AccessibilityRotorEntry(Text(verbatim: entry.title), id: entry.id, in: linksRotor.namespace,
                                  prepare: entry.prepare)
        }
      }
    } else {
      content
    }
  }
}

/// Hides a fragment, with its attachments, when it is outside the interactive page range.
struct FragmentPageVisibility: ViewModifier {
  @Environment(\.pageInteractionRange) private var pageRange
  let range: Range<Int>?

  func body(content: Content) -> some View {
    let hidden = pageRange.map { $0.isEmpty || range?.overlaps($0) != true } ?? false
    if hidden && ProcessInfo.processInfo.arguments.contains("--omit-passages") {
      content.accessibilityRepresentation { EmptyView() }
    } else if ProcessInfo.processInfo.arguments.contains("--trace-passages") {
      content
        .accessibilityIdentifier("diagnose-page-\(pageRange?.lowerBound ?? -1)-source-\(range?.lowerBound ?? -1)-hidden-\(hidden)")
        .accessibilityHidden(hidden)
    } else {
      content.accessibilityHidden(hidden)
    }
  }
}

/// Marks a `Text` as a Textual fragment, and carries its source map into `Text.Layout`.
struct TextFragmentAttribute: TextAttribute {
  let sourceMap: TextSourceMap?
  let hiddenListMarkerIdentities: [Int]?
  let smallCapsReplacements: [SmallCapsFallback.Replacement]
}

extension Text.Layout {
  var isTextFragment: Bool {
    first?.first?[TextFragmentAttribute.self] != nil
  }

  var sourceMap: TextSourceMap? {
    first?.first?[TextFragmentAttribute.self]?.sourceMap
  }

  var hiddenListMarkerIdentities: [Int]? {
    first?.first?[TextFragmentAttribute.self]?.hiddenListMarkerIdentities
  }

  var smallCapsReplacements: [SmallCapsFallback.Replacement] {
    first?.first?[TextFragmentAttribute.self]?.smallCapsReplacements ?? []
  }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
  static var textContainer: NamedCoordinateSpace {
    .named("textContainer")
  }
}

extension GeometryProxy {
  fileprivate var textContainerSize: CGSize? {
    bounds(of: .textContainer)?.size
  }
}
