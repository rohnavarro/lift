import Foundation
import Testing
@testable import Core
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private actor FakeClaude {
    private(set) var requests: [URLRequest] = []
    private let reply: @Sendable () throws -> (Int, String)

    init(_ reply: @escaping @Sendable () throws -> (Int, String)) { self.reply = reply }

    func handle(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let (status, body) = try reply()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    nonisolated var client: ClaudeClient { ClaudeClient(apiKey: "secret-key") { try await self.handle($0) } }
}

private let messages = [ClaudeClient.Message(.user, "Vou treinar?"), .init(.assistant, "Vai."), .init(.user, "Ok")]

@Test func sendsTheRequestAndReadsTheReply() async throws {
    let url = try #require(Bundle.module.url(forResource: "claude-reply", withExtension: "json", subdirectory: "fixtures"))
    let recorded = String(decoding: try Data(contentsOf: url), as: UTF8.self)
    let claude = FakeClaude { (200, recorded) }

    let text = try await claude.client.send(system: "Be brief.", context: "Now: 10:05", messages: messages)

    #expect(text == "Bora! Hoje o mínimo é sair de casa. Dez minutos de caminhada já contam.")
    let request = try #require(await claude.requests.first)
    #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
    #expect(request.httpMethod == "POST")
    #expect(request.timeoutInterval == 60)
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret-key")
    #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
    #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
    #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")
    let sent = try #require(request.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: sent) as? NSDictionary)
    let expected = #"""
    {"model":"claude-opus-5-5","max_tokens":2000,
     "system":[{"type":"text","text":"Be brief.","cache_control":{"type":"ephemeral"}},{"type":"text","text":"Now: 10:05"}],
     "messages":[{"role":"user","content":"Vou treinar?"},{"role":"assistant","content":"Vai."},{"role":"user","content":"Ok"}],
     "output_config":{"effort":"low"},"fallbacks":"default","cache_control":{"type":"ephemeral"}}
    """#
    #expect(body == (try JSONSerialization.jsonObject(with: Data(expected.utf8)) as? NSDictionary))
    #expect(body["temperature"] == nil)
}

@Test func joinsTextBlocksAndIgnoresTheRest() async throws {
    let claude = FakeClaude {
        (200, #"{"content":[{"type":"text","text":"Oi, "},{"type":"tool_use","id":"x"},{"type":"text","text":"tudo bem?"}],"stop_reason":"end_turn","new":1}"#)
    }
    #expect(try await claude.client.send(system: "", messages: messages) == "Oi, tudo bem?")
}

@Test(arguments: [
    (401, ClaudeError.unauthorized), (403, .unauthorized), (429, .rateLimited), (529, .overloaded), (500, .server(500)),
    (200, .invalidResponse),
])
func reportsErrors(status: Int, error: ClaudeError) async {
    let claude = FakeClaude { (status, "<html>") }
    await #expect(throws: error) { try await claude.client.send(system: "", messages: messages) }
}

@Test func reportsRefusalAndEmptyReplies() async {
    let refusal = FakeClaude { (200, #"{"content":[{"type":"text","text":"No."}],"stop_reason":"refusal"}"#) }
    await #expect(throws: ClaudeError.refused) { try await refusal.client.send(system: "", messages: messages) }
    let noText = FakeClaude { (200, #"{"content":[{"type":"thinking","thinking":""}],"stop_reason":"end_turn"}"#) }
    await #expect(throws: ClaudeError.invalidResponse) { try await noText.client.send(system: "", messages: messages) }
}

@Test func letsTheNetworkErrorThrough() async {
    let claude = FakeClaude { throw URLError(.notConnectedToInternet) }
    await #expect(throws: URLError(.notConnectedToInternet)) { try await claude.client.send(system: "", messages: messages) }
}

@Test func goesThroughTheServerWithoutAKey() async throws {
    let claude = FakeClaude { (200, #"{"content":[{"type":"text","text":"Vai."}],"stop_reason":"end_turn"}"#) }
    let server = URL(string: "https://lift.example/secret/claude")!
    let client = ClaudeClient(apiKey: nil, url: server) { try await claude.handle($0) }
    #expect(try await client.send(system: "", messages: messages) == "Vai.")
    let request = try #require(await claude.requests.first)
    #expect(request.url == server)
    #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
    #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
}
