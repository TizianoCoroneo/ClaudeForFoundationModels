// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import ClaudeAPI
import Foundation
import FoundationModels
import Testing

@testable import ClaudeForFoundationModels

@Suite struct ToolOutputOmissionTests {
  /// The text of the tool result `output` becomes, sent as a tool's
  /// structured output.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  private func toolResultText(
    of output: GeneratedContent,
    _ sourceLocation: SourceLocation = #_sourceLocation
  ) throws -> String? {
    let transcript = Transcript(entries: [
      .prompt(.init(segments: [.text(.init(content: "Find a lamp"))])),
      .toolCalls(
        .init([
          .init(id: "call_1", toolName: "search", arguments: try GeneratedContent(json: "{}"))
        ])
      ),
      .toolOutput(
        .init(
          id: "call_1",
          toolName: "search",
          segments: [.structure(.init(source: "search", content: output))]
        )
      ),
    ])
    let built = try RequestBuilder.build(from: .make(transcript: transcript), model: .sonnet4_6)
    guard let last = built.request.messages.last,
      case .toolResult(_, let content, _)? = last.content.first,
      case .text(let text)? = content.first
    else {
      Issue.record(
        "expected a text tool result, got \(built.request.messages)",
        sourceLocation: sourceLocation
      )
      return nil
    }
    return text
  }

  // A conversation saved before a tool adopted the marker has to replay as
  // it was sent, or it loses its prompt cache.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `output without a marker goes byte for byte as before`() throws {
    let output = GeneratedContent(properties: [
      "products": GeneratedContent(elements: [
        GeneratedContent(properties: ["id": "1", "imageURL": "https://img/1.jpg", "tags": ["a"]])
      ]),
      "total": 1,
    ])
    #expect(try toolResultText(of: output) == output.jsonString)
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `marked keys leave the result at any depth, the marker with them`() throws {
    let output = GeneratedContent(properties: [
      "products": GeneratedContent(elements: [
        GeneratedContent(properties: [
          "id": "1",
          "imageURL": "https://img/1.jpg",
          "seller": GeneratedContent(properties: ["name": "S", "avatarURL": "https://img/s.jpg"]),
        ]),
        GeneratedContent(properties: ["id": "2", "imageURL": "https://img/2.jpg"]),
      ]),
      "imageURL": "https://img/top.jpg",
      "total": 2,
      "_omit": ["imageURL", "avatarURL"],
    ])
    #expect(
      try toolResultText(of: output)
        == #"{"products": [{"id": "1", "seller": {"name": "S"}}, {"id": "2"}], "total": 2}"#
    )
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a malformed marker still stays out`() throws {
    let output = GeneratedContent(properties: ["id": "1", "_omit": "imageURL"])
    #expect(try toolResultText(of: output) == #"{"id": "1"}"#)
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `the transcript keeps the whole output`() throws {
    let output = GeneratedContent(properties: ["id": "1", "imageURL": "u"])
      .claudeOmitting(["imageURL"])
    let transcript = Transcript(entries: [
      .toolOutput(
        .init(
          id: "call_1",
          toolName: "search",
          segments: [.structure(.init(source: "search", content: output))]
        )
      )
    ])
    _ = try RequestBuilder.build(from: .make(transcript: transcript), model: .sonnet4_6)
    guard case .toolOutput(let entry)? = transcript.last,
      case .structure(let segment)? = entry.segments.first,
      case .structure(let properties, _) = segment.content.kind
    else {
      Issue.record("expected the structured output back")
      return
    }
    #expect(properties["imageURL"] == GeneratedContent(kind: .string("u")))
  }

  // Only a tool's output carries fields for the app alone. A prompt is the
  // user's own words.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a prompt's structure goes untouched`() throws {
    let content = GeneratedContent(properties: ["id": "1", "_omit": ["id"]])
    let transcript = Transcript(entries: [
      .prompt(.init(segments: [.structure(.init(source: "note", content: content))]))
    ])
    let built = try RequestBuilder.build(from: .make(transcript: transcript), model: .sonnet4_6)
    #expect(built.request.messages.first?.content == [.text(content.jsonString)])
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `claudeOmitting appends the marker and merges repeated calls`() throws {
    let output = GeneratedContent(properties: ["id": "1", "imageURL": "u", "link": "l"])
      .claudeOmitting(["imageURL"])
      .claudeOmitting(["link", "imageURL"])
    #expect(
      output.jsonString
        == #"{"id": "1", "imageURL": "u", "link": "l", "_omit": ["imageURL", "link"]}"#
    )
    #expect(try toolResultText(of: output) == #"{"id": "1"}"#)
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `claudeOmitting leaves anything but an object alone`() throws {
    let list = try GeneratedContent(json: #"[{"imageURL":"u"}]"#)
    #expect(list.claudeOmitting(["imageURL"]) == list)
  }

  // A nil optional of a `@Generable` type is left out of its content rather
  // than written as null, so there is nothing of it to omit.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a nil optional is absent, not null`() throws {
    let card = Card(id: "1", imageURL: nil)
    #expect(card.generatedContent.jsonString == #"{"id": "1"}"#)
    #expect(
      try toolResultText(of: card.generatedContent.claudeOmitting(["imageURL"])) == #"{"id": "1"}"#
    )
  }
}

@available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
@Generable private struct Card {
  var id: String
  var imageURL: String?
}
