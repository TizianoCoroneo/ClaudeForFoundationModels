// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0

import FoundationModels

/// Fields of a tool's structured output that only the app reads.
///
/// A tool's output has two readers: the model, which gets it as the tool
/// result, and the app, which can read the same output back from the
/// transcript (to draw a card, say). A field only the app needs, such as an
/// image URL, still costs input tokens on every later request of the
/// conversation. A top-level `"_omit"` array of key names marks such fields:
/// the tool result the API gets leaves out every property with one of those
/// names, at any depth, and the marker with them. The transcript keeps the
/// whole output, marker included.
///
/// ```json
/// {"products": [{"id": "1", "imageURL": "https://…"}], "_omit": ["imageURL"]}
/// ```
///
/// reaches the model as `{"products": [{"id": "1"}]}`.
///
/// Output without the marker is sent exactly as before, byte for byte, so a
/// conversation saved before a tool adopted the marker replays unchanged and
/// keeps its prompt cache.
@available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
enum ToolOutputOmission {
  /// The key of the marker.
  static let markerKey = "_omit"

  /// `content` as the model should see it, without the properties its marker
  /// names. `nil` when it has no marker, so it goes as it is.
  static func modelView(of content: GeneratedContent) -> GeneratedContent? {
    guard case .structure(let properties, _) = content.kind, let marker = properties[markerKey]
    else { return nil }
    var omitted: Set<String> = [markerKey]
    if case .array(let names) = marker.kind {
      for name in names {
        if case .string(let key) = name.kind { omitted.insert(key) }
      }
    }
    return removing(omitted, from: content)
  }

  private static func removing(
    _ keys: Set<String>,
    from content: GeneratedContent
  )
    -> GeneratedContent
  {
    switch content.kind {
    case .structure(let properties, let orderedKeys):
      var kept: [String: GeneratedContent] = [:]
      for (key, value) in properties where !keys.contains(key) {
        kept[key] = removing(keys, from: value)
      }
      return GeneratedContent(
        kind: .structure(properties: kept, orderedKeys: orderedKeys.filter { !keys.contains($0) }),
        id: content.id
      )
    case .array(let items):
      return GeneratedContent(kind: .array(items.map { removing(keys, from: $0) }), id: content.id)
    default:
      return content
    }
  }
}

@available(iOS 27.0, macOS 27.0, visionOS 27.0, watchOS 27.0, *)
extension GeneratedContent {
  /// This content with a marker that keeps the properties named `keys` out of
  /// what Claude reads, wherever they appear in it, while the transcript keeps
  /// them.
  ///
  /// Return it from a tool whose output carries fields only your app reads
  /// back, such as the image URL of a card your app draws from the
  /// transcript. The model never sees them, so they cost no input tokens on
  /// later requests. A key the model needs, like an identifier it passes to
  /// another tool, must stay.
  ///
  /// ```swift
  /// func call(arguments: Arguments) async throws -> GeneratedContent {
  ///   try await search(arguments).generatedContent.claudeOmitting(["imageURL"])
  /// }
  /// ```
  ///
  /// The marker is a top-level `"_omit"` property, so only an object can carry
  /// one: other content comes back unchanged. Code that decodes the output
  /// from the transcript sees the marker as one more property.
  public func claudeOmitting(_ keys: some Sequence<String>) -> GeneratedContent {
    guard case .structure(var properties, var orderedKeys) = kind else { return self }
    var names: [String] = []
    if case .array(let existing)? = properties[ToolOutputOmission.markerKey]?.kind {
      names = existing.compactMap { if case .string(let key) = $0.kind { key } else { nil } }
    } else {
      orderedKeys.append(ToolOutputOmission.markerKey)
    }
    for key in keys where !names.contains(key) { names.append(key) }
    properties[ToolOutputOmission.markerKey] = GeneratedContent(
      kind: .array(names.map { GeneratedContent(kind: .string($0)) })
    )
    return GeneratedContent(
      kind: .structure(properties: properties, orderedKeys: orderedKeys),
      id: id
    )
  }
}
