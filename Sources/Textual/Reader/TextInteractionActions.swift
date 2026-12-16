import SwiftUI

/// A single tap on text in a ``StructuredText``.
public struct TextTap: Hashable, Sendable {
  /// The UTF-16 source range of the tapped character. For an attachment, the range covers the
  /// attachment source.
  public let sourceRange: Range<Int>

  /// Original UIKit touch-end time, in system-uptime seconds, when available.
  /// Hosts can use it to measure input-to-feedback delay without automation overhead.
  public let inputUptime: TimeInterval?

  public init(sourceRange: Range<Int>, inputUptime: TimeInterval? = nil) {
    self.sourceRange = sourceRange
    self.inputUptime = inputUptime
  }
}

/// An action that responds to a single tap on text.
///
/// Textual calls the action for a tap on text or a standalone attachment. Links handle their
/// own taps. A tap while text is selected clears the selection without calling the action.
public struct TextTapAction: Sendable {
  let handler: @MainActor @Sendable (TextTap) -> Void
  let accessibilityActionName: (@MainActor @Sendable (Range<Int>) -> String?)?

  public init(_ handler: @escaping @MainActor @Sendable (TextTap) -> Void) {
    self.init(accessibilityActionName: nil, handler: handler)
  }

  init(
    accessibilityActionName: (@MainActor @Sendable (Range<Int>) -> String?)?,
    handler: @escaping @MainActor @Sendable (TextTap) -> Void
  ) {
    self.handler = handler
    self.accessibilityActionName = accessibilityActionName
  }

  @MainActor func callAsFunction(_ tap: TextTap) {
    handler(tap)
  }
}

/// An item in a text selection menu or an attachment context menu.
public struct TextSelectionAction: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let systemImage: String?
  public let clearsSelection: Bool
  let isAvailable: (@MainActor @Sendable (Range<Int>) -> Bool)?
  let handler: @MainActor @Sendable (Range<Int>) -> Void

  /// Creates a selection action.
  ///
  /// - Parameters:
  ///   - id: A stable identifier.
  ///   - title: The menu title.
  ///   - systemImage: An optional SF Symbol name.
  ///   - clearsSelection: Clears the current text selection before the action runs.
  ///   - isAvailable: Decides from the UTF-16 range whether the menu or the accessibility
  ///     element shows the action. Without it, the action is always shown.
  ///   - handler: Receives the UTF-16 range of the selection or pressed attachment. A text
  ///     accessibility action supplies the range of the focused fragment.
  public init(
    id: String,
    title: String,
    systemImage: String? = nil,
    clearsSelection: Bool = false,
    isAvailable: (@MainActor @Sendable (Range<Int>) -> Bool)? = nil,
    handler: @escaping @MainActor @Sendable (Range<Int>) -> Void
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.clearsSelection = clearsSelection
    self.isAvailable = isAvailable
    self.handler = handler
  }

  @MainActor func isAvailable(for range: Range<Int>) -> Bool {
    isAvailable?(range) ?? true
  }
}

/// A one-time VoiceOver focus request in document UTF-16 coordinates.
@MainActor @Observable public final class TextAccessibilityFocus {
  public struct Request: Equatable {
    public let id = UUID()
    public let offset: Int
    public let startsAtSentence: Bool
  }

  public private(set) var request: Request?
  /// The source range of the text that has VoiceOver focus.
  private var focusedRange: Range<Int>?
  /// True after the focused text scrolls out of view, for example after a three-finger scroll.
  public private(set) var focusLeftView = false
  /// True while a focus request waits for its text to appear.
  public var hasPendingRequest: Bool { request != nil }
  /// True while VoiceOver focus is on a text fragment.
  public var hasFocusedText: Bool { focusedRange != nil }

  /// True when VoiceOver focus is on the text fragment that contains the offset.
  public func hasFocus(at offset: Int) -> Bool { focusedRange?.contains(offset) == true }
  /// Called when the user moves VoiceOver focus to text. A move from `focus(at:)` does not call it.
  @ObservationIgnored public var userFocusedText: (@MainActor (Range<Int>) -> Void)?
  /// The range that a request focused. Its focus change comes from the app, not from the user.
  @ObservationIgnored private var requestedRange: Range<Int>?

  public init() {}

  public func focus(at offset: Int, startsAtSentence: Bool = false) {
    focusLeftView = false
    request = Request(offset: offset, startsAtSentence: startsAtSentence)
  }

  public func requestWillFocus(_ range: Range<Int>) {
    requestedRange = range
  }

  public func focusChanged(_ range: Range<Int>, focused: Bool) {
    if focused {
      focusedRange = range
      focusLeftView = false
      if requestedRange == range {
        requestedRange = nil
      } else {
        userFocusedText?(range)
      }
    } else if focusedRange == range {
      focusedRange = nil
    }
  }

  func focusedTextLeftView(_ range: Range<Int>) {
    if focusedRange == range { focusLeftView = true }
  }

  public func cancel() {
    request = nil
  }
}

/// A Links rotor entry. The id is the source offset of a rotor target.
public struct TextLinksRotorEntry: Identifiable {
  public let id: Int
  public let title: String
  /// Called before VoiceOver moves to the entry, for example to show its text.
  public let prepare: @MainActor () -> Void

  public init(id: Int, title: String, prepare: @escaping @MainActor () -> Void) {
    self.id = id
    self.title = title
    self.prepare = prepare
  }
}

struct TextLinksRotor {
  let namespace: Namespace.ID
  let entries: [TextLinksRotorEntry]
}

/// Source offsets that VoiceOver rotor entries target, with the namespace of those entries.
struct TextRotorTargets {
  let namespace: Namespace.ID
  /// Sorted UTF-16 offsets. The id of each rotor entry is its offset.
  let offsets: [Int]

  func offset(in range: Range<Int>) -> Int? {
    var low = 0
    var high = offsets.count
    while low < high {
      let middle = (low + high) / 2
      if offsets[middle] < range.lowerBound { low = middle + 1 } else { high = middle }
    }
    return low < offsets.count && offsets[low] < range.upperBound ? offsets[low] : nil
  }
}

extension EnvironmentValues {
  @Entry var textRotorTargets: TextRotorTargets? = nil
  @Entry var textLinksRotor: TextLinksRotor? = nil
  @Entry var textAccessibilityFocus: TextAccessibilityFocus? = nil
  @Entry var pageInteractionRange: Range<Int>? = nil
  @Entry var textTapAction: TextTapAction? = nil
  @Entry var attachmentTapAction: TextTapAction? = nil
  @Entry var textSelectionActions: [TextSelectionAction] = []
  @Entry var attachmentContextMenuActions: [TextSelectionAction] = []
}

extension TextualNamespace where Base: View {
  /// Draws the decorations of a model behind the text of the structured text in this view.
  ///
  /// Pass `nil` to draw no decorations. Without a model, fragments do no decoration work.
  @MainActor public func textDecorations(_ model: TextDecorationModel?) -> some View {
    base.environment(\.textDecorationModel, model)
  }

  /// Limits Textual touch, selection, and accessibility interactions to the displayed page.
  /// Pass the page's document UTF-16 range. A paragraph that crosses the page edge retains its
  /// accessibility label. Pass `nil` to allow interaction with the full view.
  @MainActor public func pageInteractionRange(_ range: Range<Int>?) -> some View {
    base.environment(\.pageInteractionRange, range)
  }

  /// Directs VoiceOver to the text fragment that contains a requested source offset.
  @MainActor public func accessibilityFocus(_ model: TextAccessibilityFocus?) -> some View {
    base.environment(\.textAccessibilityFocus, model)
  }

  /// Marks the text fragment that contains each offset as the target of a VoiceOver rotor entry.
  ///
  /// The entry id is the offset, an `Int`. Create the entry with `AccessibilityRotorEntry(_:id:in:)`
  /// and the same namespace. A fragment targets only the first offset in its range.
  @MainActor public func accessibilityRotorTargets(
    _ offsets: [Int], in namespace: Namespace.ID
  ) -> some View {
    base.environment(
      \.textRotorTargets,
      offsets.isEmpty ? nil : TextRotorTargets(namespace: namespace, offsets: offsets.sorted()))
  }

  /// Gives each fragment that contains a link these Links rotor entries.
  ///
  /// VoiceOver adds a Links rotor for each fragment that contains a link. When a container also
  /// supplies a Links rotor, the rotor shows Links two times, and a fragment rotor that the
  /// container replaces lists only the links of that fragment. With the same entries on both,
  /// the rotor shows Links one time and lists the same links from every element.
  /// Create the container rotor entries with the same ids and namespace.
  @MainActor public func linksRotor(_ entries: [TextLinksRotorEntry], in namespace: Namespace.ID) -> some View {
    base.environment(\.textLinksRotor, entries.isEmpty ? nil : TextLinksRotor(namespace: namespace, entries: entries))
  }

  /// Calls an action when the user taps text or a standalone attachment.
  ///
  /// Links keep their own action. A tap while text is selected clears the selection and does
  /// not call the action. Taps outside text do not call the action.
  @MainActor public func onTextTap(
    perform action: @escaping @MainActor @Sendable (TextTap) -> Void
  ) -> some View {
    base.environment(\.textTapAction, TextTapAction(action))
  }

  /// Calls an action when the user taps an inline object attachment, such as an image in a line
  /// of text or a table cell.
  ///
  /// The action receives the source range of the attachment. Links keep their own action. A tap
  /// while text is selected clears the selection and does not call the action. Without this
  /// action, a tap on an inline object attachment does nothing. Standalone attachments report
  /// their taps through ``onTextTap(perform:)``.
  ///
  /// With `accessibilityActionName`, the text that contains an inline object attachment gets one
  /// accessibility action for each attachment that has a name. This includes an attachment in a
  /// link, which a tap does not report. The closure receives the source range of the attachment.
  /// The action calls `action` with the same range as a tap.
  @MainActor public func onAttachmentTap(
    accessibilityActionName: (@MainActor @Sendable (Range<Int>) -> String?)? = nil,
    perform action: @escaping @MainActor @Sendable (TextTap) -> Void
  ) -> some View {
    base.environment(
      \.attachmentTapAction,
      TextTapAction(accessibilityActionName: accessibilityActionName, handler: action)
    )
  }

  /// Adds actions to the edit menu of a text selection.
  ///
  /// The actions appear before the system actions, such as Copy. Each action receives the
  /// UTF-16 source range of the selection. The focused fragment also exposes the actions
  /// to accessibility services, using that fragment's source range.
  @MainActor public func textSelectionActions(_ actions: [TextSelectionAction]) -> some View {
    base.environment(\.textSelectionActions, actions)
  }

  /// Adds a menu for a long press on an object attachment in structured text on iOS.
  ///
  /// The action receives the exact UTF-16 source range of the attachment. The menu includes
  /// the actions available for that range. This applies to inline and standalone attachments,
  /// including attachments with a link.
  @MainActor public func attachmentContextMenuActions(_ actions: [TextSelectionAction]) -> some View {
    base.environment(\.attachmentContextMenuActions, actions)
  }

  /// Makes all structured text in this view share one selection.
  ///
  /// Use this modifier on a container of section views. A new selection in one section clears
  /// the selection in the others, and a tap in any section first clears an existing selection.
  @MainActor public func sharedTextSelection() -> some View {
    base.modifier(SharedTextSelection())
  }
}
