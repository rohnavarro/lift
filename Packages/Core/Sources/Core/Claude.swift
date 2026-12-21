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
        public var text: String
        public init(_ role: Role, _ text: String) {
            self.role = role
            self.text = text
        }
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
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        if let apiKey { request.setValue(apiKey, forHTTPHeaderField: "x-api-key") }
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(Body(system: system, context: context, messages: messages, maxTokens: maxTokens))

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
        let text = reply.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw ClaudeError.invalidResponse }
        return text
    }
}

// MARK: Wire format. Never add temperature, top_p, top_k or thinking: this model and API version answer 400.

private struct Body: Encodable {
    struct Message: Encodable {
        let role: ClaudeClient.Message.Role
        let content: String
    }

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
    let output_config = OutputConfig()
    let fallbacks = "default"
    /// Automatic caching: the API moves this breakpoint to the last message as the chat grows.
    let cache_control = CacheControl()

    init(system: String, context: String?, messages: [ClaudeClient.Message], maxTokens: Int) {
        max_tokens = maxTokens
        self.system = [SystemBlock(text: system, cache_control: CacheControl())]
            + (context.map { [SystemBlock(text: $0, cache_control: nil)] } ?? [])
        self.messages = messages.map { Message(role: $0.role, content: $0.text) }
    }
}

private struct Reply: Decodable {
    struct Block: Decodable {
        let type: String
        let text: String?
    }

    let content: [Block]
    let stop_reason: String?
}
