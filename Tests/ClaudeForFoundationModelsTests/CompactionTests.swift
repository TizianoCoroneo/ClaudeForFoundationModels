// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import ClaudeAPI
import Foundation
import FoundationModels
import Synchronization
import Testing

@testable import ClaudeForFoundationModels

@Suite struct CompactionTests {
  private static let compaction = ClaudeCompaction(
    triggerInputTokens: 100_000,
    instructions: "Keep every product ID."
  )

  /// The `context_management` and `anthropic-beta` of `request`.
  private func compactionSettings(of request: URLRequest?) throws -> (JSONValue?, String?) {
    let body = try #require(request?.httpBody)
    let json = try JSONDecoder().decode(JSONValue.self, from: body)
    return (json["context_management"] ?? nil, request?.value(forHTTPHeaderField: "anthropic-beta"))
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `every request carries the edit and the opt-in`() async throws {
    let transport = MockTransport(responses: [
      (200, turn([.text(["One."])])),
      (200, turn([.text(["Two."])])),
    ])
    let session = LanguageModelSession(
      model: StubbedClaudeModel(transport: transport, compaction: Self.compaction)
    )
    _ = try await session.respond(to: "hi")
    _ = try await session.respond(to: "again")

    #expect(transport.requests.count == 2)
    for request in transport.requests {
      let (management, beta) = try compactionSettings(of: request)
      #expect(
        management
          == [
            "edits": [
              [
                "type": "compact_20260112",
                "trigger": ["type": "input_tokens", "value": 100_000],
                "instructions": "Keep every product ID.",
              ]
            ]
          ]
      )
      #expect(beta == ContextManagement.compactionBetaHeader)
    }
  }

  // Without compaction, a request is sent exactly as before.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `without compaction nothing is sent for it`() async throws {
    let transport = MockTransport(body: turn([.text(["Hi."])]))
    let session = LanguageModelSession(model: StubbedClaudeModel(transport: transport))
    _ = try await session.respond(to: "hi")
    let (management, beta) = try compactionSettings(of: transport.lastRequest)
    #expect(management == nil)
    #expect(beta == nil)
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `the summary is kept for replay and never reaches the answer`() async throws {
    let session = LanguageModelSession(
      model: StubbedClaudeModel(
        transport: MockTransport(
          body: turn([.compaction("The user wants a lamp."), .text(["Here are three."])])
        ),
        compaction: Self.compaction
      )
    )
    let response = try await session.respond(to: "lamps?")

    #expect(response.content == "Here are three.")
    let entry = try #require(responseEntries(in: session.transcript).last)
    let texts = entry.segments.compactMap { segment -> String? in
      if case .text(let text) = segment { text.content } else { nil }
    }
    #expect(texts == ["Here are three."])
    #expect(
      recordedBlocks(in: session.transcript).first
        == ["type": "compaction", "content": "The user wants a lamp."]
    )
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a summary goes back on the next turn where it was sent`() async throws {
    let transport = MockTransport(responses: [
      (200, turn([.compaction("Summary."), .text(["First."])])),
      (200, turn([.text(["Second."])])),
    ])
    let session = LanguageModelSession(
      model: StubbedClaudeModel(transport: transport, compaction: Self.compaction)
    )
    _ = try await session.respond(to: "hi")
    _ = try await session.respond(to: "more")

    let replayed = try replayedAssistantContent(in: transport)
    #expect(replayed.count == 1)
    #expect(replayed.first?.map { $0["type"] ?? nil } == ["compaction", "text"])
    #expect(replayed.first?.first?["content"] == "Summary.")
  }

  // The summary can come in a turn that calls a tool and writes no text, so
  // the response entry holds nothing but the summary's record.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a summary in a tool-calling turn goes back with the tool result`() async throws {
    let transport = MockTransport(responses: [
      (
        200,
        turn(
          [.compaction("Summary."), .toolUse(id: "toolu_1", name: "ping")],
          stopReason: "tool_use"
        )
      ),
      (200, turn([.text(["Done."])])),
    ])
    let session = LanguageModelSession(
      model: StubbedClaudeModel(transport: transport, compaction: Self.compaction),
      tools: [PingTool()]
    )
    let response = try await session.respond(to: "ping")

    #expect(response.content == "Done.")
    #expect(transport.requests.count == 2)
    let replayed = try replayedAssistantContent(in: transport)
    #expect(replayed.first?.map { $0["type"] ?? nil } == ["compaction", "tool_use"])
  }

  // A summary in the transcript makes every later request opt in, even from a
  // model without compaction: the API rejects the summary otherwise.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a replayed summary opts in even with compaction off`() async throws {
    let first = LanguageModelSession(
      model: StubbedClaudeModel(
        transport: MockTransport(body: turn([.compaction("Summary."), .text(["First."])])),
        compaction: Self.compaction
      )
    )
    _ = try await first.respond(to: "hi")

    let transport = MockTransport(body: turn([.text(["Second."])]))
    let resumed = LanguageModelSession(
      model: StubbedClaudeModel(transport: transport),
      transcript: first.transcript
    )
    _ = try await resumed.respond(to: "more")

    let (management, beta) = try compactionSettings(of: transport.lastRequest)
    #expect(management == ["edits": [["type": "compact_20260112"]]])
    #expect(beta == ContextManagement.compactionBetaHeader)
  }

  // Writing the summary is a sampling step of its own, which the top-level
  // counts leave out.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `usage counts the summarizing step`() async throws {
    let body = sseBody([
      [
        "event: message_start",
        #"data: {"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant","content":[],"model":"claude-sonnet-5","usage":{"input_tokens":20,"output_tokens":1}}}"#,
      ],
      [
        "event: content_block_start",
        #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
      ],
      [
        "event: content_block_delta",
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#,
      ],
      ["event: content_block_stop", #"data: {"type":"content_block_stop","index":0}"#],
      [
        "event: message_delta",
        #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"input_tokens":20,"output_tokens":5,"iterations":[{"type":"compaction","input_tokens":1000,"cache_read_input_tokens":500,"output_tokens":200},{"type":"message","input_tokens":20,"cache_creation_input_tokens":30,"output_tokens":5}]}}"#,
      ],
      ["event: message_stop", #"data: {"type":"message_stop"}"#],
    ])
    let session = LanguageModelSession(
      model: StubbedClaudeModel(transport: MockTransport(body: body), compaction: Self.compaction)
    )
    _ = try await session.respond(to: "hi")

    #expect(session.usage.input.totalTokenCount == 1_550)
    #expect(session.usage.input.cachedTokenCount == 500)
    #expect(session.usage.output.totalTokenCount == 205)
  }
}

@available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
private final class PingTool: Tool {
  let name = "ping"
  let description = "Pings."

  @Generable
  struct Arguments {}

  func call(arguments: Arguments) async throws -> String { "Pong" }
}
