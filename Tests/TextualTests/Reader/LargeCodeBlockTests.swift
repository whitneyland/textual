#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import Foundation
  import Observation
  import SwiftUI
  import Testing
  @testable import Textual

  @Suite(.closesRenderedWindows)
  @MainActor
  struct LargeCodeBlockTests {
    @Test func sectionsKeepCodeCharactersAndPositions() throws {
      let code = (0..<200).map { "let value\($0) = \"👍🏽 cafe\u{301}\" // مرحبا" }.joined(separator: "\n")
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: "```swift\n" + code + "\n```")
      #expect(document.structuredTextSections(targetLength: 80).count == 1)
      let sections = document.structuredTextSections(targetLength: 80, largeCodeBlockLineThreshold: 4)
      #expect(sections.count > 10)
      #expect(sections.first?.continuesCode == false)
      #expect(sections.dropFirst().allSatisfy { $0.continuesCode })
      #expect(sections.map { String($0.content.characters) }.joined() == String(document.characters))
      var offset = 0
      for section in sections {
        #expect(section.sourceRange.lowerBound == offset)
        #expect(section.sourceRange.count == String(section.content.characters).utf16.count)
        let layout = try #require(section.content[LargeCodeBlockAttribute.self])
        #expect(layout.source == String(document.characters))
        #expect(layout.range == section.sourceRange)
        offset = section.sourceRange.upperBound
      }
      #expect(offset == String(document.characters).utf16.count)
      #expect(sections.first?.content[LargeCodeBlockAttribute.self]?.isFirst == true)
      #expect(sections.last?.content[LargeCodeBlockAttribute.self]?.isLast == true)
    }

    @Test func renderedSectionsKeepUnicodeSourcePositions() async throws {
      let code = Array(repeating: "let text = \"👍🏽 cafe\u{301} مرحبا\"", count: 84).joined(separator: "\n")
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: "```swift\n" + code + "\n```")
      let sections = document.structuredTextSections(targetLength: 180, largeCodeBlockLineThreshold: 4)
      let layouts = try await RenderedLayouts.capture(
        VStack(spacing: 0) {
          ForEach(sections) { StructuredText(section: $0) }
        }
        .textual.sharedCodeBlockScrolling()
        .textual.textSelection(.enabled)
        .textual.overflowMode(.wrap)
        .frame(width: 375)
      )
      #expect(layouts.count == sections.count)
      let source = NSString(string: String(document.characters))
      for layout in layouts {
        let map = try #require(layout.sourceMap)
        #expect(map.segments.allSatisfy { $0.isIdentity })
        let rendered = layout.attributedString.string as NSString
        for segment in map.segments {
          #expect(rendered.substring(with: NSRange(segment.layout))
                  == source.substring(with: NSRange(segment.source)))
        }
      }
    }

    @MainActor final class TokenChange {
      var changed = false
    }

    @Test func reappearingCodeKeepsCompletedTokens() async {
      let text = AttributedString("let value = 7")
      let content = text[text.startIndex..<text.endIndex]
      let model = HighlightedTextFragment.Model()
      await model.tokenize(content: content, languageHint: "swift")
      #expect(model.tokens.contains { $0.type.rawValue == "keyword" })
      let signal = TokenChange()
      withObservationTracking {
        _ = model.tokens
      } onChange: {
        Task { @MainActor in signal.changed = true }
      }
      await model.tokenize(content: content, languageHint: "swift")
      await Task.yield()
      #expect(!signal.changed)
    }

    @Test func closingContainerIncludesEveryReusedBlockScope() {
      let coordinator = CodeBlockScrollCoordinator()
      let first = LargeCodeBlockLayout(source: "let x = 1", identity: 7, scope: UUID(), range: 0..<9)
      let second = LargeCodeBlockLayout(source: "let x = 1", identity: 7, scope: UUID(), range: 0..<9)
      _ = coordinator.state(for: first)
      _ = coordinator.state(for: second)
      _ = coordinator.state(for: first)
      #expect(coordinator.takeTokenScopes() == Set([first.scope, second.scope]))
      #expect(coordinator.takeTokenScopes().isEmpty)
    }

    @Test func canceledTokenRequestsDoNotPopulateCaches() async throws {
      let tokenizer = try #require(CodeTokenizer.shared)
      let task = Task { await tokenizer.tokenize(code: "let value = 7", language: "swift", scope: UUID()) }
      task.cancel()
      let result = await task.value
      #expect(result.isEmpty)
    }

    @Test func mathCodeBlockStaysWhole() throws {
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: "```math\na\nb\nc\n```")
      #expect(document.structuredTextSections(targetLength: 1, largeCodeBlockLineThreshold: 1).count == 1)
    }

    @Test func continuationCopiesTheWholeCodeBlock() throws {
      let code = (0..<30).map { "let value\($0) = \($0)" }.joined(separator: "\n")
      let document = try AttributedStringMarkdownParser.markdown().attributedString(for: "```swift\n" + code + "\n```")
      let sections = document.structuredTextSections(targetLength: 80, largeCodeBlockLineThreshold: 4)
      let section = sections[sections.count / 2]
      let layout = try #require(section.content[LargeCodeBlockAttribute.self])
      let proxy = StructuredText.CodeBlockProxy(
        section.content[section.content.startIndex..<section.content.endIndex], fullSource: layout.source)
      #expect(Formatter(proxy.completeContent).plainText() == code)
    }

    @Test func tokenizationKeepsMultilineContextAcrossSections() async throws {
      let code = "/* start\n👍🏽 cafe\u{301} inside comment\nend */\nlet value = 2"
      let split = (code as NSString).range(of: "inside").location
      let tokenizer = try #require(CodeTokenizer.shared)
      let scope = UUID()
      let first = await tokenizer.tokenize(code: code, language: "swift", range: 0..<split, scope: scope)
      let last = await tokenizer.tokenize(code: code, language: "swift", range: split..<code.utf16.count, scope: scope)
      #expect((first + last).map(\.content).joined() == code)
      #expect(last.first?.type.rawValue == "comment")
    }
  }
#endif
