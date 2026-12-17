import SwiftUI
import QuartzCore

/// A visual decoration for a range of source text, such as a speech highlight.
///
/// Decorations do not change the content or its layout. Textual draws them using the resolved
/// layout geometry.
///
/// The range is in source offsets: UTF-16 offsets into the content of a ``StructuredText``,
/// plus its source offset. An empty range draws nothing.
public struct TextDecoration: Identifiable, Hashable, Sendable {
  /// The appearance of a decoration.
  public enum Style: Hashable, Sendable {
    /// Fills the text bounds of the range.
    case fill(Color, cornerRadius: CGFloat = 3, horizontalPadding: CGFloat = 0)
    /// Draws a line below the text of the range.
    case underline(Color, thickness: CGFloat = 2, offset: CGFloat = 0)
    /// Draws a vertical marker before the first fragment of the range.
    case caret(Color, width: CGFloat = 3)
  }

  /// The fragments that draw a decoration.
  public enum Target: Hashable, Sendable {
    /// Draws in text fragments and over standalone attachments.
    case all
    /// Draws only in text fragments, including inline attachments.
    case text
    /// Draws only over standalone attachments.
    case standaloneAttachment
  }

  /// The identifier. Use a stable value for a decoration that moves, such as `"word"`.
  public var id: String

  /// The UTF-16 source range.
  public var range: Range<Int>

  /// The appearance.
  public var style: Style

  /// The fragments that draw this decoration. Frame reporting still uses every matching fragment.
  public var target: Target

  /// When `true`, ``TextDecorationModel/frames`` reports the frames of this decoration.
  ///
  /// Report only the decorations that a host needs, for example to scroll the active sentence
  /// into view. Each report updates the model observers.
  public var reportsFrames: Bool

  public init(
    id: String, range: Range<Int>, style: Style, reportsFrames: Bool = false, target: Target = .all
  ) {
    self.id = id
    self.range = range
    self.style = style
    self.reportsFrames = reportsFrames
    self.target = target
  }
}

/// The source offset and frame of a rendered line or a standalone attachment.
public struct TextViewportLine: Equatable, Sendable {
  /// The first mapped UTF-16 source offset on the line.
  public let sourceOffset: Int

  /// The typographic bounds of the line in the decoration model's coordinate space.
  public let frame: CGRect
}

/// A line or object that stays together when a host packs rendered pages.
public struct TextViewportBreakUnit: Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case line
    case codeLine
    case tableRow
    case attachment
    case separator
    case spacing
  }

  /// The document UTF-16 source range. A decorative unit can use an empty range at its boundary.
  public let sourceRange: Range<Int>

  /// The complete measured frame in the decoration model's coordinate space.
  public let frame: CGRect

  public let kind: Kind

  var followsSource = false

  func intersects(_ source: Range<Int>, verticalRange: Range<CGFloat>?) -> Bool {
    let matchesSource: Bool
    if !sourceRange.isEmpty {
      matchesSource = sourceRange.overlaps(source)
    } else if followsSource {
      matchesSource = source.lowerBound < sourceRange.lowerBound && sourceRange.lowerBound <= source.upperBound
    } else {
      matchesSource = source.contains(sourceRange.lowerBound)
    }
    return matchesSource
      && (verticalRange.map { frame.minY < $0.upperBound && $0.lowerBound < frame.maxY } ?? true)
  }
}

/// A named coordinate space for the frames that a ``TextDecorationModel`` reports.
///
/// Create one with ``named(_:)``, using the name that the host view gives to
/// `coordinateSpace(_:)`. The name is `Sendable`, so geometry callbacks can resolve the
/// space outside the main actor.
public struct TextCoordinateSpace: Sendable {
  let name: any Hashable & Sendable

  /// A coordinate space with the given name.
  public static func named(_ name: some Hashable & Sendable) -> TextCoordinateSpace {
    TextCoordinateSpace(name: name)
  }

  /// The SwiftUI coordinate space with this name.
  public var namedCoordinateSpace: NamedCoordinateSpace {
    func resolve(_ name: some Hashable) -> NamedCoordinateSpace { .named(name) }
    return resolve(name)
  }
}

/// The decorations for one or more ``StructuredText`` views.
///
/// Attach a model with ``TextualNamespace/textDecorations(_:)``. When you set
/// ``decorations``, the model sends each text fragment only the decorations that overlap its
/// source range. A fragment updates only when its own decorations change. A word highlight
/// that moves inside one paragraph updates that paragraph only.
///
/// Fragments register when they appear and unregister when they disappear. In a lazy
/// container, fragments that are not loaded do no work and report no frames.
@MainActor @Observable
public final class TextDecorationModel {
  /// The current decorations. Setting this value updates the affected fragments.
  public var decorations: [TextDecoration] {
    get { storage }
    set {
      storage = newValue
      distribute()
    }
  }

  /// Frames of the decorations that set ``TextDecoration/reportsFrames``, in the model
  /// coordinate space. A decoration has no entry until a loaded fragment lays it out.
  public private(set) var frames: [TextDecoration.ID: [CGRect]] = [:]

  /// The number of fragments that received new decorations in the last update.
  ///
  /// Use this value to measure update cost. It does not trigger observation.
  @ObservationIgnored public private(set) var lastUpdatedFragmentCount = 0

  /// The number of registered fragments.
  public var registeredFragmentCount: Int {
    buckets.count
  }

  /// Returns whether a fragment for the source offset is loaded, even while its
  /// new decoration geometry is still being resolved.
  public func hasLoadedFragment(at sourceOffset: Int) -> Bool {
    buckets.values.contains { $0.sourceRange.contains(sourceOffset) }
  }

  /// Returns the topmost loaded line with a positive-area intersection with `viewport`.
  /// Pass the viewport in the model coordinate space, as for ``frames``.
  public func firstVisibleLine(in viewport: CGRect) -> TextViewportLine? {
    guard !viewport.isEmpty else { return nil }
    return buckets.values.lazy.compactMap {
      $0.currentViewportGeometry?.firstVisibleLine(in: viewport)
    }.min {
      if $0.frame.minY == $1.frame.minY { return $0.sourceOffset < $1.sourceOffset }
      return $0.frame.minY < $1.frame.minY
    }
  }

  /// Returns the loaded line containing a UTF-16 source offset in the current layout.
  public func line(at sourceOffset: Int) -> TextViewportLine? {
    for bucket in buckets.values where bucket.sourceRange.contains(sourceOffset) {
      if let line = bucket.currentViewportGeometry?.line(at: sourceOffset) { return line }
    }
    return nil
  }

  /// Enables measured table rows and decorative blocks for a paged host.
  public var measuresPageBreaks = false

  /// Returns complete measured units that intersect the requested source and vertical ranges.
  /// Provide a bounded source range from the mounted window. Vertical bounds, when supplied,
  /// use the same coordinate space as the returned frames. Spacing between units is represented by
  /// the difference between their measured frames.
  public func breakUnits(
    in sourceRange: Range<Int>, verticalRange: Range<CGFloat>? = nil
  ) -> [TextViewportBreakUnit] {
    guard !sourceRange.isEmpty, verticalRange?.isEmpty != true else { return [] }
    let textUnits = buckets.values.flatMap { bucket -> [TextViewportBreakUnit] in
      guard bucket.sourceRange.overlaps(sourceRange), let geometry = bucket.currentViewportGeometry,
        geometry.affectsBreaks, geometry.intersects(verticalRange)
      else { return [] }
      return bucket.measuredUnits.filter { $0.intersects(sourceRange, verticalRange: verticalRange) }
    }
    let blockUnits = measuredBreakUnits.values.flatMap {
      $0.filter { $0.intersects(sourceRange, verticalRange: verticalRange) }
    }
    return (textUnits + blockUnits).sorted {
      if $0.frame.minY != $1.frame.minY { return $0.frame.minY < $1.frame.minY }
      return $0.sourceRange.lowerBound < $1.sourceRange.lowerBound
    }
  }

  #if TEXTUAL_ENABLE_TEXT_SELECTION
    /// The rendered attachment for a standalone break unit in this host.
    public func standaloneAttachment(in range: Range<Int>) -> (any Attachment)? {
      buckets.values.first { $0.sourceRange == range && $0.attachment != nil }?.attachment?.base
    }

    /// Snapshots just the visible text fragments, in document order. Reuse the
    /// page planner's line ranges, including code. Each table cell supplies its
    /// own lines for navigation. Only complete rows participate in pagination.
    public func passages(in range: Range<Int>) -> [TextPassageGeometry] {
      guard !range.isEmpty else { return [] }
      return buckets.values.compactMap { bucket -> TextPassageGeometry? in
        guard bucket.sourceRange.overlaps(range),
          case .text(let layout, let map, let origin, let frame, let kind) = bucket.currentViewportGeometry,
          kind == .line || kind == .codeLine || kind == .tableRow
        else { return nil }
        let location = CGPoint(x: origin.x + frame.minX, y: origin.y + frame.minY)
        var passage = TextPassageGeometry(
          layout: LiveTextLayout(base: layout, origin: location), sourceMap: map,
          lines: bucket.measuredUnits, visibleRange: range
        )
        #if canImport(UIKit)
          if kind == .tableRow || kind == .codeLine {
            passage?.overflow = .init(model: self, bucket: bucket, fragmentX: frame.minX)
          }
        #endif
        return passage
      }.sorted { $0.sourceRange.lowerBound < $1.sourceRange.lowerBound }
    }
  #endif

  #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
    func passageBucket(at offset: Int) -> TextDecorationBucket? {
      buckets.values.first { $0.sourceRange.lowerBound == offset && $0.passageView != nil }
    }
  #endif

  /// A source offset to focus after a page change. Prefer a fragment that starts on the page.
  /// When the page has only a continuation, return a visible offset inside the carried fragment.
  public func firstAccessibilityOffset(in page: Range<Int>) -> Int? {
    guard !page.isEmpty else { return nil }
    var firstStart: Int?
    var hasContinuation = false
    for bucket in buckets.values where bucket.currentViewportGeometry != nil {
      let range = bucket.sourceRange
      guard range.overlaps(page) else { continue }
      if page.contains(range.lowerBound) {
        firstStart = min(firstStart ?? range.lowerBound, range.lowerBound)
      } else {
        hasContinuation = true
      }
    }
    return firstStart ?? (hasContinuation ? page.lowerBound : nil)
  }

  /// Called when mounted break geometry changes, independently of visual decorations.
  /// Dispatch any SwiftUI state changes after the current layout update.
  @ObservationIgnored public var didChangeBreakGeometry: (() -> Void)?

  @ObservationIgnored private var measuredBreakUnits: [ObjectIdentifier: [TextViewportBreakUnit]] = [:]

  func setBreakUnits(_ units: [TextViewportBreakUnit], for owner: ObjectIdentifier) {
    let units = units.isEmpty ? nil : units
    guard measuredBreakUnits[owner] != units else { return }
    measuredBreakUnits[owner] = units
    didChangeBreakGeometry?()
  }

  /// Reports the combined applied decorations after a native layer update.
  /// The time is host monotonic seconds. This does not report screen presentation.
  @ObservationIgnored public var didUpdateLayer: (([TextDecoration], Double) -> Void)?

  #if DEBUG || READER_SPIKE
  /// Validation control: keep visible layers while reported decoration state advances.
  @ObservationIgnored public var debugFreezeLayers = false
  /// Validation control: retain old reported geometry while native layout changes.
  @ObservationIgnored public var debugFreezeReportedFrames = false {
    didSet {
      if debugFreezeReportedFrames {
        frozenReportedFrames = frames.isEmpty ? nil : frames
      } else {
        frozenReportedFrames = nil
        recomputeFrames()
      }
    }
  }
  @ObservationIgnored private var frozenReportedFrames: [TextDecoration.ID: [CGRect]]?
  #endif

  @ObservationIgnored let coordinateSpace: TextCoordinateSpace?

  @ObservationIgnored private var nativeLayers: [ObjectIdentifier: [TextDecoration]] = [:]
  @ObservationIgnored private var nativeOwners: [ObjectIdentifier: ObjectIdentifier] = [:]

  /// The state last applied to native layers, independent of pending model changes.
  public var appliedNativeDecorations: [TextDecoration] { nativeLayers.values.flatMap { $0 } }

  func reportNativeLayer(_ id: ObjectIdentifier, bucket: TextDecorationBucket, decorations: [TextDecoration], at time: Double) {
    let owner = ObjectIdentifier(bucket)
    guard buckets[owner] != nil else { return }
    nativeOwners[id] = owner
    nativeLayers[id] = decorations
    didUpdateLayer?(appliedNativeDecorations, time)
  }

  func removeNativeLayer(_ id: ObjectIdentifier, at time: Double) {
    guard nativeLayers.removeValue(forKey: id) != nil else { return }
    nativeOwners[id] = nil
    didUpdateLayer?(appliedNativeDecorations, time)
  }

  @ObservationIgnored private var storage: [TextDecoration] = []
  @ObservationIgnored private var buckets: [ObjectIdentifier: TextDecorationBucket] = [:]
  @ObservationIgnored private var bucketFrames: [ObjectIdentifier: [TextDecoration.ID: [CGRect]]] =
    [:]

  /// Creates a model.
  ///
  /// - Parameter coordinateSpace: The coordinate space for decoration and line frames, usually
  ///   the content of the host scroll view. When `nil`, frames use the global coordinate space.
  public init(coordinateSpace: TextCoordinateSpace? = nil) {
    self.coordinateSpace = coordinateSpace
  }

  /// Reveals a loaded decoration inside an iOS horizontal overflow container.
  ///
  /// The host controls whether to follow. This operation changes only the nearest horizontal
  /// scroller; the host remains responsible for vertical navigation and loading sections.
  /// Returns `true` when a scroll offset changed. Other platforms return `false`.
  @discardableResult
  public func revealHorizontally(_ id: TextDecoration.ID) -> Bool {
    var changed = false
    for (key, bucket) in buckets where bucketFrames[key]?[id]?.isEmpty == false {
      if bucket.revealHorizontally?(id) == true { changed = true }
    }
    return changed
  }

  func register(_ bucket: TextDecorationBucket, sourceRange: Range<Int>) {
    let id = ObjectIdentifier(bucket)
    if bucket.sourceRange != sourceRange {
      bucketFrames[id] = nil
      recomputeFrames()
    }
    let needsGeometryNotification = buckets[id] == nil || bucket.sourceRange != sourceRange
    bucket.sourceRange = sourceRange
    buckets[id] = bucket
    bucket.registeredModel = self
    update(bucket)
    if needsGeometryNotification, bucket.currentViewportGeometry?.affectsBreaks == true {
      didChangeBreakGeometry?()
    }
  }

  func unregister(_ bucket: TextDecorationBucket) {
    let id = ObjectIdentifier(bucket)
    buckets[id] = nil
    bucket.registeredModel = nil
    if bucket.currentViewportGeometry?.affectsBreaks == true { didChangeBreakGeometry?() }
    let retired = nativeOwners.filter { $0.value == id }.map(\.key)
    for layer in retired { nativeLayers[layer] = nil; nativeOwners[layer] = nil }
    if !retired.isEmpty { didUpdateLayer?(appliedNativeDecorations, CACurrentMediaTime()) }

    if bucketFrames.removeValue(forKey: id) != nil {
      recomputeFrames()
    }
  }

  func setFrames(_ frames: [TextDecoration.ID: [CGRect]], for bucket: TextDecorationBucket,
                 decorationSnapshot: [TextDecoration]? = nil) {
    if let decorationSnapshot, decorationSnapshot != bucket.decorations { return }
    let id = ObjectIdentifier(bucket)
    guard buckets[id] != nil, bucketFrames[id] != frames else {
      return
    }

    bucketFrames[id] = frames.isEmpty ? nil : frames
    recomputeFrames()
  }

  private func distribute() {
    var updated = 0
    for bucket in buckets.values {
      let previous = bucket.decorations
      guard update(bucket) else { continue }
      // Invalidate only changed decorations. A stable sentence decoration must keep its
      // geometry when the word moves inside the sentence, or following would jump each word.
      let unchangedIDs = Set(previous.filter { bucket.decorations.contains($0) }.map(\.id))
      let id = ObjectIdentifier(bucket)
      bucketFrames[id] = bucketFrames[id]?.filter { unchangedIDs.contains($0.key) }
      updated += 1
    }
    if updated > 0 { recomputeFrames() }
    lastUpdatedFragmentCount = updated
  }

  @discardableResult
  private func update(_ bucket: TextDecorationBucket) -> Bool {
    let range = bucket.sourceRange
    let decorations = storage.filter { decoration in
      !decoration.range.isEmpty && decoration.range.overlaps(range)
    }

    guard decorations != bucket.decorations else {
      return false
    }

    bucket.decorations = decorations
    return true
  }

  private func recomputeFrames() {
    #if DEBUG || READER_SPIKE
    if debugFreezeReportedFrames, let frozenReportedFrames {
      if frames != frozenReportedFrames { frames = frozenReportedFrames }
      return
    }
    #endif
    var frames: [TextDecoration.ID: [CGRect]] = [:]
    for bucketFrames in bucketFrames.values {
      frames.merge(bucketFrames) { $0 + $1 }
    }

    #if DEBUG || READER_SPIKE
    if debugFreezeReportedFrames, !frames.isEmpty { frozenReportedFrames = frames }
    #endif
    if frames != self.frames {
      self.frames = frames
    }
  }
}

/// The decorations of one text fragment.
@MainActor @Observable
final class TextDecorationBucket {
  var decorations: [TextDecoration] = []
  @ObservationIgnored var sourceRange: Range<Int> = 0..<0
  #if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
    @ObservationIgnored weak var passageView: DecorationView?
  #endif
  @ObservationIgnored var attachment: AnyAttachment?
  @ObservationIgnored var layerOwner: ObjectIdentifier?
  @ObservationIgnored var revealHorizontally: ((TextDecoration.ID) -> Bool)?
  @ObservationIgnored weak var registeredModel: TextDecorationModel?
  @ObservationIgnored var viewportGeometry: TextViewportGeometry? {
    didSet {
      guard oldValue != viewportGeometry else { return }
      cachedMeasuredUnits = nil
      if oldValue?.affectsBreaks == true || viewportGeometry?.affectsBreaks == true {
        registeredModel?.didChangeBreakGeometry?()
      }
    }
  }
  @ObservationIgnored private var cachedMeasuredUnits: [TextViewportBreakUnit]?

  var measuredUnits: [TextViewportBreakUnit] {
    if let cachedMeasuredUnits { return cachedMeasuredUnits }
    let units = currentViewportGeometry?.measuredUnits() ?? []
    cachedMeasuredUnits = units
    return units
  }

  var currentViewportGeometry: TextViewportGeometry? {
    guard let viewportGeometry, viewportGeometry.sourceRange == sourceRange else { return nil }
    return viewportGeometry
  }
}

extension EnvironmentValues {
  @Entry var textDecorationModel: TextDecorationModel? = nil
}
