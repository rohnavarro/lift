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

    private let apiKey: String
    private let transport: Transport

    public init(
        apiKey: String,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
    ) {
        self.apiKey = apiKey
        self.transport = transport
    }

    /// The text of the reply. Without network, the URLError comes out as it was thrown (never wrapped).
    public func send(system: String, messages: [Message], maxTokens: Int = 2000) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode(Body(system: system, messages: messages, maxTokens: maxTokens))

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

    let model = ClaudeClient.model
    let max_tokens: Int
    let system: String
    let messages: [Message]
    let output_config = OutputConfig()
    let fallbacks = "default"

    init(system: String, messages: [ClaudeClient.Message], maxTokens: Int) {
        max_tokens = maxTokens
        self.system = system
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
