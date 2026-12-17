import SwiftUI

/// Controls how content behaves when it overflows horizontally.
public enum OverflowMode: Hashable {
  /// Wraps content to fit the available width.
  case wrap
  /// Allows horizontal scrolling.
  case scroll
}

/// Describes the current overflow behavior and available layout metrics.
public enum OverflowState: Hashable {
  /// Wraps content to fit the available width.
  case wrap
  /// Scrolls horizontally. The container width is provided when available.
  case scroll(containerWidth: CGFloat?)

  /// The scroll container width when available; otherwise `nil`.
  public var containerWidth: CGFloat? {
    guard case .scroll(let containerWidth) = self else {
      return nil
    }
    return containerWidth
  }
}

/// A container that adapts to the current ``OverflowMode``.
///
/// `Overflow` handles content that overflows horizontally. It can switch
/// between wrapping and horizontal scrolling based on an environment value.
///
/// You can set the mode using the ``TextualNamespace/overflowMode(_:)`` modifier. The default is
/// ``OverflowMode/scroll``.
///
/// - Note: You should always use `Overflow` if your custom style needs horizontal scrolling.
///   Using a horizontal `ScrollView` directly will interfere with text selection gestures.
public struct Overflow<Content: View>: View {
  @Environment(\.overflowMode) private var mode
  @Environment(\.textDecorationModel) private var decorationModel
  @Namespace private var tableContentSpace
  @State private var containerWidth: CGFloat?
  @State private var contentHeight: CGFloat?
  @State private var scrollTop: CGFloat?
  @State private var position = ScrollPosition(idType: Never.self)
  @State private var tracking = OverflowScrollTracking()
  @Environment(\.textScrollInteraction) private var scrollInteraction
  @Environment(\.codeBlockScrollState) private var codeState
  private let scrollState: LargeTableScrollState?

  private let content: (OverflowState) -> Content

  /// Creates an overflow container.
  public init(@ViewBuilder content: @escaping () -> Content) {
    self.init { _ in
      content()
    }
  }

  /// Creates an overflow container that exposes the current overflow state.
  public init(@ViewBuilder content: @escaping (_ state: OverflowState) -> Content) {
    self.content = content
    self.scrollState = nil
  }

  init(scrollState: LargeTableScrollState,
       @ViewBuilder content: @escaping (OverflowState) -> Content) {
    self.content = content
    self.scrollState = scrollState
  }

  public var body: some View {
    let scrollState = self.scrollState ?? codeState
    let epoch = codeState?.epoch ?? 0
    switch mode {
    case .wrap:
      content(.wrap)
        .frame(maxWidth: .infinity, alignment: .leading)

    case .scroll:
      let measuresPageBreaks = decorationModel?.measuresPageBreaks == true
      ScrollView(.horizontal) {
        ZStack(alignment: .topLeading) {
          // Update the scroll view height when the content height changes
          Color.clear
            .frame(minHeight: contentHeight)
          content(.scroll(containerWidth: containerWidth))
            .onGeometryChange(for: OverflowContentMeasurement.self, of: {
              .init(size: $0.size, epoch: epoch)
            }) { measurement in
              contentHeight = measurement.size.height
              codeState?.report([measurement.size.width], outerInsets: 0, epoch: measurement.epoch)
            }
            // Make text selection local in scrollable regions
            .modifier(TextSelectionInteraction())
            .transformPreference(Text.LayoutKey.self) { value in
              value = []
            }
        }
        .frame(minWidth: codeState?.minimumWidths.first ?? 0, alignment: .leading)
        .coordinateSpace(.named(tableContentSpace))
        .environment(\.tableScrollContentSpace, measuresPageBreaks ? tableContentSpace : nil)
        .environment(\.scrollContentTop, measuresPageBreaks ? scrollTop : nil)
      }
      // Track the top as layout moves the scroll view, so its lines and rows keep their position.
      .onGeometryChange(for: CGFloat?.self, of: { [measures = measuresPageBreaks && decorationModel != nil,
                                                   space = decorationModel?.coordinateSpace] geometry in
        measures ? geometry.breakFrame(in: space).minY : nil
      }) { top in
        scrollTop = top
      }
      .overlayPreferenceValue(ScrollTableRowBreaks.self) { byScrollView in
        if let rows = byScrollView[tableContentSpace], let decorationModel {
          TableRowBreakMeasurements(model: decorationModel, rows: rows)
        }
      }
      .scrollPosition($position)
      .environment(\.textOverflowScrollState, scrollState)
      .onScrollGeometryChange(for: OverflowScrollMetrics.self, of: {
        .init(offset: $0.contentOffset.x, width: $0.containerSize.width,
              contentWidth: $0.contentSize.width)
      }) { _, metrics in
        if containerWidth != metrics.width { containerWidth = metrics.width }
        let contentChanged = tracking.metrics.contentWidth != metrics.contentWidth
        tracking.metrics = metrics
        if let requested = tracking.requested {
          if abs(metrics.offset - requested) < 0.5 { tracking.requested = nil }
          else if contentChanged { position.scrollTo(x: requested) }
        } else if let scrollState, abs(scrollState.offset - metrics.offset) > 0.5 {
          if tracking.followsSharedOffset {
            // Layout and delayed callbacks from a follower cannot replace the shared target.
            tracking.requested = scrollState.offset
            position.scrollTo(x: scrollState.offset)
          } else {
            scrollState.offset = max(0, metrics.offset)
          }
        }
      }
      .onChange(of: scrollState?.offset, initial: true) { _, offset in
        guard let offset,
          abs(tracking.metrics.offset - offset) > 0.5 || tracking.requested != nil else { return }
        // A native reveal can already match the new target while an older point request
        // is still pending. Replace that request too, so it cannot restore the old offset.
        tracking.followsSharedOffset = true
        tracking.requested = offset
        position.scrollTo(x: offset)
      }
      .onScrollPhaseChange { _, phase in
        if phase == .tracking || phase == .interacting {
          tracking.followsSharedOffset = false
          tracking.requested = nil
        }
        if phase == .interacting { scrollInteraction?() }
      }
      .background(
        GeometryReader { geometry in
          Color.clear
            // Propagate gesture exclusion area
            .preference(
              key: OverflowFrameKey.self,
              value: [geometry.frame(in: .textContainer)]
            )
        }
      )
    }
  }
}

extension EnvironmentValues {
  @usableFromInline
  @Entry var overflowMode = OverflowMode.scroll

  @Entry var textOverflowScrollState: LargeTableScrollState? = nil
}

private struct OverflowScrollMetrics: Equatable {
  var offset: CGFloat = 0
  var width: CGFloat = 0
  var contentWidth: CGFloat = 0
}

@MainActor
private final class OverflowScrollTracking {
  var metrics = OverflowScrollMetrics()
  var requested: CGFloat?
  var followsSharedOffset = false
}

private struct OverflowContentMeasurement: Equatable {
  var size: CGSize
  var epoch: Int
}
