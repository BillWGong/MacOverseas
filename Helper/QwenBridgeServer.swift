// QwenBridgeServer.swift
// Native macOS Network.framework TLS HTTP/1.1 server, Qwen request orchestrator,
// and /etc/hosts-bypassing transparent upstream passthrough for MacOverseas QwenBridge.

import Darwin
import Foundation
import Network
import Security

// MARK: - HTTP/1.1 Request & Response Primitives

struct QwenHTTPRequest {
    let method: String
    let path: String
    let httpVersion: String
    let headers: [String: String] // lowercased keys
    let rawHeaders: [(String, String)]
    let body: Data

    var host: String {
        let raw = headers["host"] ?? ""
        if raw.hasPrefix("["), let end = raw.firstIndex(of: "]") {
            return String(raw[raw.index(after: raw.startIndex)..<end]).lowercased()
        }
        return (raw.split(separator: ":", maxSplits: 1).first.map(String.init) ?? raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}

struct QwenHTTPResponse {
    let statusCode: Int
    let reason: String
    let headers: [(String, String)]
    let body: Data

    func serialize() -> Data {
        var out = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        var hasContentLength = false
        var hasConnection = false
        for (k, v) in headers {
            if k.lowercased() == "content-length" { hasContentLength = true }
            if k.lowercased() == "connection" { hasConnection = true }
            out += "\(k): \(v)\r\n"
        }
        if !hasContentLength {
            out += "Content-Length: \(body.count)\r\n"
        }
        if !hasConnection {
            out += "Connection: close\r\n"
        }
        out += "\r\n"
        var data = Data(out.utf8)
        data.append(body)
        return data
    }

    static func sse(_ sseText: String) -> QwenHTTPResponse {
        QwenHTTPResponse(
            statusCode: 200,
            reason: "OK",
            headers: [
                ("Content-Type", "text/event-stream; charset=utf-8"),
                ("Cache-Control", "no-cache"),
            ],
            body: Data(sseText.utf8)
        )
    }

    static func json(_ object: Any, statusCode: Int = 200, reason: String = "OK") -> QwenHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])) ?? Data("{}".utf8)
        return QwenHTTPResponse(
            statusCode: statusCode,
            reason: reason,
            headers: [("Content-Type", "application/json; charset=utf-8")],
            body: data
        )
    }

    static func plain(_ text: String, statusCode: Int, reason: String) -> QwenHTTPResponse {
        QwenHTTPResponse(
            statusCode: statusCode,
            reason: reason,
            headers: [("Content-Type", "text/plain; charset=utf-8")],
            body: Data(text.utf8)
        )
    }
}

enum QwenHTTPParser {
    static let maxHeaderBytes = 64 * 1024
    static let maxBodyBytes = 16 * 1024 * 1024

    enum ParseState {
        case incomplete
        case complete(QwenHTTPRequest)
        case invalid(String)
    }

    static func tryParse(_ buffer: Data) -> ParseState {
        let sep = Data("\r\n\r\n".utf8)
        guard let headerEnd = buffer.range(of: sep) else {
            return buffer.count > maxHeaderBytes ? .invalid("Header too large") : .incomplete
        }
        let headerData = buffer[..<headerEnd.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else {
            return .invalid("Non-UTF8 HTTP header")
        }
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .invalid("Empty request line") }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return .invalid("Malformed request line") }
        let method = String(parts[0])
        let path = String(parts[1])
        let version = parts.count >= 3 ? String(parts[2]) : "HTTP/1.1"

        var headers: [String: String] = [:]
        var rawHeaders: [(String, String)] = []
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers[name.lowercased()] = value
            rawHeaders.append((name, value))
        }

        let bodySlice = Data(buffer[headerEnd.upperBound...])
        if let te = headers["transfer-encoding"]?.lowercased(), te.contains("chunked") {
            switch decodeChunkedBody(bodySlice) {
            case .incomplete:
                return bodySlice.count > maxBodyBytes ? .invalid("Chunked body too large") : .incomplete
            case .invalid(let msg):
                return .invalid(msg)
            case .complete(let decoded):
                return .complete(QwenHTTPRequest(method: method, path: path, httpVersion: version, headers: headers, rawHeaders: rawHeaders, body: decoded))
            }
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        if contentLength < 0 || contentLength > maxBodyBytes {
            return .invalid("Invalid Content-Length")
        }
        if bodySlice.count < contentLength {
            return .incomplete
        }
        let body = Data(bodySlice.prefix(contentLength))
        return .complete(QwenHTTPRequest(method: method, path: path, httpVersion: version, headers: headers, rawHeaders: rawHeaders, body: body))
    }

    private enum ChunkState {
        case incomplete
        case complete(Data)
        case invalid(String)
    }

    private static func decodeChunkedBody(_ data: Data) -> ChunkState {
        var out = Data()
        var cursor = data.startIndex
        let crlf = Data("\r\n".utf8)
        while true {
            guard let lineEnd = data.range(of: crlf, in: cursor..<data.endIndex) else { return .incomplete }
            guard let sizeLine = String(data: data[cursor..<lineEnd.lowerBound], encoding: .utf8) else { return .invalid("Bad chunk size") }
            let hexPart = sizeLine.split(separator: ";", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkLen = Int(hexPart, radix: 16), chunkLen >= 0 else { return .invalid("Non-hex chunk size") }
            cursor = lineEnd.upperBound
            if chunkLen == 0 {
                // Ensure trailing CRLF (or trailers + CRLF) arrived.
                if cursor + 2 <= data.endIndex {
                    return .complete(out)
                }
                return .incomplete
            }
            if out.count + chunkLen > maxBodyBytes { return .invalid("Decoded chunked body too large") }
            guard cursor + chunkLen + 2 <= data.endIndex else { return .incomplete }
            out.append(data[cursor..<(cursor + chunkLen)])
            cursor += chunkLen + 2
        }
    }
}

// MARK: - Direct UDP DNS Resolver & Transparent TLS Passthrough (Bypasses /etc/hosts!)

enum QwenDirectPassthrough {
    private static let dnsCacheLock = NSLock()
    private static var dnsCache: [String: (ip: String, expiresAt: TimeInterval)] = [:]

    /// Resolves an IPv4 A record directly via UDP DNS (RFC 1035), bypassing `/etc/hosts` so passthrough
    /// requests to `oauth2-open.qianwen.com` / `prod-yabuli.qianwen.com` never loop back to 127.0.0.1.
    static func resolveIPv4BypassingHosts(_ host: String) -> String? {
        let now = Date().timeIntervalSince1970
        dnsCacheLock.lock()
        if let cached = dnsCache[host], cached.expiresAt > now {
            dnsCacheLock.unlock()
            return cached.ip
        }
        dnsCacheLock.unlock()

        var servers = systemDNSServers()
        for fallback in ["223.5.5.5", "119.29.29.29", "1.1.1.1"] where !servers.contains(fallback) {
            servers.append(fallback)
        }
        for server in servers {
            if let ip = queryDNSServer(server, host: host), !ip.hasPrefix("127."), ip != "0.0.0.0" {
                dnsCacheLock.lock()
                dnsCache[host] = (ip, now + 180)
                dnsCacheLock.unlock()
                return ip
            }
        }
        return nil
    }

    private static func systemDNSServers() -> [String] {
        guard let content = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8) else { return [] }
        var list: [String] = []
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("nameserver ") else { continue }
            let ip = line.dropFirst("nameserver ".count).trimmingCharacters(in: .whitespaces)
            // Skip loopback stub resolvers that might mirror /etc/hosts.
            if !ip.isEmpty && !ip.contains(":") && !ip.hasPrefix("127.") && !list.contains(ip) {
                list.append(ip)
            }
        }
        return list
    }

    private static func queryDNSServer(_ serverIP: String, host: String) -> String? {
        var packet = Data()
        let txid = UInt16.random(in: 1...65534)
        packet.append(UInt8(txid >> 8)); packet.append(UInt8(txid & 0xff))
        packet.append(contentsOf: [0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) // RD=1, QDCOUNT=1
        for label in host.split(separator: ".") {
            let bytes = Array(label.utf8)
            guard bytes.count > 0 && bytes.count <= 63 else { return nil }
            packet.append(UInt8(bytes.count))
            packet.append(contentsOf: bytes)
        }
        packet.append(0x00)
        packet.append(contentsOf: [0x00, 0x01, 0x00, 0x01]) // QTYPE=A, QCLASS=IN

        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = CFSwapInt16HostToBig(53)
        guard inet_pton(AF_INET, serverIP, &addr.sin_addr) == 1 else { return nil }

        let sent = packet.withUnsafeBytes { rawBuf -> Int in
            withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    sendto(fd, rawBuf.baseAddress, packet.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else { return nil }

        var resp = [UInt8](repeating: 0, count: 512)
        let n = recv(fd, &resp, resp.count, 0)
        guard n >= 12 else { return nil }
        let anCount = (Int(resp[6]) << 8) | Int(resp[7])
        guard anCount > 0 else { return nil }

        var pos = 12
        // Skip question section
        while pos < n && resp[pos] != 0 {
            if (resp[pos] & 0xC0) == 0xC0 { pos += 2; break }
            pos += Int(resp[pos]) + 1
        }
        if pos < n && resp[pos] == 0 { pos += 1 }
        pos += 4 // QTYPE + QCLASS

        for _ in 0..<anCount {
            guard pos + 12 <= n else { break }
            if (resp[pos] & 0xC0) == 0xC0 {
                pos += 2
            } else {
                while pos < n && resp[pos] != 0 { pos += Int(resp[pos]) + 1 }
                pos += 1
            }
            guard pos + 10 <= n else { break }
            let rtype = (Int(resp[pos]) << 8) | Int(resp[pos + 1])
            let rdlen = (Int(resp[pos + 8]) << 8) | Int(resp[pos + 9])
            pos += 10
            guard pos + rdlen <= n else { break }
            if rtype == 1 && rdlen == 4 {
                return "\(resp[pos]).\(resp[pos + 1]).\(resp[pos + 2]).\(resp[pos + 3])"
            }
            pos += rdlen
        }
        return nil
    }

    /// Serializes an incoming HTTP/1.1 request for transparent upstream relay without duplicating
    /// `Content-Length` / `Host` or forwarding hop-by-hop headers (Alibaba SLB rejects duplicate
    /// `Content-Length` with HTTP 400 per RFC 7230 §3.3.2, breaking Qwen OAuth token exchange).
    static func buildUpstreamRequest(_ request: QwenHTTPRequest, host: String) -> Data {
        let upperMethod = request.method.uppercased()
        let strippedHeaders: Set<String> = [
            "connection",
            "proxy-connection",
            "keep-alive",
            "transfer-encoding",
            "content-length",
            "host",
            "te",
            "trailer",
            "upgrade",
            "expect",
        ]
        var reqStr = "\(request.method) \(request.path) HTTP/1.1\r\n"
        reqStr += "Host: \(host)\r\n"
        for (k, v) in request.rawHeaders {
            if strippedHeaders.contains(k.lowercased()) { continue }
            reqStr += "\(k): \(v)\r\n"
        }
        if !request.body.isEmpty || upperMethod == "POST" || upperMethod == "PUT" || upperMethod == "PATCH" {
            reqStr += "Content-Length: \(request.body.count)\r\n"
        }
        reqStr += "Connection: close\r\n\r\n"
        var wireReq = Data(reqStr.utf8)
        wireReq.append(request.body)
        return wireReq
    }

    /// Relays an unhandled HTTP/1.1 request to the real upstream TLS host (resolved bypassing `/etc/hosts`)
    /// so Qwen OAuth sign-in, token refreshes, and disabled features continue working seamlessly.
    static func forwardRaw(_ request: QwenHTTPRequest, timeout: TimeInterval = 30) -> Data {
        let host = request.host
        guard QwenBridgeConstants.allowedHosts.contains(host),
              let ip = resolveIPv4BypassingHosts(host) else {
            return QwenHTTPResponse.plain("Upstream resolution failed for \(host)", statusCode: 502, reason: "Bad Gateway").serialize()
        }

        let tlsOpts = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOpts.securityProtocolOptions, host)
        let params = NWParameters(tls: tlsOpts)
        let conn = NWConnection(host: NWEndpoint.Host(ip), port: 443, using: params)
        let q = DispatchQueue(label: "MacOverseas.QwenBridge.Passthrough")
        let sem = DispatchSemaphore(value: 0)
        var rawResp = Data()
        var finished = false
        let stateLock = NSLock()

        func finish() {
            stateLock.lock()
            let was = finished
            finished = true
            stateLock.unlock()
            if !was {
                conn.cancel()
                sem.signal()
            }
        }

        let wireReq = buildUpstreamRequest(request, host: host)

        func readLoop() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, err in
                if let data, !data.isEmpty {
                    stateLock.lock()
                    rawResp.append(data)
                    stateLock.unlock()
                }
                if isComplete || err != nil {
                    finish()
                } else {
                    readLoop()
                }
            }
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                conn.send(content: wireReq, completion: .contentProcessed { err in
                    if err != nil { finish() } else { readLoop() }
                })
            case .failed, .cancelled:
                finish()
            default:
                break
            }
        }
        conn.start(queue: q)
        _ = sem.wait(timeout: .now() + timeout)
        finish()
        if rawResp.isEmpty {
            return QwenHTTPResponse.plain("Upstream passthrough returned empty response", statusCode: 502, reason: "Bad Gateway").serialize()
        }
        return rawResp
    }
}

// MARK: - Qwen Bridge Request Orchestrator (Injectable for Deterministic Unit Tests)

final class QwenBridgeOrchestrator {
    typealias ChatExecutor = (QwenBridgeConfig, String, [QwenMessage], Bool, Bool) throws -> QwenLLMReply
    typealias ImageExecutor = (QwenBridgeConfig, String, [(mime: String, base64: String)]) throws -> Data
    typealias PassthroughExecutor = (QwenHTTPRequest) -> Data

    private let configLock = NSLock()
    private var config: QwenBridgeConfig
    let sessions: QwenSessionStore
    let images: QwenImageStore
    private let chatExecutor: ChatExecutor
    private let imageExecutor: ImageExecutor
    private let passthroughExecutor: PassthroughExecutor

    init(
        config: QwenBridgeConfig,
        sessions: QwenSessionStore = QwenSessionStore(),
        images: QwenImageStore = QwenImageStore(),
        chatExecutor: @escaping ChatExecutor = { cfg, sys, msgs, imgTool, webSearch in
            try QwenBridgeLLMClient.callChat(config: cfg, systemPrompt: sys, messages: msgs, allowImageTool: imgTool, allowWebSearch: webSearch)
        },
        imageExecutor: @escaping ImageExecutor = { cfg, prompt, refs in
            try QwenBridgeLLMClient.generateImageBytes(config: cfg, prompt: prompt, referenceImages: refs)
        },
        passthroughExecutor: @escaping PassthroughExecutor = { req in
            QwenDirectPassthrough.forwardRaw(req)
        }
    ) {
        self.config = config
        self.sessions = sessions
        self.images = images
        self.chatExecutor = chatExecutor
        self.imageExecutor = imageExecutor
        self.passthroughExecutor = passthroughExecutor
    }

    func updateConfig(_ newConfig: QwenBridgeConfig) {
        configLock.lock()
        config = newConfig
        configLock.unlock()
    }

    func currentConfig() -> QwenBridgeConfig {
        configLock.lock()
        defer { configLock.unlock() }
        return config
    }

    func handle(_ req: QwenHTTPRequest) -> Data {
        let cfg = currentConfig()
        let host = req.host
        let method = req.method.uppercased()

        // 1. Local generated image hosting (`yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com/.../siri-llm/<id>.<ext>`)
        if host == QwenBridgeConstants.imageHost && method == "GET",
           let imageID = QwenImageStore.extractImageID(fromPath: req.path) {
            guard let stored = images.lookup(id: imageID) else {
                return QwenHTTPResponse.plain("Not Found", statusCode: 404, reason: "Not Found").serialize()
            }
            return QwenHTTPResponse(
                statusCode: 200,
                reason: "OK",
                headers: [
                    ("Content-Type", stored.mime),
                    ("Cache-Control", "public, max-age=86400"),
                ],
                body: stored.data
            ).serialize()
        }

        // 2. Account display name override (`oauth2-open.qianwen.com/gateway/oauth2/me`)
        if host == QwenBridgeConstants.oauthHost && method == "GET" {
            let cleanPath = req.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? req.path
            if cleanPath == QwenBridgeConstants.accountPath && cfg.enableAccountLabel {
                let id = QwenProtocol.extractAccountID(fromAuthorizationHeader: req.headers["authorization"])
                let label = cfg.effectiveModel.isEmpty
                    ? cfg.provider.shortLabel
                    : "\(cfg.provider.shortLabel) · \(cfg.effectiveModel)"
                return QwenHTTPResponse.json(["id": id, "name": label]).serialize()
            }
        }

        // 3. Siri / Writing Tools / Visual Intelligence (`/v1/sessions/responses` or `/v1/sessions/<id>/responses`)
        if host == QwenBridgeConstants.siriHost && method == "POST" && QwenProtocol.isResponsesEndpoint(path: req.path) {
            guard let parsed = QwenProtocol.parseRequest(path: req.path, userAgent: req.headers["user-agent"], bodyData: req.body) else {
                return passthroughExecutor(req)
            }
            switch parsed.feature {
            case .chat where !cfg.enableChat: return passthroughExecutor(req)
            case .compose where !cfg.enableCompose: return passthroughExecutor(req)
            case .vision where !cfg.enableVision: return passthroughExecutor(req)
            default: break
            }
            return handleAIRequest(parsed, config: cfg).serialize()
        }

        // 4. Everything else (OAuth login, token refresh, real Qwen OSS images, etc.) -> transparent passthrough
        return passthroughExecutor(req)
    }

    private func handleAIRequest(_ parsed: QwenParsedRequest, config cfg: QwenBridgeConfig) -> QwenHTTPResponse {
        let resumed = parsed.sessionID != nil
        let sessionID = parsed.sessionID ?? QwenProtocol.newSessionID()
        let prior = parsed.sessionID.map { sessions.recall(sessionID: $0) } ?? []
        let fullMessages = prior + parsed.messages
        let continueURL = cfg.provider.continueSiteURL

        // Validate key / URL / model cleanly inside SSE so Siri gives actionable guidance.
        if cfg.normalizedBaseURL().isEmpty || cfg.effectiveModel.isEmpty {
            let msg = "Mac外区伴侣千问桥接尚未配置完整（请检查服务商地址与模型名称）。"
            return errorSSE(msg, parsed: parsed, sessionID: sessionID, resumed: resumed, continueURL: continueURL)
        }

        do {
            switch parsed.feature {
            case .compose:
                let system = QwenProtocol.composeSystemPrompt(cfg.systemPrompt.isEmpty ? nil : cfg.systemPrompt)
                let reply = try callChatWithVisionFallback(config: cfg, system: system, messages: fullMessages, allowImageTool: false, allowWebSearch: false)
                let (body, refs) = QwenProtocol.splitCompose(reply.text)
                let finalBody = body.isEmpty ? reply.text : body
                if !finalBody.isEmpty {
                    sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalBody)])])
                }
                let sse = QwenProtocol.buildComposeSSE(
                    body: finalBody.isEmpty ? "模型返回内容为空，请重试。" : finalBody,
                    refinements: finalBody.isEmpty ? QwenProtocol.blankRefinements : refs,
                    contentKey: parsed.contentKey,
                    continueURL: continueURL,
                    sessionID: sessionID,
                    resumed: resumed
                )
                return .sse(sse)

            case .vision:
                let reply = try callChatWithVisionFallback(config: cfg, system: QwenProtocol.defaultVisionPrompt, messages: fullMessages, allowImageTool: false, allowWebSearch: cfg.enableWebSearch)
                let answer = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalText = answer.isEmpty ? "未能识别图片内容，请重试。" : answer
                sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalText)])])
                let sse = QwenProtocol.buildSiriTextSSE(
                    answer: finalText,
                    summary: QwenProtocol.deriveVisionSummary(from: finalText),
                    continueURL: continueURL,
                    model: QwenBridgeConstants.siriVisionModelID,
                    sessionID: sessionID,
                    resumed: resumed,
                    citations: reply.citations
                )
                return .sse(sse)

            case .chat:
                let system = cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? QwenProtocol.defaultSystemPrompt
                    : cfg.systemPrompt
                let canDraw = cfg.resolvedImageTarget() != nil
                let reply = try callChatWithVisionFallback(
                    config: cfg,
                    system: system,
                    messages: fullMessages,
                    allowImageTool: canDraw,
                    allowWebSearch: cfg.enableWebSearch
                )

                if canDraw, let drawCall = reply.toolCalls.first(where: { $0.name == "generate_image" }) {
                    return handleImageToolCall(
                        drawCall,
                        replyText: reply.text,
                        fullMessages: fullMessages,
                        config: cfg,
                        sessionID: sessionID,
                        resumed: resumed,
                        continueURL: continueURL
                    )
                }

                let answer = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalText = answer.isEmpty ? "模型返回内容为空，请重试。" : answer
                sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalText)])])
                let sse = QwenProtocol.buildSiriTextSSE(
                    answer: finalText,
                    summary: QwenProtocol.deriveSummary(from: fullMessages),
                    continueURL: continueURL,
                    model: QwenBridgeConstants.siriModelID,
                    sessionID: sessionID,
                    resumed: resumed,
                    citations: reply.citations
                )
                return .sse(sse)
            }
        } catch {
            let reason = error.localizedDescription
            let msg = "大模型调用失败（\(cfg.provider.shortLabel) · \(cfg.effectiveModel)）：\n\(reason)"
            return errorSSE(msg, parsed: parsed, sessionID: sessionID, resumed: resumed, continueURL: continueURL)
        }
    }

    private func callChatWithVisionFallback(
        config cfg: QwenBridgeConfig,
        system: String,
        messages: [QwenMessage],
        allowImageTool: Bool,
        allowWebSearch: Bool
    ) throws -> QwenLLMReply {
        do {
            return try chatExecutor(cfg, system, messages, allowImageTool, allowWebSearch)
        } catch let err as QwenUpstreamError where err.isImageRejected {
            let stripped = QwenProtocol.stripImages(from: messages)
            return try chatExecutor(cfg, system, stripped, allowImageTool, allowWebSearch)
        }
    }

    private func handleImageToolCall(
        _ call: QwenToolCall,
        replyText: String,
        fullMessages: [QwenMessage],
        config cfg: QwenBridgeConfig,
        sessionID: String,
        resumed: Bool,
        continueURL: String
    ) -> QwenHTTPResponse {
        let prompt = ((call.arguments["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? QwenProtocol.deriveUserText(from: fullMessages)
        let caption = ((call.arguments["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? prompt : replyText.trimmingCharacters(in: .whitespacesAndNewlines))
        let useRefs = (call.arguments["use_input_images"] as? Bool) ?? false
        let refImages = useRefs ? collectReferenceImages(from: fullMessages) : []

        do {
            let rawBytes = try imageExecutor(cfg, prompt, refImages)
            guard let stored = images.store(data: rawBytes) else {
                let errSSE = QwenProtocol.buildSiriTextSSE(
                    answer: "画图失败：返回的图片格式不受支持或体积超过限制（仅支持 PNG / JPEG / WebP）。",
                    summary: "画图失败",
                    continueURL: continueURL,
                    sessionID: sessionID,
                    resumed: resumed
                )
                return .sse(errSSE)
            }
            let assistantParts: [QwenMessagePart] = [.text(caption), .imageRef(id: stored.id, mime: stored.mime)]
            sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: assistantParts)])
            let sse = QwenProtocol.buildSiriImageSSE(
                imageURL: stored.url,
                width: stored.width,
                height: stored.height,
                prompt: prompt,
                caption: caption,
                summary: QwenProtocol.deriveSummary(from: fullMessages),
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            )
            return .sse(sse)
        } catch {
            let errSSE = QwenProtocol.buildSiriTextSSE(
                answer: "画图失败：\n\(error.localizedDescription)",
                summary: "画图失败",
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            )
            return .sse(errSSE)
        }
    }

    private func collectReferenceImages(from messages: [QwenMessage]) -> [(mime: String, base64: String)] {
        for msg in messages.reversed() {
            var found: [(String, String)] = []
            for part in msg.parts {
                if found.count >= 4 { break }
                switch part {
                case .image(let mime, let b64):
                    found.append((mime, b64))
                case .imageRef(let id, let mime):
                    if let stored = images.lookup(id: id) {
                        found.append((stored.mime.isEmpty ? mime : stored.mime, stored.data.base64EncodedString()))
                    }
                case .text:
                    break
                }
            }
            if !found.isEmpty { return found }
        }
        return []
    }

    private func errorSSE(_ text: String, parsed: QwenParsedRequest, sessionID: String, resumed: Bool, continueURL: String) -> QwenHTTPResponse {
        if parsed.isCompose {
            return .sse(QwenProtocol.buildComposeSSE(
                body: text,
                refinements: QwenProtocol.blankRefinements,
                contentKey: parsed.contentKey,
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            ))
        }
        return .sse(QwenProtocol.buildSiriTextSSE(
            answer: text,
            summary: "提示",
            continueURL: continueURL,
            sessionID: sessionID,
            resumed: resumed
        ))
    }
}

// MARK: - Native Network.framework TLS Listener

final class QwenBridgeTLSServer {
    private let identity: SecIdentity
    private let orchestrator: QwenBridgeOrchestrator
    private let queue = DispatchQueue(label: "MacOverseas.QwenBridge.TLS", attributes: .concurrent)
    private var listeners: [NWListener] = []
    private(set) var boundPort: UInt16 = 0

    init(identity: SecIdentity, orchestrator: QwenBridgeOrchestrator) {
        self.identity = identity
        self.orchestrator = orchestrator
    }

    func start(port: UInt16, bindIPv6: Bool = false) throws {
        let v4 = try makeListener(host: "127.0.0.1", port: port)
        listeners.append(v4)
        boundPort = try startListenerAndWaitReady(v4)
        if bindIPv6 && boundPort > 0 {
            if let v6 = try? makeListener(host: "::1", port: boundPort) {
                _ = try? startListenerAndWaitReady(v6)
                listeners.append(v6)
            }
        }
    }

    func stop() {
        for l in listeners { l.cancel() }
        listeners.removeAll()
    }

    private func makeListener(host: String, port: UInt16) throws -> NWListener {
        let tlsOpts = NWProtocolTLS.Options()
        guard let secID = sec_identity_create(identity) else {
            throw QwenBridgeCertError.invalidMaterial("sec_identity_create failed")
        }
        sec_protocol_options_set_local_identity(tlsOpts.securityProtocolOptions, secID)
        sec_protocol_options_set_min_tls_protocol_version(tlsOpts.securityProtocolOptions, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(tlsOpts.securityProtocolOptions, "http/1.1")

        let params = NWParameters(tls: tlsOpts)
        params.allowLocalEndpointReuse = true
        let endpointPort: NWEndpoint.Port = (port == 0) ? .any : (NWEndpoint.Port(rawValue: port) ?? .any)
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: endpointPort)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        return listener
    }

    private func startListenerAndWaitReady(_ listener: NWListener) throws -> UInt16 {
        let sem = DispatchSemaphore(value: 0)
        var startError: Error?
        var resolvedPort: UInt16 = 0
        var signaled = false
        let lock = NSLock()

        listener.stateUpdateHandler = { state in
            lock.lock()
            let already = signaled
            switch state {
            case .ready:
                resolvedPort = listener.port?.rawValue ?? 0
                signaled = true
                lock.unlock()
                if !already { sem.signal() }
            case .failed(let err):
                startError = err
                signaled = true
                lock.unlock()
                if !already { sem.signal() }
            default:
                lock.unlock()
            }
        }
        listener.start(queue: queue)
        if sem.wait(timeout: .now() + 5) == .timedOut {
            listener.cancel()
            throw QwenBridgeCertError.commandFailed("TLS listener timed out starting")
        }
        if let startError {
            listener.cancel()
            throw startError
        }
        return resolvedPort
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        var buffer = Data()

        func readMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, err in
                guard let self else { conn.cancel(); return }
                if let data, !data.isEmpty {
                    buffer.append(data)
                }
                switch QwenHTTPParser.tryParse(buffer) {
                case .complete(let request):
                    self.queue.async {
                        let responseBytes = self.orchestrator.handle(request)
                        conn.send(content: responseBytes, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            conn.cancel()
                        })
                    }
                case .invalid(let msg):
                    let bad = QwenHTTPResponse.plain(msg, statusCode: 400, reason: "Bad Request").serialize()
                    conn.send(content: bad, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                case .incomplete:
                    if isComplete || err != nil {
                        conn.cancel()
                    } else {
                        readMore()
                    }
                }
            }
        }

        readMore()
    }
}
