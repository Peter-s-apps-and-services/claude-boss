import CryptoKit
import Foundation

/// Minimal HTTP/1.1 request parsing for the loopback hook server.
/// We only ever talk to curl and Claude Code's HTTP hooks, so no chunked
/// encoding, no keep-alive: one request per connection.
public struct HTTPRequest: Equatable, Sendable {
    public let method: String
    public let path: String
    public let headers: [String: String]   // keys lowercased
    public let body: Data
}

public enum HTTPParse: Equatable, Sendable {
    case incomplete
    case invalid(String)
    case complete(HTTPRequest)
}

/// Bodies above this are rejected: hook payloads are a few KB, and an unbounded
/// buffer is a memory hazard for a server that runs all day.
public let maxBodyBytes = 4 * 1024 * 1024

/// The headers (keys lowercased) once the whole head has arrived, so the server can check
/// the token before it waits for, and buffers, a body of up to `maxBodyBytes` (Q35).
public func requestHeaders(_ data: Data) -> [String: String]? {
    guard let headEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
    let head = String(decoding: data[data.startIndex..<headEnd.lowerBound], as: UTF8.self)
    var headers: [String: String] = [:]
    for line in head.components(separatedBy: "\r\n").dropFirst() {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    return headers
}

public func parseHTTP(_ data: Data) -> HTTPParse {
    let sep = Data("\r\n\r\n".utf8)
    guard let headEnd = data.range(of: sep) else {
        return data.count > 64 * 1024 ? .invalid("header too large") : .incomplete
    }
    let head = String(decoding: data[data.startIndex..<headEnd.lowerBound], as: UTF8.self)
    let requestLine = head.components(separatedBy: "\r\n")[0].split(separator: " ")
    guard requestLine.count == 3 else { return .invalid("bad request line") }
    guard let headers = requestHeaders(data) else { return .invalid("bad header") }
    let length = Int(headers["content-length"] ?? "0") ?? -1
    guard length >= 0 else { return .invalid("bad content-length") }
    guard length <= maxBodyBytes else { return .invalid("body too large") }
    let bodyStart = headEnd.upperBound
    guard data.count - (bodyStart - data.startIndex) >= length else { return .incomplete }
    let body = data[bodyStart..<(bodyStart + length)]
    let req = HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]),
                          headers: headers, body: Data(body))
    assert(req.body.count == length)
    return .complete(req)
}

public func httpResponse(status: Int, body: Data = Data(), contentType: String = "application/json") -> Data {
    precondition((100...599).contains(status))
    let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                  409: "Conflict", 500: "Internal Server Error"][status] ?? "Status"
    var head = "HTTP/1.1 \(status) \(reason)\r\n"
    head += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
}

/// Constant-time token comparison so the loopback auth check does not leak
/// the token through timing.
public func tokensMatch(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count, !x.isEmpty else { return false }
    var diff: UInt8 = 0
    for i in 0..<x.count { diff |= x[i] ^ y[i] }
    return diff == 0
}

/// Q34: each session's hook token, derived from one per-launch key and its session id, so a
/// token only ever speaks for its own session and the server keeps no registry.
public func sessionToken(for sessionID: String, key: String) -> String {
    precondition(!sessionID.isEmpty && key.count >= 32)
    let mac = HMAC<SHA256>.authenticationCode(for: Data(sessionID.utf8), using: SymmetricKey(data: Data(key.utf8)))
    return mac.map { String(format: "%02x", $0) }.joined()
}
