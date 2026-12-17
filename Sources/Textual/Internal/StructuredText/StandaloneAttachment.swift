import SwiftUI

extension AttributedSubstring {
  @MainActor var standaloneAttachment: StandaloneAttachment? {
    // Inspect characters only in paragraphs that contain an opted-in attachment.
    let attachmentRuns = runs.lazy.filter { $0.textual.attachment != nil }
    guard let run = attachmentRuns.first, let attachment = run.textual.attachment,
      let view = attachment.standaloneBody, attachmentRuns.dropFirst().isEmpty,
      self[startIndex..<run.range.lowerBound].characters.allSatisfy(\.isWhitespace),
      self[run.range.upperBound..<endIndex].characters.allSatisfy(\.isWhitespace)
    else { return nil }

    return StandaloneAttachment(content: self[run.range], attachment: attachment, view: view)
  }
}

struct StandaloneAttachment: View {
  let content: AttributedSubstring
  let attachment: AnyAttachment
  let view: AnyView

  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.textualSourceOffset) private var sourceOffset
  @Environment(\.textDecorationModel) private var decorationModel
  @Environment(\.textTapAction) private var textTapAction
  @Environment(\.textSelectionActions) private var selectionActions
  @Environment(\.pageInteractionRange) private var pageRange
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @Environment(\.textSelection) private var textSelection
  #endif

  var body: some View {
    let range = content.utf16RangeInBase.offset(by: sourceOffset)
    let onPage = pageRange.map { range.clamped(to: $0) == range && !$0.isEmpty } ?? true
    interactiveView(sourceRange: range)
      .allowsHitTesting(onPage)
      .accessibilityElement(children: .combine)
      .modifier(FragmentAccessibilityFocus(range: range))
      .modifier(FragmentPageVisibility(range: range))
      .modifier(StandaloneAttachmentActivation(action: content.link == nil ? textTapAction : nil, range: range))
      .accessibilityActions {
        ForEach(selectionActions.filter { $0.isAvailable(for: range) }) { action in
          Button(action.title) { action.handler(range) }
        }
      }
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      .anchorPreference(key: StandaloneAttachmentBoundsKey.self, value: .bounds) {
        .init(attachments: [
          StandaloneAttachmentBounds(
            bounds: $0,
            attachment: attachment,
            sourceRange: range,
            url: content.link,
            presentationIntent: content.presentationIntent,
            layoutDirection: layoutDirection
          )
        ])
      }
      .overlay {
        if let decorationModel {
          StandaloneAttachmentDecoration(model: decorationModel, sourceRange: range, attachment: attachment)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
    #endif
  }

  @ViewBuilder private func interactiveView(sourceRange: Range<Int>) -> some View {
    #if TEXTUAL_ENABLE_LINKS
      if let url = content.link {
        Link(destination: url) { view }
          .buttonStyle(.plain)
      } else if let textTapAction, !allowsSelection {
        view
          .contentShape(.rect)
          .onTapGesture { textTapAction(TextTap(sourceRange: sourceRange)) }
      } else {
        view
      }
    #else
      view
    #endif
  }

  private var allowsSelection: Bool {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      textSelection.allowsSelection
    #else
      false
    #endif
  }
}

/// With assistive technologies, activating an unlinked standalone attachment reports the same tap as a touch.
///
/// The default action alone makes SwiftUI report the attachment as a button. The attachment keeps
/// the traits of its content instead, so an image stays an image.
private struct StandaloneAttachmentActivation: ViewModifier {
  let action: TextTapAction?
  let range: Range<Int>

  func body(content: Content) -> some View {
    if let action {
      content
        .accessibilityAction { action(TextTap(sourceRange: range)) }
        .accessibilityRemoveTraits(.isButton)
    } else {
      content
    }
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  private struct StandaloneAttachmentDecoration: View {
    @Environment(\.textBreakKind) private var breakKind

    let model: TextDecorationModel
    let sourceRange: Range<Int>
    let attachment: AnyAttachment

    @State private var bucket = TextDecorationBucket()
    @State private var registeredModel: TextDecorationModel?
    /// The newest frame. The bucket's geometry is cleared when the view disappears, so it cannot
    /// supply the frame for a later update.
    @State private var frame: CGRect?

    private struct Update: Equatable {
      let model: ObjectIdentifier
      let sourceRange: Range<Int>
      let isInTable: Bool
      let attachment: AnyAttachment
      let decorations: [TextDecoration]
    }

    var body: some View {
      let space = model.coordinateSpace
      let decorations = bucket.decorations
      GeometryReader { geometry in
        let bounds = CGRect(origin: .zero, size: geometry.size)
        ZStack(alignment: .topLeading) {
          ForEach(decorations.filter { $0.target != .text }) { decoration in
            let resolved = ResolvedDecoration(decoration: decoration, rects: [bounds])
            if resolved.isVisible {
              resolved.view(for: bounds)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      // A frame read in the GeometryReader body was observed to keep an old position after the
      // content above the attachment changed height. Track the frame instead, and apply each
      // new frame from the geometry action.
      .onGeometryChange(for: CGRect.self, of: { $0.breakFrame(in: space) }) { frame in
        self.frame = frame
        apply(frame: frame)
      }
      .onChange(of: Update(model: ObjectIdentifier(model), sourceRange: sourceRange,
                           isInTable: breakKind == .tableRow, attachment: attachment,
                           decorations: decorations), initial: true) {
        if let frame { apply(frame: frame) }
      }
      .onDisappear {
        bucket.attachment = nil
        bucket.viewportGeometry = nil
        registeredModel?.unregister(bucket)
        registeredModel = nil
      }
    }

    private func apply(frame: CGRect) {
      if registeredModel !== model {
        registeredModel?.unregister(bucket)
        registeredModel = model
        model.register(bucket, sourceRange: sourceRange)
      } else if bucket.sourceRange != sourceRange {
        model.register(bucket, sourceRange: sourceRange)
      }
      // A rendered image can replace a placeholder without changing its size.
      let geometry = TextViewportGeometry.attachment(
        sourceRange: sourceRange, frame: frame, isInTable: breakKind == .tableRow
      )
      let replaced = bucket.attachment != attachment && bucket.viewportGeometry == geometry
      bucket.attachment = attachment
      bucket.viewportGeometry = geometry
      if replaced && geometry.affectsBreaks { model.didChangeBreakGeometry?() }
      report(frame)
    }

    private func report(_ frame: CGRect) {
      let decorations = bucket.decorations
      var frames: [TextDecoration.ID: [CGRect]] = [:]
      for decoration in decorations where decoration.reportsFrames {
        frames[decoration.id] = [frame]
      }
      model.setFrames(frames, for: bucket, decorationSnapshot: decorations)
    }
  }
#endif
