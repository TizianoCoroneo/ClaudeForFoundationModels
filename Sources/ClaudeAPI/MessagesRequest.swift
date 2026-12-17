// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Request body for `POST /v1/messages`.
package struct MessagesRequest: Sendable, Codable {
  package var model: String
  package var maxTokens: Int
  package var system: String? {
    get { systemPrompt?.text }
    set {
      systemPrompt = newValue.map { .init(text: $0, cacheControl: systemPrompt?.cacheControl) }
    }
  }
  /// A cache breakpoint at the end of the system prompt. `tools` render
  /// before `system`, so it caches both: requests that share them read them
  /// back whatever their messages say, where the request-level breakpoint
  /// serves only a request that repeats the whole conversation. Nothing
  /// without a system prompt.
  package var systemCacheControl: CacheControl? {
    get { systemPrompt?.cacheControl }
    set { systemPrompt?.cacheControl = newValue }
  }
  private var systemPrompt: SystemPrompt?
  package var messages: [Message]
  package var tools: [ToolDefinition]?
  package var toolChoice: ToolChoice?
  package var thinking: ThinkingConfig?
  package var temperature: Double?
  package var topP: Double?
  package var topK: Int?
  package var cacheControl: CacheControl?
  package var outputConfig: OutputConfig?
  /// Substitute models for a policy refusal. Sending any needs the
  /// ``Fallbacks/betaHeader`` opt-in.
  package var fallbacks: Fallbacks?
  /// Edits the API makes to the conversation, such as compaction. Sending
  /// any needs the ``ContextManagement/compactionBetaHeader`` opt-in.
  package var contextManagement: ContextManagement?
  package var stream: Bool

  package init(
    model: String,
    maxTokens: Int = 16_000,
    system: String? = nil,
    systemCacheControl: CacheControl? = nil,
    messages: [Message],
    tools: [ToolDefinition]? = nil,
    toolChoice: ToolChoice? = nil,
    thinking: ThinkingConfig? = nil,
    temperature: Double? = nil,
    topP: Double? = nil,
    topK: Int? = nil,
    cacheControl: CacheControl? = nil,
    outputConfig: OutputConfig? = nil,
    fallbacks: Fallbacks? = nil,
    contextManagement: ContextManagement? = nil,
    stream: Bool = false
  ) {
    self.model = model
    self.maxTokens = maxTokens
    self.systemPrompt = system.map { .init(text: $0, cacheControl: systemCacheControl) }
    self.messages = messages
    self.tools = tools
    self.toolChoice = toolChoice
    self.thinking = thinking
    self.temperature = temperature
    self.topP = topP
    self.topK = topK
    self.cacheControl = cacheControl
    self.outputConfig = outputConfig
    self.fallbacks = fallbacks
    self.contextManagement = contextManagement
    self.stream = stream
  }

  private enum CodingKeys: String, CodingKey {
    case model, messages, tools, thinking, stream, temperature, fallbacks
    case systemPrompt = "system"
    case maxTokens = "max_tokens"
    case toolChoice = "tool_choice"
    case topP = "top_p"
    case topK = "top_k"
    case cacheControl = "cache_control"
    case outputConfig = "output_config"
    case contextManagement = "context_management"
  }
}

/// The `system` field: a string, or with a cache breakpoint, one text block
/// that carries it.
private struct SystemPrompt: Sendable, Codable {
  var text: String
  var cacheControl: CacheControl?

  init(text: String, cacheControl: CacheControl?) {
    self.text = text
    self.cacheControl = cacheControl
  }

  private enum BlockKeys: String, CodingKey {
    case type, text
    case cacheControl = "cache_control"
  }

  init(from decoder: Decoder) throws {
    if let text = try? decoder.singleValueContainer().decode(String.self) {
      self.init(text: text, cacheControl: nil)
      return
    }
    var blocks = try decoder.unkeyedContainer()
    var texts: [String] = []
    var cacheControl: CacheControl?
    while !blocks.isAtEnd {
      let block = try blocks.nestedContainer(keyedBy: BlockKeys.self)
      texts.append(try block.decode(String.self, forKey: .text))
      cacheControl = try block.decodeIfPresent(CacheControl.self, forKey: .cacheControl)
    }
    self.init(text: texts.joined(), cacheControl: cacheControl)
  }

  func encode(to encoder: Encoder) throws {
    guard let cacheControl else {
      var c = encoder.singleValueContainer()
      try c.encode(text)
      return
    }
    var blocks = encoder.unkeyedContainer()
    var block = blocks.nestedContainer(keyedBy: BlockKeys.self)
    try block.encode("text", forKey: .type)
    try block.encode(text, forKey: .text)
    try block.encode(cacheControl, forKey: .cacheControl)
  }
}

/// Output shaping: structured output via constrained decoding, effort level.
package struct OutputConfig: Sendable, Hashable, Codable {
  package var format: Format?
  package var effort: Effort?

  package init(format: Format? = nil, effort: Effort? = nil) {
    self.format = format
    self.effort = effort
  }

  /// Constrained-decoding output format. The model strictly conforms to the
  /// schema — it cannot emit a token that would violate it.
  package struct Format: Sendable, Hashable, Codable {
    package var schema: JSONValue

    package init(schema: JSONValue) { self.schema = schema }

    private enum CodingKeys: String, CodingKey { case type, schema }

    package init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      schema = try c.decode(JSONValue.self, forKey: .schema)
    }

    package func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode("json_schema", forKey: .type)
      try c.encode(schema, forKey: .schema)
    }
  }

  package enum Effort: String, Sendable, Codable {
    case low, medium, high, xhigh, max
  }
}
