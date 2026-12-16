import Foundation
import CryptoKit
@main struct Checks {
    @MainActor static func main() async throws {
        let user = "11111111-1111-4111-8111-111111111111"
        let basic = "vless://\(user)@example.com:443?type=ws&security=tls&sni=example.com&path=%2Forbit#Test%20Route"
        let stream = ((try ConfigParser.parse(basic))["outbounds"] as! [[String: Any]])[0]["streamSettings"] as! [String: Any]
        precondition((stream["wsSettings"] as? [String: Any])?["path"] as? String == "/orbit")
        precondition(AppModel.name(for: basic) == "Test Route")
        let encoded = Data((basic + "\n" + basic + "\nhy2://unsupported").utf8).base64EncodedString()
        let (entries, rejected) = try AppModel.subscriptionEntries(Data(encoded.utf8))
        precondition(entries.count == 1 && rejected == 1)
        do { _ = try AppModel.subscriptionEntries(Data("<html>login</html>".utf8)); fatalError("HTML accepted") } catch { }
        precondition(AppModel.subscriptionURL(" https://example.com:2096/sub/TEST\n") != nil)
        precondition(AppModel.subscriptionURL(basic) == nil)
        precondition(AppModel.validDNS("1.1.1.1")); precondition(AppModel.validDNS("2606:4700:4700::1111"))
        precondition(!AppModel.validDNS("not a DNS"))
        let ss = "ss://" + Data("aes-128-gcm:password".utf8).base64EncodedString() + "@example.com:443#DE"
        let vmess: [String: Any] = ["v": "2", "ps": "NL test", "add": "example.com", "port": "443", "id": user, "aid": "0", "net": "ws", "path": "/orbit", "tls": "tls", "sni": "example.com"]
        let vmessLink = "vmess://" + (try JSONSerialization.data(withJSONObject: vmess)).base64EncodedString()
        let publicKey = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let fixtures = [basic, ss, vmessLink,
            "trojan://password@example.com:443?security=tls&type=grpc&serviceName=orbit&sni=example.com#FR",
            "vless://\(user)@example.com:443?type=xhttp&security=tls&path=%2Forbit&mode=auto",
            "vless://\(user)@example.com:443?type=tcp&security=reality&sni=example.com&fp=chrome&pbk=\(publicKey)&sid=aa&flow=xtls-rprx-vision",
            "vless://\(user)@example.com:443?type=httpupgrade&security=tls&path=%2Forbit&host=example.com"]
        for (index, fixture) in fixtures.enumerated() {
            let config = try ProxyController.preparedConfig(fixture, dnsServer: "1.1.1.1", metricsPort: 11111)
            try JSONSerialization.data(withJSONObject: config).write(to: URL(fileURLWithPath: "work/checks/config-\(index).json"))
            precondition(ConfigParser.endpoint(fixture) == "example.com")
        }
        let old = Data("{\"profiles\":[{\"id\":\"11111111-1111-4111-8111-111111111111\",\"name\":\"Old\",\"content\":\"{}\"}],\"subscriptions\":[]}".utf8)
        let vault = try JSONDecoder().decode(ProfileVault.self, from: old)
        precondition(vault.profiles.count == 1 && vault.profiles[0].countryCode == nil)
        precondition(Country.hint("🇩🇪 Server") == "DE")
        precondition(Country.hint("سرور هلند") == nil)
        precondition(Country.hint("server in space") == nil)
        precondition(Country.flag("US") == "🇺🇸")
        let profile = ServerProfile(name: "My server", content: basic + "🇩🇪")
        precondition(profile.flag == "🇩🇪")
        let namedProfile = ServerProfile(name: "🇳🇱 Netherlands", content: basic)
        precondition(namedProfile.flag == "🇳🇱")
        let plainProfile = ServerProfile(name: "Germany", content: basic)
        precondition(plainProfile.flag == "🌐")
        let snapshot = SystemProxyManager.fields("Enabled: No\nServer: 127.0.0.1\nPort: 10808\nAuthenticated Proxy Enabled: 0")
        precondition(snapshot["Port"] == "10808")
        precondition(SystemProxyManager.shellQuote("a'b") == "'a'\\''b'")
        let subscriptionID = UUID()
        let manual = ServerProfile(name: "Manual", content: basic)
        let subscribed = ServerProfile(name: "Sub", content: basic, subscriptionID: subscriptionID)
        let sorted = AppModel.filtered([manual, subscribed], group: "all", sorted: true, results: [manual.id: LatencyResult(milliseconds: 200), subscribed.id: LatencyResult(milliseconds: 50)])
        precondition(sorted.first?.id == subscribed.id)
        precondition(AppModel.filtered([manual, subscribed], group: subscriptionID.uuidString, sorted: false, results: [:]).count == 1)
        precondition(AppModel.filtered([manual, subscribed], group: "manual", sorted: false, results: [:]).first?.id == manual.id)
        for forbidden: [String: Any] in [["outbounds": [["protocol": "vless", "streamSettings": ["tlsSettings": ["allowInsecure": true]]]]], ["outbounds": [["protocol": "freedom"]], "lua": "evil"], ["outbounds": [["protocol": "freedom", "certificateFile": "/private/key"]]]] {
            do { try ConfigSecurity.validate(forbidden); fatalError("Unsafe profile accepted") } catch { }
        }
        precondition(!ConfigSecurity.redact("password: secret https://example.com/sub/private 11111111-1111-4111-8111-111111111111").contains("secret"))
        precondition(!ConfigSecurity.environment(assets: URL(fileURLWithPath: "/tmp")).keys.contains("HOME"))
        print("PASS: subscription filters/stable latency sort; unsafe TLS/scripts/local files rejected; log redaction; child environment")
        precondition(EnergyPolicy().metricsInterval == 2)
        precondition(EnergyPolicy(visible: false).metricsInterval == nil)
        precondition(EnergyPolicy(sleeping: true).metricsInterval == nil)
        precondition(EnergyPolicy(lowPower: true).metricsInterval == 5)
        precondition(EnergyPolicy(lowPower: true).animate)
        precondition(EnergyPolicy(lowPower: true).frameInterval == 1.0 / 12)
        precondition(!EnergyPolicy(visible: false).animate)
        precondition(EnergyPolicy(thermalPressure: true).metricsInterval == 10)
        precondition(EnergyPolicy(lowPower: true).probeConcurrency == 1)
        print("PASS: visible/hidden/sleep/low-power/thermal energy policies")
        let globalInput = "vless://11111111-1111-4111-8111-111111111111@203.0.113.1:443?security=tls&sni=example.com&type=ws&path=%2Ftest"
        let tunnelProfile = try GlobalTunnel.prepare(globalInput, interface: "en0")
        let tunnelJSON = try ConfigParser.parse(tunnelProfile.configuration)
        let tunnelOutbound = (tunnelJSON["outbounds"] as! [[String: Any]])[0]
        let tunnelStream = tunnelOutbound["streamSettings"] as! [String: Any]
        precondition((tunnelStream["sockopt"] as! [String: Any])["interface"] as? String == "en0")
        precondition((tunnelStream["tlsSettings"] as! [String: Any])["serverName"] as? String == "example.com")
        precondition((tunnelJSON["outbounds"] as! [[String: Any]]).count == 1)
        do { _ = try GlobalTunnel.prepare(globalInput, interface: "utun4"); fatalError("Recursive tunnel accepted") } catch { }
        do { _ = try GlobalTunnel.prepare(globalInput, interface: "en0;id"); fatalError("Invalid interface accepted") } catch { }
        let prepared = try ProxyController.preparedConfig(tunnelProfile.configuration, dnsServer: nil, metricsPort: 11111)
        try JSONSerialization.data(withJSONObject: prepared).write(to: URL(fileURLWithPath: "work/tun/user-runtime.json"))
        print("PASS: TUN endpoint pinning/interface binding/TLS SNI preservation; single proxy routing; recursive/invalid interface rejection")
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [FixtureProtocol.self]
        let fetched = try await SubscriptionClient.fetch(URL(string: "https://fixture.invalid/good")!, allowHTTP: false, ownProxy: false, configuration: sessionConfig)
        precondition(String(data: fetched, encoding: .utf8) == "chunk-one\nchunk-two")
        for path in ["forbidden", "large"] {
            do {
                _ = try await SubscriptionClient.fetch(URL(string: "https://fixture.invalid/" + path)!, allowHTTP: false, ownProxy: false, configuration: sessionConfig)
                fatalError("Bad subscription response accepted")
            } catch { }
        }
        let client = SubscriptionClient(allowHTTP: false)
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: URL(string: "https://fixture.invalid")!)
        var allowed = true
        client.urlSession(session, task: task, willPerformHTTPRedirection: HTTPURLResponse(url: URL(string: "https://fixture.invalid")!, statusCode: 302, httpVersion: nil, headerFields: nil)!, newRequest: URLRequest(url: URL(string: "http://fixture.invalid")!)) { allowed = $0 != nil }
        precondition(!allowed)
        session.invalidateAndCancel()
        print("PASS: bounded subscription transport, HTTP errors/size limit and downgrade rejection")
        print("PASS: 7 protocol/transport fixtures; endpoint/name; subscription autodetection/base64/dedup/error; DNS; vault migration; profile flag avatars; proxy field parsing and shell quoting")
    }
}

private final class FixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        let code = path == "/forbidden" ? 403 : 200
        let fields = path == "/large" ? ["Content-Length": "3000000"] : ["Content-Type": "text/plain"]
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: fields)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if path == "/good" {
            client?.urlProtocol(self, didLoad: Data("chunk-one\n".utf8))
            client?.urlProtocol(self, didLoad: Data("chunk-two".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
