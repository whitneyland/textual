import SwiftUI

extension StructuredText {
  /// A decorative break before or after source text, with no character range of its own.
  public struct SceneBreak: Hashable, Identifiable, Sendable {
    public let id: Int
    public let parentIdentity: Int?
    public let layout: AttributeScopes.TextualAttributes.ParagraphLayout
    public let width: CGFloat?
    public let height: CGFloat
    public let topBorder: CGFloat
    public let bottomBorder: CGFloat

    public init(
      id: Int,
      parentIdentity: Int?,
      layout: AttributeScopes.TextualAttributes.ParagraphLayout,
      width: CGFloat?,
      height: CGFloat,
      topBorder: CGFloat,
      bottomBorder: CGFloat
    ) {
      self.id = id
      self.parentIdentity = parentIdentity
      self.layout = layout
      self.width = width
      self.height = height
      self.topBorder = topBorder
      self.bottomBorder = bottomBorder
    }
  }

  /// Stores scene breaks on the one adjacent source character on either side.
  public struct SceneBreaks: Hashable, Sendable {
    public let before: [SceneBreak]
    public let after: [SceneBreak]

    public init(before: [SceneBreak], after: [SceneBreak]) {
      self.before = before
      self.after = after
    }
  }

  public enum SceneBreaksAttribute: AttributedStringKey {
    public typealias Value = SceneBreaks
    public static let name = "Textual.SceneBreaks"
  }

  struct SceneBreakView: View {
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.textualSourceOffset) private var sourceOffset
    let scene: SceneBreak
    let sourceIndex: Int
    let followsSource: Bool

    var body: some View {
      let left = scene.layout.marginLeft ?? 0
      let right = scene.layout.marginRight ?? 0
      let boundary = sourceIndex + sourceOffset
      VStack(spacing: 0) {
        if scene.topBorder > 0 {
          Rectangle().fill(.secondary).frame(height: scene.topBorder)
        }
        Color.clear.frame(height: scene.height)
        if scene.bottomBorder > 0 {
          Rectangle().fill(.secondary).frame(height: scene.bottomBorder)
        }
      }
      .frame(width: scene.width)
      .frame(maxWidth: .infinity)
      .padding(.leading, layoutDirection == .leftToRight ? left : right)
      .padding(.trailing, layoutDirection == .leftToRight ? right : left)
      .padding(.top, scene.layout.paddingTop)
      .padding(.bottom, scene.layout.paddingBottom)
      .textual.blockSpacing(.init(top: scene.layout.marginTop, bottom: scene.layout.marginBottom))
      .modifier(TextBreakBounds(
        sourceRange: boundary..<boundary, kind: .separator, followsSource: followsSource
      ))
      .accessibilityHidden(true)
      .allowsHitTesting(false)
    }
  }
}
