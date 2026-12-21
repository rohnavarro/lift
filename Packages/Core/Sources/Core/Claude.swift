import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ClaudeError: Error, Equatable, Sendable {
    /// HTTP 401 or 403: wrong key.
    case unauthorized
    case rateLimited
    /// HTTP 529.
    case overloaded
    /// 200 with `stop_reason` "refusal".
    case refused
    case server(Int)
    /// A 2xx we cannot read, or one with no text block.
    case invalidResponse
}

/// Raw HTTP, there is no Swift SDK. Docs: https://docs.anthropic.com/en/api/messages
public struct ClaudeClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public struct Message: Codable, Equatable, Sendable {
        public enum Role: String, Codable, Sendable { case user, assistant }
        public var role: Role
        /// Content blocks as the API sends them (text, tool_use, tool_result…), kept verbatim.
        public var content: [JSON]
        public init(_ role: Role, _ text: String) { self.init(role, [.text(text)]) }
        public init(_ role: Role, _ content: [JSON]) {
            self.role = role
            self.content = content
        }

        /// The text blocks, joined.
        public var text: String { content.filter { $0["type"] == "text" }.compactMap { $0["text"]?.string }.joined() }
        public var toolUses: [JSON] { content.filter { $0["type"] == "tool_use" } }
        public var hasToolResults: Bool { content.contains { $0["type"] == "tool_result" } }
    }

    /// A tool Claude may call. Keep the list in a fixed order: it is part of the cached prefix.
    public struct Tool: Encodable, Equatable, Sendable {
        public var name: String
        public var description: String
        public var input_schema: JSON
        public init(name: String, description: String, schema: JSON) {
            self.name = name
            self.description = description
            input_schema = schema
        }
    }

    public struct Reply: Decodable, Equatable, Sendable {
        public var content: [JSON]
        public var stop_reason: String?
    }

    public static let model = "claude-opus-5-5"

    public static let anthropic = URL(string: "https://api.anthropic.com/v1/messages")!

    private let apiKey: String?
    private let url: URL
    private let transport: Transport

    /// Without a key, `url` must add one: the Lift server's `/<secret>/claude` does.
    public init(
        apiKey: String?,
        url: URL = anthropic,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
    ) {
        self.apiKey = apiKey
        self.url = url
        self.transport = transport
    }

    /// The text of the reply. Without network, the URLError comes out as it was thrown (never wrapped).
    /// `system` is cached (it must not change between calls for the cache to hit); `context` follows it uncached, for what changes every call such as the time.
    /// The messages are cached too, up to the last one, so a chat that only appends pays for its history once.
    public func send(system: String, context: String? = nil, messages: [Message], maxTokens: Int = 2000) async throws -> String {
        let text = Message(.assistant, try await reply(system: system, context: context, messages: messages, maxTokens: maxTokens).content).text
        guard !text.isEmpty else { throw ClaudeError.invalidResponse }
        return text
    }

    /// The whole reply, for a tool loop. `toolsOff` keeps the tools in the request (so the cache holds) but lets Claude only write.
    public func reply(
        system: String, context: String? = nil, messages: [Message], tools: [Tool]? = nil, toolsOff: Bool = false, maxTokens: Int = 2000
    ) async throws -> Reply {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        if let apiKey { request.setValue(apiKey, forHTTPHeaderField: "x-api-key") }
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let encoder = JSONEncoder()
        // Dictionaries have no fixed order: sorted keys keep the bytes, and so the cache, the same between calls.
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try encoder.encode(Body(
            system: system, context: context, messages: messages, tools: tools, toolsOff: toolsOff, maxTokens: maxTokens))

        let (data, response) = try await transport(request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ClaudeError.invalidResponse }
        switch status {
        case 200..<300: break
        case 401, 403: throw ClaudeError.unauthorized
        case 429: throw ClaudeError.rateLimited
        case 529: throw ClaudeError.overloaded
        default: throw ClaudeError.server(status)
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ClaudeError.invalidResponse }
        if reply.stop_reason == "refusal" { throw ClaudeError.refused }
        return reply
    }
}

/// Any JSON value: tool inputs and content blocks pass through it untouched.
public enum JSON: Codable, Equatable, Sendable, ExpressibleByStringLiteral {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    public init(stringLiteral value: String) { self = .string(value) }

    /// Parses JSON text; nil when it is not JSON.
    public init?(parsing text: String) {
        guard let value = try? JSONDecoder().decode(JSON.self, from: Data(text.utf8)) else { return nil }
        self = value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public subscript(key: String) -> JSON? { if case .object(let o) = self { o[key] } else { nil } }
    public var string: String? { if case .string(let v) = self { v } else { nil } }
    public var number: Double? { if case .number(let v) = self { v } else { nil } }
    public var array: [JSON]? { if case .array(let v) = self { v } else { nil } }

    /// Compact text, keys sorted.
    public var text: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    public static func text(_ text: String) -> JSON { .object(["type": "text", "text": .string(text)]) }

    public static func toolResult(_ id: String, _ content: String, isError: Bool = false) -> JSON {
        var block: [String: JSON] = ["type": "tool_result", "tool_use_id": .string(id), "content": .string(content)]
        if isError { block["is_error"] = .bool(true) }
        return .object(block)
    }
}

// MARK: Wire format. Never add temperature, top_p, top_k or thinking: this model and API version answer 400.

private struct Body: Encodable {
    struct Message: Encodable {
        let message: ClaudeClient.Message

        enum Keys: String, CodingKey { case role, content }

        /// A lone text block goes as a plain string, as before tools existed, so old chats keep their cached bytes.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(message.role, forKey: .role)
            if message.content.count == 1, message.content[0]["type"] == "text", let text = message.content[0]["text"]?.string {
                try c.encode(text, forKey: .content)
            } else {
                try c.encode(message.content, forKey: .content)
            }
        }
    }

    struct ToolChoice: Encodable { let type = "none" }

    struct OutputConfig: Encodable { let effort = "low" }
    struct CacheControl: Encodable { let type = "ephemeral" }

    struct SystemBlock: Encodable {
        let type = "text"
        let text: String
        let cache_control: CacheControl?
    }

    let model = ClaudeClient.model
    let max_tokens: Int
    let system: [SystemBlock]
    let messages: [Message]
    let tools: [ClaudeClient.Tool]?
    let tool_choice: ToolChoice?
    let output_config = OutputConfig()
    let fallbacks = "default"
    /// Automatic caching: the API moves this breakpoint to the last message as the chat grows.
    let cache_control = CacheControl()

    init(system: String, context: String?, messages: [ClaudeClient.Message], tools: [ClaudeClient.Tool]?, toolsOff: Bool, maxTokens: Int) {
        max_tokens = maxTokens
        self.system = [SystemBlock(text: system, cache_control: CacheControl())]
            + (context.map { [SystemBlock(text: $0, cache_control: nil)] } ?? [])
        self.messages = messages.map(Message.init)
        self.tools = tools
        tool_choice = toolsOff ? ToolChoice() : nil
    }
}
