import SwiftUI

extension AttributeScopes {
  /// Attributes used by Textual when parsing and rendering markup.
  public struct TextualAttributes: AttributeScope {
    /// Stores an attachment value in attributed content.
    public enum AttachmentAttribute: AttributedStringKey {
      public typealias Value = AnyAttachment
      public static let name = "Textual.Attachment"
    }

    /// Stores a URL for a custom emoji placeholder.
    ///
    /// Textual uses this attribute as an intermediate representation before resolving emoji into
    /// an attachment.
    public enum EmojiURLAttribute: AttributedStringKey {
      public typealias Value = URL
      public static let name = "Textual.EmojiURL"
    }

    /// Aligns a complete paragraph or heading within its text column.
    public enum ParagraphAlignment: String, Codable, Sendable {
      case left, center, right, start, end
    }

    /// Stores the alignment of a paragraph or heading on its first run.
    public enum ParagraphAlignmentAttribute: AttributedStringKey {
      public typealias Value = ParagraphAlignment
      public static let name = "Textual.ParagraphAlignment"
    }

    /// Paragraph and heading margins, vertical padding, and first-line indentation, in points.
    public struct ParagraphLayout: Hashable, Sendable {
      public let marginTop: CGFloat?
      public let marginBottom: CGFloat?
      public let marginLeft: CGFloat?
      public let marginRight: CGFloat?
      public let firstLineIndent: CGFloat?
      public let paddingTop: CGFloat
      public let paddingBottom: CGFloat

      /// Pass nil for each value that uses the surrounding style.
      public init(
        marginTop: CGFloat? = nil,
        marginBottom: CGFloat? = nil,
        marginLeft: CGFloat? = nil,
        marginRight: CGFloat? = nil,
        firstLineIndent: CGFloat? = nil,
        paddingTop: CGFloat = 0,
        paddingBottom: CGFloat = 0
      ) {
        self.marginTop = marginTop
        self.marginBottom = marginBottom
        self.marginLeft = marginLeft
        self.marginRight = marginRight
        self.firstLineIndent = firstLineIndent
        self.paddingTop = paddingTop
        self.paddingBottom = paddingBottom
      }
    }

    /// Stores the layout of a paragraph or heading on its first run.
    public enum ParagraphLayoutAttribute: AttributedStringKey {
      public typealias Value = ParagraphLayout
      public static let name = "Textual.ParagraphLayout"
    }

    /// Relative typography that uses the current text environment.
    public struct InlineTypography: Codable, Hashable, Sendable {
      public enum SmallCaps: String, Codable, Sendable {
        case lowercase, all
      }

      public let sizeScale: Double
      public let smallCaps: SmallCaps?
      public let monospaced: Bool?
      /// Baseline offset in em units of the base font.
      public let baselineOffset: Double?
      public let underline: Bool?
      public let tabularDigits: Bool?
      /// True for text that the page does not show. The text keeps its place in the source,
      /// so selection, search, and speech include it.
      public let hidden: Bool?
      /// True for text that the page shows in uppercase. The source keeps its characters,
      /// so selection, Copy, search, and speech use them.
      public let uppercase: Bool?

      /// A nil `monospaced` value uses the face chosen by the inline style.
      public init(
        sizeScale: Double = 1,
        smallCaps: SmallCaps? = nil,
        monospaced: Bool? = nil,
        baselineOffset: Double? = nil,
        underline: Bool? = nil,
        tabularDigits: Bool? = nil,
        hidden: Bool? = nil,
        uppercase: Bool? = nil
      ) {
        self.sizeScale = sizeScale
        self.smallCaps = smallCaps
        self.monospaced = monospaced
        self.baselineOffset = baselineOffset
        self.underline = underline
        self.tabularDigits = tabularDigits
        self.hidden = hidden
        self.uppercase = uppercase
      }
    }

    public enum InlineTypographyAttribute: CodableAttributedStringKey {
      public typealias Value = InlineTypography
      public static let name = "Textual.InlineTypography"
    }

    /// Stores the presentation intent identities of list items with hidden markers.
    public enum HiddenListMarkerIdentitiesAttribute: CodableAttributedStringKey {
      public typealias Value = [Int]
      public static let name = "Textual.HiddenListMarkerIdentities"
    }

    /// A marker type that a document gives to one list item.
    public enum ListMarkerType: String, Codable, Sendable {
      case decimal, lowerAlpha, upperAlpha, lowerRoman, upperRoman
      case disc, circle, square
    }

    /// Stores the marker types of list items by presentation intent identity.
    ///
    /// An item with no entry uses the marker of the environment.
    public enum ListMarkerTypesAttribute: CodableAttributedStringKey {
      public typealias Value = [Int: ListMarkerType]
      public static let name = "Textual.ListMarkerTypes"
    }

    public enum DescriptionListRole: String, Codable, Sendable {
      case term, value
    }

    /// Marks a paragraph as a term or value in a description list.
    public enum DescriptionListRoleAttribute: CodableAttributedStringKey {
      public typealias Value = DescriptionListRole
      public static let name = "Textual.DescriptionListRole"
    }

    /// Stores the number of leading indentation levels for a description list paragraph.
    public enum DescriptionListDepthAttribute: CodableAttributedStringKey {
      public typealias Value = Int
      public static let name = "Textual.DescriptionListDepth"
    }

    /// Stores the absolute description list depth of enclosing block containers by intent identity.
    public enum DescriptionListBlockDepthsAttribute: CodableAttributedStringKey {
      public typealias Value = [Int: Int]
      public static let name = "Textual.DescriptionListBlockDepths"
    }

    public let paragraphAlignment: ParagraphAlignmentAttribute
    public let paragraphLayout: ParagraphLayoutAttribute
    public let inlineTypography: InlineTypographyAttribute
    public let hiddenListMarkerIdentities: HiddenListMarkerIdentitiesAttribute
    public let listMarkerTypes: ListMarkerTypesAttribute
    public let descriptionListRole: DescriptionListRoleAttribute
    public let descriptionListDepth: DescriptionListDepthAttribute
    public let descriptionListBlockDepths: DescriptionListBlockDepthsAttribute

    /// A property for accessing an attachment attribute.
    public let attachment: AttachmentAttribute

    /// A property for accessing an emoji URL attribute.
    public let emojiURL: EmojiURLAttribute

    public let foundation: AttributeScopes.FoundationAttributes
  }

  /// The Textual attribute scope.
  public var textual: TextualAttributes.Type {
    TextualAttributes.self
  }
}

extension AttributeDynamicLookup {
  /// Provides dynamic member lookup for Textual attributes.
  public subscript<T: AttributedStringKey>(
    dynamicMember keyPath: KeyPath<AttributeScopes.TextualAttributes, T>
  ) -> T {
    return self[T.self]
  }
}
