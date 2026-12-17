// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// `context_management`: edits the API makes to the conversation before the
/// model reads it. The request needs the ``ContextManagement/compactionBetaHeader``
/// opt-in.
package struct ContextManagement: Sendable, Hashable, Codable {
  package var edits: [Edit]

  package init(edits: [Edit]) { self.edits = edits }

  /// The `anthropic-beta` value that enables ``Edit/compact(triggerInputTokens:instructions:)``.
  /// A `compaction` block parses only under it, and only on a request that
  /// also carries the edit: without the edit, a request that replays one
  /// fails.
  package static let compactionBetaHeader = "compact-2026-01-12"

  package enum Edit: Sendable, Hashable, Codable {
    /// Server-side compaction (`compact_20260112`). Once the prompt reaches
    /// `triggerInputTokens` (the API's default, 150,000, when `nil`), the
    /// model summarizes the conversation so far into a `compaction` block at
    /// the start of its response, and every later request that sends the
    /// block back is read from the summary on. `instructions` replace the
    /// API's summarization prompt.
    case compact(triggerInputTokens: Int?, instructions: String?)

    private enum CodingKeys: String, CodingKey { case type, trigger, instructions }
    private enum TriggerKeys: String, CodingKey { case type, value }

    package init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      let type = try c.decode(String.self, forKey: .type)
      guard type == "compact_20260112" else {
        throw DecodingError.dataCorruptedError(
          forKey: .type,
          in: c,
          debugDescription: "Unknown context management edit '\(type)'"
        )
      }
      var trigger: Int?
      if c.contains(.trigger) {
        let t = try c.nestedContainer(keyedBy: TriggerKeys.self, forKey: .trigger)
        trigger = try t.decode(Int.self, forKey: .value)
      }
      self = .compact(
        triggerInputTokens: trigger,
        instructions: try c.decodeIfPresent(String.self, forKey: .instructions)
      )
    }

    package func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      switch self {
      case .compact(let triggerInputTokens, let instructions):
        try c.encode("compact_20260112", forKey: .type)
        if let triggerInputTokens {
          var t = c.nestedContainer(keyedBy: TriggerKeys.self, forKey: .trigger)
          try t.encode("input_tokens", forKey: .type)
          try t.encode(triggerInputTokens, forKey: .value)
        }
        try c.encodeIfPresent(instructions, forKey: .instructions)
      }
    }
  }
}
