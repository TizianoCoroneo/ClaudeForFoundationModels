// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Server-side compaction of long conversations.
///
/// Every request of a session sends the whole conversation, so a long one
/// costs more on each turn and can outgrow the context window. With
/// compaction, once a request's prompt reaches ``triggerInputTokens``, Claude
/// first summarizes the conversation so far, then answers from the summary:
///
/// ```swift
/// ClaudeLanguageModel(
///   name: .opus5_5,
///   auth: auth,
///   compaction: ClaudeCompaction(
///     triggerInputTokens: 100_000,
///     instructions: "Keep every product ID the user asked about. …"
///   )
/// )
/// ```
///
/// The summary comes back as a `compaction` block at the start of the
/// response. Like the other blocks the API needs back, it is kept on the
/// transcript (under the reserved `claude.content` metadata key) and replayed
/// on later requests, which the API then reads from the summary on. The
/// transcript itself keeps every entry, so your app can still show the whole
/// conversation. The summary never reaches the response's text.
///
/// Writing the summary is one more sampling step, billed like any other: it
/// reads the whole prompt and writes the summary. The usage the framework
/// reports includes it.
///
/// A session whose transcript holds a summary sends the compaction opt-in on
/// every request, even from a model without compaction set, since the API
/// rejects a summary without it. That model compacts at the API's default
/// threshold.
public struct ClaudeCompaction: Sendable, Hashable {
  /// The prompt size, in input tokens, at which Claude summarizes the
  /// conversation. `nil` leaves it to the API (150,000). The API accepts no
  /// less than 50,000.
  public var triggerInputTokens: Int?
  /// The prompt Claude summarizes with, replacing the API's own. Say what
  /// the summary must keep, such as identifiers your tools take: the model
  /// knows the earlier conversation only through it afterward. When the
  /// request has tools, end with an instruction not to call them while
  /// summarizing, for example "Do not call any tools while writing this
  /// summary; respond with text only." A summarizing step that calls a tool
  /// writes no summary.
  public var instructions: String?

  /// The least ``triggerInputTokens`` the API accepts.
  public static let minimumTriggerInputTokens = 50_000

  public init(triggerInputTokens: Int? = nil, instructions: String? = nil) {
    if let triggerInputTokens {
      precondition(
        triggerInputTokens >= Self.minimumTriggerInputTokens,
        "Compaction triggers at \(Self.minimumTriggerInputTokens) input tokens or more"
      )
    }
    self.triggerInputTokens = triggerInputTokens
    self.instructions = instructions
  }
}
