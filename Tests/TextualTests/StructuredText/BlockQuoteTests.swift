#if os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import Testing
  import SnapshotTesting

  @testable import Textual

  @Suite(.closesRenderedWindows)
  @MainActor
  struct BlockQuoteSpacingTests {
    @Test func authoredInteriorMarginsStayInsideTheQuote() async throws {
      let quote = PresentationIntent(.blockQuote, identity: 1)
      let labels = ["Before", "Opening", "Middle", "Closing", "After"]

      func frames(interiorMargin: CGFloat) async throws -> [CGRect] {
        var content = AttributedString()
        for (index, label) in labels.enumerated() {
          var paragraph = AttributedString(label)
          let inQuote = (1...3).contains(index)
          paragraph.presentationIntent = PresentationIntent(
            .paragraph, identity: index + 2, parent: inQuote ? quote : nil)
          if index == 2 {
            paragraph.textual.paragraphLayout = .init(
              marginTop: interiorMargin, marginBottom: interiorMargin)
          }
          content.append(paragraph)
        }
        let layouts = try await RenderedLayouts.capture(
          StructuredText(parsed: content).textual.blockQuoteStyle(.gitHub))
        return try labels.map { label in
          try #require(layouts.first { $0.attributedString.string == label }).frame
        }
      }

      func gap(_ frames: [CGRect], at index: Int) -> CGFloat {
        frames[index + 1].minY - frames[index].maxY
      }

      let narrow = try await frames(interiorMargin: 60)
      let wide = try await frames(interiorMargin: 120)
      #expect(abs(gap(wide, at: 0) - gap(narrow, at: 0)) <= 1)
      #expect(abs(gap(wide, at: 1) - gap(narrow, at: 1) - 60) <= 1)
      #expect(abs(gap(wide, at: 2) - gap(narrow, at: 2) - 60) <= 1)
      #expect(abs(gap(wide, at: 3) - gap(narrow, at: 3)) <= 1)
    }
  }

  extension StructuredText {
    @MainActor
    struct BlockQuoteTests {
      private struct IndentationLevelBlockQuoteStyle: BlockQuoteStyle {
        private let colors: [Color]

        init(colors: Color...) {
          self.colors = colors
        }

        func makeBody(configuration: Configuration) -> some View {
          DefaultBlockQuoteStyle(
            backgroundColor: .init(
              colors[(configuration.indentationLevel - 1) % colors.count]
            ),
            borderColor: .init(.secondary)
          )
          .makeBody(configuration: configuration)
        }
      }

      private let layout = SwiftUISnapshotLayout.device(config: .iPhone8)

      @Test func defaultStyle() {
        let view = StructuredText(
          markdown: """
            > “Well, art is art, isn't it? Still,
            > on the other hand, water is water!
            > And east is east and west is west and
            > if you take cranberries and stew them
            > like applesauce they taste much more
            > like prunes than rhubarb does. Now,
            > uh... now you tell me what you
            > know.”
            > > “I sent the club a wire stating,
            > > **PLEASE ACCEPT MY RESIGNATION. I DON'T
            > > WANT TO BELONG TO ANY CLUB THAT WILL ACCEPT ME AS A MEMBER**.”
            > > > “Outside of a dog, a book is man's best friend. Inside of a
            > > > dog it's too dark to read.”

            ― Groucho Marx                    
            """
        )
        .background(Color.guide)
        .padding(.horizontal)

        assertSnapshot(of: view, as: .textualImage(layout: layout))
      }

      @Test func indentationLevel() {
        let view = StructuredText(
          markdown: """
            > “Well, art is art, isn't it? Still,
            > on the other hand, water is water!
            > And east is east and west is west and
            > if you take cranberries and stew them
            > like applesauce they taste much more
            > like prunes than rhubarb does. Now,
            > uh... now you tell me what you
            > know.”
            > > “I sent the club a wire stating,
            > > **PLEASE ACCEPT MY RESIGNATION. I DON'T
            > > WANT TO BELONG TO ANY CLUB THAT WILL ACCEPT ME AS A MEMBER**.”
            > > > “Outside of a dog, a book is man's best friend. Inside of a
            > > > dog it's too dark to read.”

            ― Groucho Marx                    
            """
        )
        .background(Color.guide)
        .padding(.horizontal)
        .textual.blockQuoteStyle(IndentationLevelBlockQuoteStyle(colors: .green, .mint, .teal))

        assertSnapshot(of: view, as: .textualImage(layout: layout))
      }
    }
  }
#endif
