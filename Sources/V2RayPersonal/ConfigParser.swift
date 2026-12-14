import Foundation

enum ConfigParser {
    static func base64(_ input: String) -> Data? {
        let text = input.components(separatedBy: .whitespacesAndNewlines).joined()
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: text + String(repeating: "=", count: (4 - text.count % 4) % 4))
    }
    static func parse(_ input: String) throws -> [String: Any] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{feff}", with: "")
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            throw ProxyError.invalid(L("این لینک اشتراک است؛ باید دریافت شود، نه به‌عنوان JSON خوانده شود.", "This is a subscription URL and needs to be fetched."))
        }
        if text.hasPrefix("vmess://") { return try vmess(text) }
        if text.hasPrefix("ss://") { return try shadowsocks(text) }
        if text.hasPrefix("vless://") || text.hasPrefix("trojan://") { return try uri(text) }
        guard text.hasPrefix("{"), let bytes = text.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: bytes, options: [.json5Allowed]) as? [String: Any] else {
            throw ProxyError.invalid(L("کانفیگ معتبر نیست. لینک VLESS، VMess، Trojan، Shadowsocks یا JSON کلاینت وارد کنید.", "Enter a VLESS, VMess, Trojan, Shadowsocks link or Xray client JSON."))
        }
        return object
    }
    static func endpoint(_ input: String) -> String? {
        guard let object = try? parse(input), let outbounds = object["outbounds"] as? [[String: Any]] else { return nil }
        for outbound in outbounds {
            guard let settings = outbound["settings"] as? [String: Any] else { continue }
            for field in ["vnext", "servers"] {
                if let servers = settings[field] as? [[String: Any]], let host = servers.first?["address"] as? String { return host }
            }
        }
        return nil
    }
    static func displayName(_ input: String) -> String {
        if input.hasPrefix("vmess://"), let bytes = base64(String(input.dropFirst(8)).components(separatedBy: "#")[0]),
           let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any], let name = json["ps"] as? String, !name.isEmpty { return name }
        if let fragment = URLComponents(string: input)?.fragment, !fragment.isEmpty { return fragment }
        if let object = try? parse(input) { for key in ["remarks", "ps", "name"] { if let name = object[key] as? String, !name.isEmpty { return name } } }
        return endpoint(input) ?? "Xray"
    }
    private static func uri(_ text: String) throws -> [String: Any] {
        guard let url = URLComponents(string: text), let host = url.host, !host.isEmpty,
              let user = url.user, !user.isEmpty, let port = url.port, (1...65535).contains(port) else {
            throw ProxyError.invalid(L("آدرس، شناسه یا پورت لینک معتبر نیست.", "Invalid server address, credential or port."))
        }
        var query: [String: String] = [:]
        for item in url.queryItems ?? [] { query[item.name] = item.value ?? "" }
        let isTrojan = url.scheme == "trojan"
        var account: [String: Any] = isTrojan ? ["address": host, "port": port, "password": user] : ["id": user, "encryption": query["encryption"] ?? "none"]
        if let flow = query["flow"], !flow.isEmpty { account["flow"] = flow }
        let settings: [String: Any] = isTrojan ? ["servers": [account]] : ["vnext": [["address": host, "port": port, "users": [account]]]]
        let stream = try transport(query, host: host, defaultSecurity: isTrojan ? "tls" : "none")
        return ["outbounds": [["tag": "proxy", "protocol": isTrojan ? "trojan" : "vless", "settings": settings, "streamSettings": stream]]]
    }
    private static func vmess(_ text: String) throws -> [String: Any] {
        let encoded = String(text.dropFirst(8)).components(separatedBy: "#")[0]
        guard let data = base64(encoded), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let host = json["add"] as? String, !host.isEmpty, let id = json["id"] as? String, !id.isEmpty else {
            throw ProxyError.invalid(L("لینک VMess معتبر نیست.", "Invalid VMess link."))
        }
        func string(_ key: String, _ fallback: String = "") -> String { json[key] as? String ?? (json[key] as? NSNumber)?.stringValue ?? fallback }
        guard let port = Int(string("port")), (1...65535).contains(port) else { throw ProxyError.invalid("Invalid VMess port") }
        var query = ["type": string("net", "tcp"), "security": string("tls", "none"), "sni": string("sni", host),
                     "host": string("host"), "path": string("path", "/"), "fp": string("fp"), "alpn": string("alpn"), "headerType": string("type", "none")]
        if query["security"] == "" { query["security"] = "none" }
        if query["type"] == "grpc" { query["serviceName"] = string("path") }
        let stream = try transport(query, host: host, defaultSecurity: "none")
        let user: [String: Any] = ["id": id, "alterId": Int(string("aid", "0")) ?? 0, "security": string("scy", "auto")]
        return ["outbounds": [["tag": "proxy", "protocol": "vmess", "settings": ["vnext": [["address": host, "port": port, "users": [user]]]], "streamSettings": stream]]]
    }
    private static func shadowsocks(_ text: String) throws -> [String: Any] {
        let fragment = text.components(separatedBy: "#").dropFirst().joined(separator: "#")
        var body = String(text.dropFirst(5)).components(separatedBy: "#")[0]
        if !body.contains("@"), let bytes = base64(body), let decoded = String(data: bytes, encoding: .utf8) { body = decoded }
        guard let at = body.lastIndex(of: "@") else { throw ProxyError.invalid("Invalid Shadowsocks URL") }
        var credential = String(body[..<at]).removingPercentEncoding ?? String(body[..<at])
        if !credential.contains(":"), let data = base64(credential), let value = String(data: data, encoding: .utf8) { credential = value }
        let parts = credential.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let tail = String(body[body.index(after: at)...])
        guard parts.count == 2, let server = URLComponents(string: "ss://" + tail), let host = server.host,
              let port = server.port, (1...65535).contains(port) else { throw ProxyError.invalid("Invalid Shadowsocks server") }
        guard !(server.queryItems ?? []).contains(where: { $0.name == "plugin" && !($0.value ?? "").isEmpty }) else {
            throw ProxyError.invalid(L("افزونهٔ Shadowsocks این لینک پشتیبانی نمی‌شود.", "This Shadowsocks plugin is not supported."))
        }
        return ["remarks": fragment.removingPercentEncoding ?? fragment, "outbounds": [["tag": "proxy", "protocol": "shadowsocks", "settings": ["servers": [["address": host, "port": port, "method": String(parts[0]), "password": String(parts[1])]]]]]]
    }
    private static func transport(_ query: [String: String], host: String, defaultSecurity: String) throws -> [String: Any] {
        func q(_ key: String, _ fallback: String = "") -> String { let value = query[key] ?? ""; return value.isEmpty ? fallback : value }
        let network = q("type", "tcp")
        let security = q("security", defaultSecurity)
        guard ["tcp", "raw", "ws", "grpc", "xhttp", "splithttp", "httpupgrade"].contains(network), ["none", "tls", "reality"].contains(security) else {
            throw ProxyError.invalid(L("نوع انتقال یا امنیت این لینک پشتیبانی نمی‌شود؛ JSON کامل وارد کنید.", "Unsupported transport/security. Import full Xray JSON."))
        }
        guard !["1", "true"].contains(q("allowInsecure").lowercased()), !["1", "true"].contains(q("insecure").lowercased()) else {
            throw ProxyError.invalid(L("این لینک تأیید گواهی را خاموش می‌کند. نسخهٔ دارای گواهی معتبر یا JSON آگاهانهٔ خودتان را وارد کنید.", "This link disables certificate verification. Use a valid certificate or your own explicit JSON."))
        }
        var stream: [String: Any] = ["network": network == "splithttp" ? "xhttp" : network, "security": security]
        if security == "tls" {
            var tls: [String: Any] = ["serverName": q("sni", q("peer", host))]
            if !q("fp").isEmpty { tls["fingerprint"] = q("fp") }
            if !q("alpn").isEmpty { tls["alpn"] = q("alpn").split(separator: ",").map(String.init) }
            stream["tlsSettings"] = tls
        } else if security == "reality" {
            guard !q("pbk").isEmpty else { throw ProxyError.invalid("Missing Reality public key") }
            stream["realitySettings"] = ["serverName": q("sni", host), "fingerprint": q("fp", "chrome"),
                                          "publicKey": q("pbk"), "shortId": q("sid"), "spiderX": q("spx", "/")]
        }
        switch network {
        case "ws", "httpupgrade":
            var settings: [String: Any] = ["path": q("path", "/")]
            if !q("host").isEmpty { settings[network == "ws" ? "headers" : "host"] = network == "ws" ? ["Host": q("host")] as Any : q("host") as Any }
            if let ed = Int(q("ed")), ed > 0, network == "ws" { settings["maxEarlyData"] = ed; settings["earlyDataHeaderName"] = q("eh", "Sec-WebSocket-Protocol") }
            stream[network == "ws" ? "wsSettings" : "httpupgradeSettings"] = settings
        case "grpc": stream["grpcSettings"] = ["serviceName": q("serviceName", q("path")), "multiMode": q("mode") == "multi", "authority": q("authority")]
        case "xhttp", "splithttp":
            var settings: [String: Any] = ["path": q("path", "/"), "host": q("host"), "mode": q("mode", "auto")]
            if !q("extra").isEmpty, let data = q("extra").data(using: .utf8), let extra = try JSONSerialization.jsonObject(with: data) as? [String: Any] { settings["extra"] = extra }
            stream["xhttpSettings"] = settings
        default:
            if q("headerType", "none") != "none" {
                guard q("headerType") == "http" else { throw ProxyError.invalid("Unsupported TCP header type") }
                stream["tcpSettings"] = ["header": ["type": "http", "request": ["path": [q("path", "/")], "headers": ["Host": q("host", host).split(separator: ",").map(String.init)]]]]
            }
        }
        return stream
    }
}
