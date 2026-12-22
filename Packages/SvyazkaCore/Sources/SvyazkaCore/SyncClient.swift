import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum SyncError: Error, Equatable {
    case badURL
    case unauthorized
    /// The server refused this request and repeating it will not help.
    case rejected(Int)
    case unavailable
}

public struct SyncClient: Sendable {
    public let account: Account
    public init(account: Account) { self.account = account }

    private struct Registration: Codable { let userId: String; let token: String }
    private struct User: Codable { let id: String; let name: String; let role: String; let online: Bool; let lastSeen: Double }
    private struct Uploaded: Codable { let id: String }

    static func url(_ base: String, _ path: String) throws -> URL {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"),
              let url = URL(string: trimmed + path), url.host != nil else { throw SyncError.badURL }
        return url
    }

    private static func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw SyncError.unavailable }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: return data
        case 401, 403: throw SyncError.unauthorized
        case 400, 404, 413: throw SyncError.rejected(code)
        default: throw SyncError.unavailable
        }
    }

    public static func register(server: String, invite: String, name: String, role: String) async throws -> Account {
        var request = URLRequest(url: try url(server, "/register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["invite": invite, "name": name, "role": role])
        let reply = try JSONDecoder().decode(Registration.self, from: try await perform(request))
        return Account(serverURL: server, userId: reply.userId, token: reply.token)
    }

    private func request(_ path: String, method: String = "GET") throws -> URLRequest {
        var request = URLRequest(url: try Self.url(account.serverURL, path))
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("Bearer " + account.token, forHTTPHeaderField: "Authorization")
        return request
    }

    public func directory() async throws -> [Contact] {
        let users = try JSONDecoder().decode([User].self, from: try await Self.perform(try request("/users")))
        return users.map {
            Contact(id: $0.id, name: $0.name, role: $0.role, isOnline: $0.online,
                    lastSeen: Date(timeIntervalSince1970: $0.lastSeen), isRemote: true)
        }
    }

    public func upload(_ contents: Data, attachment: Attachment, to recipient: String) async throws -> RemoteFile {
        var req = try request("/files", method: "POST")
        let allowed = CharacterSet.alphanumerics
        req.setValue(attachment.fileName.addingPercentEncoding(withAllowedCharacters: allowed), forHTTPHeaderField: "X-File-Name")
        req.setValue(recipient, forHTTPHeaderField: "X-Recipient")
        req.setValue(attachment.mimeType, forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 120
        req.httpBody = contents
        let reply = try JSONDecoder().decode(Uploaded.self, from: try await Self.perform(req))
        return RemoteFile(id: reply.id, name: attachment.fileName, size: contents.count, mime: attachment.mimeType)
    }

    public func download(_ fileId: String) async throws -> Data {
        guard fileId.allSatisfy({ $0.isHexDigit }) else { throw SyncError.rejected(400) }
        var req = try request("/files/" + fileId)
        req.timeoutInterval = 120
        return try await Self.perform(req)
    }

    public func send(_ event: Event) async throws {
        var req = try request("/events", method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(event)
        _ = try await Self.perform(req)
    }

    public func events(after cursor: Int) async throws -> [Event] {
        try JSONDecoder().decode([Event].self, from: try await Self.perform(try request("/events?after=\(cursor)")))
    }
}
