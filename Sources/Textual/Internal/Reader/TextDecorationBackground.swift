import SwiftUI
#if canImport(UIKit)
  import UIKit
#endif

// MARK: - Overview
//
// `TextDecorationBackground` draws ``TextDecoration`` values behind one text fragment.
//
// Each fragment owns a `TextDecorationBucket` and registers it with the environment
// `TextDecorationModel` for the fragment's source range. The model writes only the decorations
// that overlap that range into the bucket. The drawing layer is the only view that reads the
// bucket, so a decoration change updates the drawing layer of the affected fragments. It does
// not rebuild the `Text`, and it does not cause layout.
//
// The layer converts source ranges to layout ranges with the fragment's `TextSourceMap`, then
// derives rectangles from the run slices of the resolved `Text.Layout`.

struct TextDecorationBackground: ViewModifier {
  @Environment(\.textDecorationModel) private var model

  let sourceMap: TextSourceMap?

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      if let model, let sourceMap {
        content.modifier(DecoratedFragment(model: model, sourceMap: sourceMap))
      } else {
        content
      }
    #else
      content
    #endif
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION
  private struct DecoratedFragment: ViewModifier {
    let model: TextDecorationModel
    let sourceMap: TextSourceMap

    @Environment(\.textBreakKind) private var breakKind
    @Environment(\.tableScrollContentSpace) private var scrollSpace
    @Environment(\.scrollContentTop) private var scrollTop
    @State private var bucket = TextDecorationBucket()
    @State private var registeredModel: TextDecorationModel?

    func body(content: Content) -> some View {
      content
        .backgroundPreferenceValue(Text.LayoutKey.self) { value in
          if let anchoredLayout = value.first {
            GeometryReader { geometry in
              TextDecorationLayer(
                bucket: bucket,
                model: model,
                sourceMap: sourceMap,
                layout: anchoredLayout.layout,
                origin: geometry[anchoredLayout.origin],
                fragmentFrame: fragmentFrame(in: geometry),
                breakKind: breakKind
              )
              .id(ObjectIdentifier(model))
            }
          }
        }
        .onChange(of: ObjectIdentifier(model), initial: true) { _, _ in
          registeredModel?.unregister(bucket)
          registeredModel = model
          model.register(bucket, sourceRange: sourceMap.sourceRange)
        }
        .onChange(of: sourceMap.sourceRange) { _, sourceRange in
          model.register(bucket, sourceRange: sourceRange)
        }
        .onDisappear {
          registeredModel?.unregister(bucket)
          registeredModel = nil
        }
    }

    private func fragmentFrame(in geometry: GeometryProxy) -> CGRect {
      let frame = model.coordinateSpace.map { geometry.frame(in: $0.namedCoordinateSpace) } ?? geometry.frame(in: .global)
      // A horizontal scroll view can align its content to a pixel. Y stays in layout coordinates.
      // X stays in reader coordinates so horizontal scrolling still moves the measured bounds.
      guard let scrollSpace, let scrollTop else { return frame }
      let y = scrollTop + geometry.frame(in: .named(scrollSpace)).minY
      return CGRect(x: frame.minX, y: y, width: frame.width, height: frame.height)
    }
  }

  private struct TextDecorationLayer: View {
    let bucket: TextDecorationBucket
    let model: TextDecorationModel
    let sourceMap: TextSourceMap
    let layout: Text.Layout
    let origin: CGPoint
    let fragmentFrame: CGRect
    let breakKind: TextViewportBreakUnit.Kind

    @State private var geometryCache = TextDecorationGeometryCache()
    @Environment(\.textOverflowScrollState) private var scrollState

    var body: some View {
      #if canImport(UIKit)
        NativeTextDecorationLayer(bucket: bucket, model: model, sourceMap: sourceMap,
                                  layout: layout, origin: origin, fragmentFrame: fragmentFrame,
                                  breakKind: breakKind, scrollState: scrollState)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      #else
      let resolved = bucket.decorations.map { decoration in
        ResolvedDecoration(
          decoration: decoration,
          rects: rects(for: decoration).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
        )
      }

      ZStack(alignment: .topLeading) {
        ForEach(resolved, id: \.decoration.id) { item in
          if item.decoration.target != .standaloneAttachment, item.isVisible {
            ForEach(item.rects.indices, id: \.self) { index in
              item.view(for: item.rects[index])
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .onChange(of: reportedFrames(resolved), initial: true) { _, frames in
        model.setFrames(frames, for: bucket, decorationSnapshot: resolved.map(\.decoration))
      }
      .onChange(of: bucket.decorations) { _, _ in
        // A new range can have the same coarse geometry as the previous range.
        model.setFrames(reportedFrames(resolved), for: bucket, decorationSnapshot: resolved.map(\.decoration))
      }
      .onChange(of: viewportGeometry, initial: true) { _, geometry in
        bucket.layerOwner = ObjectIdentifier(geometryCache)
        bucket.viewportGeometry = geometry
      }
      .onDisappear {
        if bucket.layerOwner == ObjectIdentifier(geometryCache) {
          bucket.layerOwner = nil
          bucket.viewportGeometry = nil
        }
        geometryCache.clear()
      }
      #endif
    }

    private var viewportGeometry: TextViewportGeometry {
      .text(layout: layout, sourceMap: sourceMap, origin: origin, fragmentFrame: fragmentFrame,
            kind: breakKind)
    }

    private func rects(for decoration: TextDecoration) -> [CGRect] {
      guard let layoutRange = sourceMap.layoutRange(forSourceRange: decoration.range) else {
        return []
      }
      return geometryCache.rects(for: layoutRange, in: layout)
    }

    private func reportedFrames(_ resolved: [ResolvedDecoration]) -> [TextDecoration.ID: [CGRect]] {
      var frames: [TextDecoration.ID: [CGRect]] = [:]
      for item in resolved where item.decoration.reportsFrames && !item.rects.isEmpty {
        frames[item.decoration.id, default: []] += item.rects.map {
          $0.offsetBy(dx: fragmentFrame.minX, dy: fragmentFrame.minY)
        }
      }
      return frames
    }
  }

  #if canImport(UIKit)
    /// A separate backing layer keeps a moving decoration from repainting text glyphs.
    private struct NativeTextDecorationLayer: UIViewRepresentable {
      let bucket: TextDecorationBucket
      let model: TextDecorationModel
      let sourceMap: TextSourceMap
      let layout: Text.Layout
      let origin: CGPoint
      let fragmentFrame: CGRect
    let breakKind: TextViewportBreakUnit.Kind
      let scrollState: LargeTableScrollState?

      func makeUIView(context: Context) -> DecorationView { DecorationView() }

      func updateUIView(_ view: DecorationView, context: Context) {
        view.configure(bucket: bucket, model: model, sourceMap: sourceMap, layout: layout,
                       origin: origin, fragmentFrame: fragmentFrame, scrollState: scrollState,
                       breakKind: breakKind)
      }

      static func dismantleUIView(_ view: DecorationView, coordinator: ()) { view.stop() }
    }

    final class DecorationView: UIView {
      private var bucket: TextDecorationBucket?
      private weak var model: TextDecorationModel?
      private weak var scrollState: LargeTableScrollState?
      private var sourceMap: TextSourceMap?
      private var textLayout: Text.Layout?
      private var origin = CGPoint.zero
      private var fragmentFrame = CGRect.zero
      private var generation = 0
      private var breakKind: TextViewportBreakUnit.Kind = .line
      private let geometryCache = TextDecorationGeometryCache()
      private var decorationRects: [TextDecoration.ID: [CGRect]] = [:]

      init() {
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
          (view: DecorationView, _: UITraitCollection) in view.refresh()
        }
      }

      required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

      func configure(bucket: TextDecorationBucket, model: TextDecorationModel,
                     sourceMap: TextSourceMap, layout: Text.Layout, origin: CGPoint,
                     fragmentFrame: CGRect, scrollState: LargeTableScrollState?,
                     breakKind: TextViewportBreakUnit.Kind) {
        guard self.bucket !== bucket || self.model !== model || self.sourceMap != sourceMap
          || self.scrollState !== scrollState || textLayout != layout
          || self.origin != origin || self.fragmentFrame != fragmentFrame
          || self.breakKind != breakKind else { return }
        if let previous = self.bucket, previous !== bucket,
           previous.layerOwner == ObjectIdentifier(self) {
          previous.revealHorizontally = nil
          previous.passageView = nil
          previous.viewportGeometry = nil
          previous.layerOwner = nil
        }
        self.bucket = bucket
        if bucket.layerOwner != ObjectIdentifier(self) {
          bucket.layerOwner = ObjectIdentifier(self)
          bucket.passageView = self
          bucket.revealHorizontally = { [weak self] id in self?.revealHorizontally(id) ?? false }
        }
        bucket.viewportGeometry = .text(layout: layout, sourceMap: sourceMap, origin: origin,
                                        fragmentFrame: fragmentFrame, kind: breakKind)
        self.model = model
        self.scrollState = scrollState
        self.sourceMap = sourceMap
        textLayout = layout
        self.origin = origin
        self.fragmentFrame = fragmentFrame
        self.breakKind = breakKind
        // Read decoration state after SwiftUI's update callback. A synchronous read here
        // would also subscribe the representable to every word change.
        generation += 1
        let configuredGeneration = generation
        Task { @MainActor [weak self] in
          guard let self, self.generation == configuredGeneration else { return }
          self.refresh()
        }
      }

      func stop() {
        let previousModel = model
        generation += 1
        if bucket?.layerOwner == ObjectIdentifier(self) {
          bucket?.revealHorizontally = nil
          bucket?.passageView = nil
          bucket?.viewportGeometry = nil
          bucket?.layerOwner = nil
        }
        bucket = nil
        model = nil
        scrollState = nil
        decorationRects = [:]
        textLayout = nil
        geometryCache.clear()
        layer.sublayers = nil
        previousModel?.removeNativeLayer(ObjectIdentifier(self), at: CACurrentMediaTime())
      }

      private func revealHorizontally(_ id: TextDecoration.ID) -> Bool {
        guard let rects = decorationRects[id], let first = rects.first else { return false }
        let rect = rects.dropFirst().reduce(first) { $0.union($1) }
        return revealHorizontally(rect)
      }

      var horizontalScroller: UIScrollView? {
        var ancestor = superview
        while let view = ancestor {
          if let scroll = view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 {
            return scroll
          }
          ancestor = view.superview
        }
        return nil
      }

      @discardableResult
      func revealHorizontally(_ rect: CGRect, alignWideContent: Bool = false) -> Bool {
        guard let scroll = horizontalScroller else { return false }
        let target = convert(rect, to: scroll)
        let visible = scroll.bounds.insetBy(dx: 8, dy: 0)
        let delta: CGFloat
        if alignWideContent && target.width > visible.width {
          delta = effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? target.maxX - visible.maxX : target.minX - visible.minX
        } else if target.minX < visible.minX { delta = target.minX - visible.minX }
        else if target.maxX > visible.maxX { delta = target.maxX - visible.maxX }
        else { return false }
        let minimum = -scroll.adjustedContentInset.left
        let maximum = max(minimum, scroll.contentSize.width - scroll.bounds.width
                          + scroll.adjustedContentInset.right)
        let x = min(maximum, max(minimum, scroll.contentOffset.x + delta))
        guard abs(x - scroll.contentOffset.x) > 0.5 else { return false }
        scroll.setContentOffset(CGPoint(x: x, y: scroll.contentOffset.y), animated: false)
        // A native reveal is an explicit command, even when this section previously
        // followed a different section's horizontal position.
        scrollState?.offset = x
        return true
      }

      private func refresh() {
        guard let bucket, let model, let sourceMap, let textLayout else { return }
        generation += 1
        let observedGeneration = generation
        let decorations = withObservationTracking {
          bucket.decorations
        } onChange: { [weak self] in
          Task { @MainActor in
            guard let self, self.generation == observedGeneration else { return }
            self.refresh()
          }
        }
        var frames: [TextDecoration.ID: [CGRect]] = [:]
        decorationRects = [:]
        var layers: [CALayer] = []
        for decoration in decorations {
          guard let range = sourceMap.layoutRange(forSourceRange: decoration.range) else { continue }
          let rects = geometryCache.rects(for: range, in: textLayout).map {
            $0.offsetBy(dx: origin.x, dy: origin.y)
          }
          decorationRects[decoration.id, default: []] += rects
          if decoration.reportsFrames, !rects.isEmpty {
            frames[decoration.id, default: []] += rects.map {
              $0.offsetBy(dx: fragmentFrame.minX, dy: fragmentFrame.minY)
            }
          }
          guard decoration.target != .standaloneAttachment else { continue }
          for (fragmentIndex, rect) in rects.enumerated() {
            let shape = CALayer()
            let color: Color
            switch decoration.style {
            case .fill(let fill, let cornerRadius, let padding):
              color = fill
              shape.frame = rect.insetBy(dx: -padding, dy: 0)
              shape.cornerRadius = cornerRadius
            case .underline(let underline, let thickness, let offset):
              color = underline
              shape.frame = CGRect(x: rect.minX, y: rect.maxY - thickness + offset,
                                   width: rect.width, height: thickness)
            case .caret(let marker, let width):
              guard fragmentIndex == 0 else { continue }
              color = marker
              shape.frame = CGRect(x: rect.minX - width, y: rect.minY, width: width, height: rect.height)
            }
            guard color != .clear else { continue }
            shape.backgroundColor = UIColor(color).resolvedColor(with: traitCollection).cgColor
            layers.append(shape)
          }
        }
        #if DEBUG || READER_SPIKE
        let freeze = model.debugFreezeLayers && layer.sublayers?.isEmpty == false
        #else
        let freeze = false
        #endif
        if !freeze {
          CATransaction.begin()
          CATransaction.setDisableActions(true)
          layer.sublayers = layers
          CATransaction.commit()
          model.reportNativeLayer(
            ObjectIdentifier(self), bucket: bucket,
            decorations: decorations.filter { $0.target != .standaloneAttachment }, at: CACurrentMediaTime()
          )
        }
        model.setFrames(frames, for: bucket, decorationSnapshot: decorations)
      }
    }
  #endif

  struct ResolvedDecoration {
    let decoration: TextDecoration
    let rects: [CGRect]

    var isVisible: Bool {
      switch decoration.style {
      case .fill(let color, _, _), .underline(let color, _, _), .caret(let color, _): color != .clear
      }
    }

    @MainActor @ViewBuilder
    func view(for rect: CGRect) -> some View {
      switch decoration.style {
      case .fill(let color, let cornerRadius, let padding):
        RoundedRectangle(cornerRadius: cornerRadius)
          .fill(color)
          .frame(width: rect.width + 2 * padding, height: rect.height)
          .offset(x: rect.minX - padding, y: rect.minY)
      case .underline(let color, let thickness, let offset):
        Rectangle()
          .fill(color)
          .frame(width: rect.width, height: thickness)
          .offset(x: rect.minX, y: rect.maxY - thickness + offset)
      case .caret(let color, let width):
        Rectangle()
          .fill(color)
          .frame(width: width, height: rect.height)
          .offset(x: rect.minX - width, y: rect.minY)
      }
    }
  }

  /// Caches the line and run geometry of the last layout, so that each decoration change scans
  /// cached slices only.
  @MainActor final class TextDecorationGeometryCache {
    private var layout: Text.Layout?
    private var textLayout: (any TextLayout)?
    private var lineRanges: [Range<Int>] = []

    func clear() {
      layout = nil
      textLayout = nil
      lineRanges.removeAll(keepingCapacity: false)
    }

    func rects(for range: Range<Int>, in layout: Text.Layout) -> [CGRect] {
      if self.layout != layout {
        let textLayout = LiveTextLayout(base: layout, origin: .zero)
        self.layout = layout
        self.textLayout = textLayout
        self.lineRanges = textLayout.lines.map(\.characterRange)
      }

      guard let textLayout else { return [] }
      return textLayout.decorationRects(for: range, lineRanges: lineRanges)
    }
  }

  extension TextLine {
    /// The layout character range of the line.
    var characterRange: Range<Int> {
      var lowerBound = Int.max
      var upperBound = Int.min

      for run in runs {
        for slice in run.slices {
          lowerBound = min(lowerBound, slice.characterRange.lowerBound)
          upperBound = max(upperBound, slice.characterRange.upperBound)
        }
      }

      return lowerBound <= upperBound ? lowerBound..<upperBound : 0..<0
    }
  }

  extension TextLayout {
    /// Rectangles that cover the text of a layout character range, one or more for each line.
    ///
    /// Adjacent slices on a line merge into one rectangle. Slices in a different visual order,
    /// for example in mixed-direction text, stay separate.
    func decorationRects(for range: Range<Int>, lineRanges: [Range<Int>]? = nil) -> [CGRect] {
      guard !range.isEmpty else { return [] }

      let lineRanges = lineRanges ?? lines.map(\.characterRange)
      var rects: [CGRect] = []

      for (line, lineRange) in zip(lines, lineRanges) where lineRange.overlaps(range) {
        var lineRects: [CGRect] = []

        for run in line.runs {
          for slice in run.slices where slice.characterRange.overlaps(range) {
            let bounds = slice.typographicBounds
            if bounds.width > 0 {
              lineRects.append(bounds)
            }
          }
        }

        lineRects.sort { $0.minX < $1.minX }

        var merged: [CGRect] = []
        for rect in lineRects {
          if let last = merged.last, rect.minX <= last.maxX + 0.5 {
            merged[merged.count - 1] = last.union(rect)
          } else {
            merged.append(rect)
          }
        }

        rects += merged
      }

      return rects
    }
  }
#endif
