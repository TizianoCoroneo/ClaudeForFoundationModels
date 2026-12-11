// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import ClaudeAPI
import Foundation
import FoundationModels
import Testing

@testable import ClaudeForFoundationModels

/// Against the real API, so opt-in: every run spends money. Set
/// `CLAUDE_LIVE_API_KEY`, and optionally `CLAUDE_LIVE_BASE_URL` (a proxy that
/// speaks the Messages API; the API's own by default) and `CLAUDE_LIVE_MODEL`
/// (the model id to send; Claude Opus 5.5's by default).
private enum Live {
  static let environment = ProcessInfo.processInfo.environment
  static let key = environment["CLAUDE_LIVE_API_KEY"].flatMap { $0.isEmpty ? nil : $0 }

  static var client: ClaudeClient {
    let baseURL = environment["CLAUDE_LIVE_BASE_URL"].flatMap(URL.init(string:))
    return ClaudeClient(
      configuration: .init(
        auth: .apiKey(key ?? ""),
        baseURL: baseURL ?? URL(string: "https://api.anthropic.com")!
      )
    )
  }

  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  static var model: ClaudeModel {
    ClaudeModel(
      id: environment["CLAUDE_LIVE_MODEL"] ?? ClaudeModel.opus5_5.id,
      capabilities: ClaudeModel.opus5_5.capabilities
    )
  }
}

/// Two sessions with the same instructions and tools and different first
/// questions, the second asked right after the first answered.
@Suite(
  .serialized,
  .enabled(if: Live.key != nil, "Set CLAUDE_LIVE_API_KEY to run against the real API")
)
struct LiveCacheTests {
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `a new session reads the instructions and tools from the cache`() async throws {
    let run = UUID().uuidString
    let first = try await Self.usage(
      asking: "Reply with the word one.",
      run: run,
      marksSystem: true
    )
    let second = try await Self.usage(
      asking: "Reply with the word two.",
      run: run,
      marksSystem: true
    )
    print("With the system breakpoint. First: \(first). Second: \(second).")

    // The first writes the prefix; the second reads the instructions and tools
    // back, and writes only its own question.
    #expect((first.cacheReadInputTokens ?? 0) == 0)
    #expect((first.cacheCreationInputTokens ?? 0) > 1_000)
    #expect((second.cacheReadInputTokens ?? 0) > 1_000)
    #expect((second.cacheCreationInputTokens ?? 0) < (first.cacheCreationInputTokens ?? 0) / 2)
  }

  /// As before the system breakpoint: the only one sits after the question,
  /// so the second session writes everything again.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  @Test func `with only the request-level breakpoint, a new session writes everything again`()
    async throws
  {
    let run = UUID().uuidString
    let first = try await Self.usage(
      asking: "Reply with the word one.",
      run: run,
      marksSystem: false
    )
    let second = try await Self.usage(
      asking: "Reply with the word two.",
      run: run,
      marksSystem: false
    )
    print("Request-level breakpoint only. First: \(first). Second: \(second).")

    #expect((second.cacheReadInputTokens ?? 0) == 0)
    #expect((second.cacheCreationInputTokens ?? 0) > 1_000)
  }

  /// One session's first request, built as the package builds it.
  @available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
  static func usage(asking question: String, run: String, marksSystem: Bool) async throws -> Usage {
    let transcript = Transcript(entries: [
      .instructions(
        .init(segments: [.text(.init(content: instructions(run: run)))], toolDefinitions: [])
      ),
      .prompt(.init(segments: [.text(.init(content: question))])),
    ])
    let request = LanguageModelExecutorGenerationRequest.make(
      transcript: transcript,
      enabledTools: [
        .init(
          name: "getWeather",
          description: "Returns the weather for a city.",
          parameters: WeatherArgs.generationSchema
        )
      ],
      generationOptions: GenerationOptions(maximumResponseTokens: 2_048)
    )
    var built = try RequestBuilder.build(from: request, model: Live.model).request
    if !marksSystem { built.systemCacheControl = nil }
    return try await Live.client.send(built).usage
  }

  /// Long enough to cache on any model (the minimum is at most 4,096
  /// tokens), and unique to the run, so no earlier run's entry answers it.
  static func instructions(run: String) -> String {
    let rules = (1...300)
      .map { n in
        "Rule \(n): when the user mentions the number \(n), answer in one short sentence that repeats it."
      }
    return (["Run \(run). You are a terse assistant."] + rules).joined(separator: "\n")
  }
}

@available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
@Generable
private struct WeatherArgs {
  var city: String
}
