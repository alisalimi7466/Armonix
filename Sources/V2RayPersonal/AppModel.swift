import SwiftUI
import Combine
import CryptoKit
import Security
import AppKit

func L(_ fa: String, _ en: String) -> String {
    UserDefaults.standard.string(forKey: "language") == "en" ? en : fa
}

struct ServerProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var content: String
    var subscriptionID: UUID?
    var countryCode: String?
    var countrySource: String?
    var endpoint: String { ConfigParser.endpoint(content) ?? "Xray JSON" }
    var flagCode: String? {
        Country.hint(name) ?? Country.hint(ConfigParser.displayName(content))
    }
    var flag: String { Country.flag(flagCode) }
    var countryName: String { Country.name(flagCode) }

}
struct Subscription: Codable, Identifiable {
    var id = UUID()
    var name: String
    var url: String
    var updatedAt: Date?
}
struct ProfileVault: Codable {
    var profiles: [ServerProfile] = []
    var subscriptions: [Subscription] = []
    var selectedID: UUID?
}

enum SecureStore {
    static let service = "local.personal.V2RayPersonal"
    static func read(_ account: String) throws -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        let code = SecItemCopyMatching(query as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess else { throw ProxyError.invalid("Keychain: \(code)") }
        return result as? Data
    }
    static func write(_ data: Data, account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let code = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if code == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw ProxyError.invalid("Keychain: \(added)") }
        } else if code != errSecSuccess { throw ProxyError.invalid("Keychain: \(code)") }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var vault = ProfileVault()
    @Published var notice: String?
    @Published var importing = false
    @Published var testing = false
    @Published var selectedGroup = "all"
    @Published var sortByLatency = false
    @Published var latencyResults: [UUID: LatencyResult] = [:]
    @Published var pinging = false
    @Published var pingTotal = 0
    @Published var pingCompleted = 0
    @Published var probingIDs: Set<UUID> = []
    var probeConcurrency = 3
    private var speedTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var pingGeneration = UUID()
    var filteredProfiles: [ServerProfile] { Self.filtered(vault.profiles, group: selectedGroup, sorted: sortByLatency, results: latencyResults) }
    static func filtered(_ profiles: [ServerProfile], group: String, sorted: Bool, results: [UUID: LatencyResult]) -> [ServerProfile] {
        let visible = profiles.filter { group == "all" || (group == "manual" ? $0.subscriptionID == nil : $0.subscriptionID?.uuidString == group) }
        guard sorted else { return visible }
        return visible.enumerated().sorted { a, b in
            let first = results[a.element.id]?.milliseconds ?? .infinity
            let second = results[b.element.id]?.milliseconds ?? .infinity
            return first == second ? a.offset < b.offset : first < second
        }.map(\.element)
    }
    func subscriptionLabel(_ subscription: Subscription) -> String {
        let index = (vault.subscriptions.firstIndex { $0.id == subscription.id } ?? 0) + 1
        return L("ساب \(index)", "Sub \(index)") + " · " + subscription.name
    }
    func stopPings() {
        pingGeneration = UUID(); pingTask?.cancel(); pingTask = nil
        pinging = false; probingIDs = []
    }
    func ping(_ profiles: [ServerProfile]) {
        guard !pinging, !profiles.isEmpty else { return }
        let token = UUID(); pingGeneration = token
        pinging = true; pingTotal = profiles.count; pingCompleted = 0
        sortByLatency = true
        for profile in profiles { latencyResults[profile.id] = nil }
        let concurrency = probeConcurrency
        pingTask = Task { [weak self] in
            await withTaskGroup(of: (UUID, LatencyResult).self) { group in
                var iterator = profiles.makeIterator()
                for _ in 0..<concurrency {
                    if let profile = iterator.next() { self?.probingIDs.insert(profile.id); group.addTask { (profile.id, await LatencyProbe.measure(profile)) } }
                }
                while let (id, result) = await group.next() {
                    guard let self, self.pingGeneration == token, !Task.isCancelled else { group.cancelAll(); return }
                    self.probingIDs.remove(id)
                    self.latencyResults[id] = result
                    self.pingCompleted += 1
                    if let profile = iterator.next() { self.probingIDs.insert(profile.id); group.addTask { (profile.id, await LatencyProbe.measure(profile)) } }
                }
            }
            guard let self, self.pingGeneration == token else { return }
            self.pinging = false; self.probingIDs = []
        }
    }
    @Published var runningProfile: ServerProfile?
    @Published var connecting = false
    @Published var proxyBusy = false
    @Published var systemProxyActive = false
    @Published var tunnelActive = false
    @Published var connectionMode = UserDefaults.standard.string(forKey: "connectionMode") ?? "proxy" {
        didSet { UserDefaults.standard.set(connectionMode, forKey: "connectionMode") }
    }
    @Published var needsProxyRecovery = false
    @Published var useSystemProxy = UserDefaults.standard.object(forKey: "useSystemProxy") as? Bool ?? true {
        didSet { UserDefaults.standard.set(useSystemProxy, forKey: "useSystemProxy") }
    }
    @Published var allowHTTPSubscription = UserDefaults.standard.bool(forKey: "allowHTTPSubscription") {
        didSet { UserDefaults.standard.set(allowHTTPSubscription, forKey: "allowHTTPSubscription") }
    }
    @Published var testStage = ""
    @Published var testDownload: Double?
    @Published var testUpload: Double?
    @Published var latency: Double?
    @Published var testDate: Date?
    @Published var publicKey = ""
    @Published var deviceID = ""
    @Published var language = UserDefaults.standard.string(forKey: "language") ?? "fa" {
        didSet { UserDefaults.standard.set(language, forKey: "language") }
    }
    @Published var appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        didSet { UserDefaults.standard.set(appearance, forKey: "appearance") }
    }
    @Published var dnsMode = UserDefaults.standard.string(forKey: "dnsMode") ?? "config" {
        didSet { UserDefaults.standard.set(dnsMode, forKey: "dnsMode") }
    }
    @Published var customDNS = UserDefaults.standard.string(forKey: "customDNS") ?? "1.1.1.1" {
        didSet { UserDefaults.standard.set(customDNS, forKey: "customDNS") }
    }
    @Published var reducedMotion = UserDefaults.standard.bool(forKey: "reducedMotion") {
        didSet { UserDefaults.standard.set(reducedMotion, forKey: "reducedMotion") }
    }
    private var storageLoaded = false
    var selected: ServerProfile? { vault.profiles.first { $0.id == vault.selectedID } }
    var colorScheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }

    private var tunnelStatus: AnyCancellable?
    init() {
        tunnelStatus = GlobalTunnel.shared.$active.removeDuplicates().sink { [weak self] active in
            guard let self else { return }
            self.tunnelActive = active
            self.needsProxyRecovery = GlobalTunnel.shared.session != nil || SystemProxyManager.shared.pending != nil
        }
        // Keychain is opened on first appearance so UI can render before any system prompt.
    }
    func load() {
        needsProxyRecovery = SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil
        guard !storageLoaded else { return }
        do {
            if let data = try SecureStore.read("profiles-v1") { vault = try JSONDecoder().decode(ProfileVault.self, from: data) }
            let key: Curve25519.Signing.PrivateKey
            if let data = try SecureStore.read("device-signing-key") {
                key = try Curve25519.Signing.PrivateKey(rawRepresentation: data)
            } else {
                key = Curve25519.Signing.PrivateKey()
                try SecureStore.write(key.rawRepresentation, account: "device-signing-key")
            }
            publicKey = key.publicKey.rawRepresentation.base64EncodedString()
            // Installation-scoped identity; never a hardware serial number.
            deviceID = SHA256.hash(data: key.publicKey.rawRepresentation).prefix(16).map { String(format: "%02x", $0) }.joined()
            if let saved = UserDefaults.standard.string(forKey: "selected-profile-id"), let id = UUID(uuidString: saved), vault.profiles.contains(where: { $0.id == id }) { vault.selectedID = id }
            storageLoaded = true
        } catch { notice = L("خواندن ذخیره‌سازی امن ممکن نشد: ", "Secure storage unavailable: ") + error.localizedDescription }
    }
    private func commit(_ next: ProfileVault) throws {
        guard storageLoaded else { throw ProxyError.invalid(L("ابتدا دسترسی Keychain را تأیید کنید.", "Allow Keychain access first.")) }
        guard next.profiles.count <= 5000 else { throw ProxyError.invalid(L("حداکثر ۵۰۰۰ کانفیگ قابل ذخیره است.", "Maximum 5,000 profiles.")) }
        try SecureStore.write(JSONEncoder().encode(next), account: "profiles-v1")
        vault = next
    }
    func select(_ id: UUID) {
        guard storageLoaded, vault.profiles.contains(where: { $0.id == id }) else { return }
        vault.selectedID = id
        UserDefaults.standard.set(id.uuidString, forKey: "selected-profile-id")
    }
    func remove(_ id: UUID) {
        do {
            var next = vault
            next.profiles.removeAll { $0.id == id }
            if next.selectedID == id { next.selectedID = next.profiles.first?.id }
            try commit(next)
        } catch { notice = error.localizedDescription }
    }
    func removeSubscription(_ id: UUID) {
        do {
            var next = vault
            if selectedGroup == id.uuidString { selectedGroup = "all" }
            next.subscriptions.removeAll { $0.id == id }
            next.profiles.removeAll { $0.subscriptionID == id }
            if !next.profiles.contains(where: { $0.id == next.selectedID }) { next.selectedID = next.profiles.first?.id }
            try commit(next)
        } catch { notice = error.localizedDescription }
    }
    func addProfile(name: String, content: String) throws {
        guard content.utf8.count <= 2_097_152 else { throw ProxyError.invalid(L("کانفیگ بیش از ۲ مگابایت است.", "Configuration exceeds 2 MB.")) }
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        try Self.validate(clean)
        var next = vault
        next.profiles.append(ServerProfile(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Self.name(for: clean) : name, content: clean))
        if next.selectedID == nil { next.selectedID = next.profiles.last?.id }
        try commit(next)
    }
    static func validate(_ content: String) throws {
        let object = try ProxyController.parse(content)
        try ConfigSecurity.validate(object)
        guard let outbounds = object["outbounds"] as? [[String: Any]], !outbounds.isEmpty,
              outbounds.allSatisfy({ $0["protocol"] is String }) else {
            throw ProxyError.invalid(L("JSON کلاینت Xray باید outbounds معتبر داشته باشد.", "Xray client JSON must contain valid outbounds."))
        }
    }
    static func name(for content: String) -> String { ConfigParser.displayName(content) }

    static func subscriptionURL(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }
    static func subscriptionEntries(_ data: Data) throws -> ([String], Int) {
        guard var text = String(data: data, encoding: .utf8) else { throw ProxyError.invalid(L("اشتراک متن UTF-8 نیست.", "Subscription is not UTF-8 text.")) }
        text = text.replacingOccurrences(of: "\u{feff}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = text.components(separatedBy: .whitespacesAndNewlines).joined()
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = compact + String(repeating: "=", count: (4 - compact.count % 4) % 4)
        if !text.hasPrefix("{"), !text.hasPrefix("["), !text.contains("://"),
           let decoded = Data(base64Encoded: padded), let value = String(data: decoded, encoding: .utf8) { text = value }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.lowercased().hasPrefix("<!doctype"), !text.lowercased().hasPrefix("<html") else {
            throw ProxyError.invalid(L("سرور به‌جای کانفیگ صفحهٔ وب برگرداند؛ لینک مستقیم اشتراک را وارد کنید.", "Server returned a web page. Use a direct subscription URL."))
        }
        let candidates: [String]
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") {
            guard let bytes = text.data(using: .utf8), let list = try JSONSerialization.jsonObject(with: bytes, options: [.json5Allowed]) as? [[String: Any]] else {
                throw ProxyError.invalid(L("آرایهٔ JSON اشتراک معتبر نیست.", "Invalid JSON subscription array."))
            }
            candidates = try list.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
        } else if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") { candidates = [text] }
        else { candidates = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !$0.hasPrefix("#") } }
        guard candidates.count <= 1000 else { throw ProxyError.invalid(L("اشتراک بیش از ۱۰۰۰ ورودی دارد.", "Subscription exceeds 1,000 entries.")) }
        var accepted: [String] = []
        var rejected = 0
        for item in candidates {
            do { try validate(item); if !accepted.contains(item) { accepted.append(item) } }
            catch { rejected += 1 }
        }
        guard !accepted.isEmpty else { throw ProxyError.invalid(L("اشتراک کانفیگ قابل پشتیبانی ندارد؛ VLESS، VMess، Trojan، Shadowsocks یا JSON کلاینت لازم است.", "No supported configs. Use VLESS, VMess, Trojan, Shadowsocks or Xray JSON.")) }
        return (accepted, rejected)
    }
    func fetchSubscription(name: String, address: String, existingID: UUID? = nil, proxyAvailable: Bool = false) async throws {
        guard !importing else { return }
        guard let url = Self.subscriptionURL(address), url.user == nil, url.password == nil else {
            throw ProxyError.invalid(L("لینک اشتراک HTTP یا HTTPS معتبر وارد کنید.", "Enter a valid HTTP or HTTPS subscription URL."))
        }
        guard url.scheme?.lowercased() == "https" || allowHTTPSubscription else {
            throw ProxyError.invalid(L("این لینک HTTP بدون رمزگذاری است. در تنظیمات، اجازهٔ اشتراک HTTP را فعال کنید یا لینک HTTPS بگیرید.", "Unencrypted HTTP subscription. Enable HTTP subscriptions in settings or use HTTPS."))
        }
        importing = true
        defer { importing = false }
        let data: Data
        do { data = try await SubscriptionClient.fetch(url, allowHTTP: allowHTTPSubscription, ownProxy: false) }
        catch {
            guard proxyAvailable else { throw error }
            data = try await SubscriptionClient.fetch(url, allowHTTP: allowHTTPSubscription, ownProxy: true)
        }
        let (entries, skipped) = try Self.subscriptionEntries(data)
        var next = vault
        let id = existingID ?? UUID()
        let oldSelected = next.profiles.first { $0.id == next.selectedID }
        let oldProfiles = next.profiles.filter { $0.subscriptionID == id }
        next.profiles.removeAll { $0.subscriptionID == id }
        for entry in entries {
            let previous = oldProfiles.first { $0.content == entry }
            next.profiles.append(ServerProfile(id: previous?.id ?? UUID(), name: Self.name(for: entry), content: entry, subscriptionID: id, countryCode: previous?.countryCode, countrySource: previous?.countrySource))
        }
        let subscription = Subscription(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (url.host ?? "Subscription") : name, url: url.absoluteString, updatedAt: Date())
        if let index = next.subscriptions.firstIndex(where: { $0.id == id }) { next.subscriptions[index] = subscription }
        else { next.subscriptions.append(subscription) }
        if !next.profiles.contains(where: { $0.id == next.selectedID }) {
            next.selectedID = next.profiles.first { $0.subscriptionID == oldSelected?.subscriptionID }?.id ?? next.profiles.first?.id
        }
        try commit(next)
        if existingID == nil { selectedGroup = id.uuidString }
        notice = L("\(entries.count) کانفیگ ذخیره شد؛ \(skipped) ورودی پشتیبانی‌نشده کنار گذاشته شد.", "Saved \(entries.count) configs; skipped \(skipped) unsupported entries.")
    }
    func start(_ engine: ProxyController, override: String? = nil) throws {
        guard let selected else { throw ProxyError.invalid(L("ابتدا یک کانفیگ اضافه و انتخاب کنید.", "Add and select a configuration first.")) }
        if dnsMode == "custom" {
            let dns = customDNS.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.validDNS(dns) else { throw ProxyError.invalid(L("یک IP یا آدرس HTTPS برای DNS وارد کنید.", "Enter an IP address or HTTPS DNS URL.")) }
            engine.dnsServer = dns
        } else { engine.dnsServer = dnsMode == "cloudflare" ? "1.1.1.1" : dnsMode == "google" ? "8.8.8.8" : nil }
        testDownload = nil; testUpload = nil; latency = nil; testDate = nil
        if override != nil { engine.dnsServer = nil }
        runningProfile = selected
        engine.configuration = override ?? selected.content
        engine.start()
    }
    func connect(_ engine: ProxyController) async {
        guard !connecting, !engine.busy, !proxyBusy else { return }
        connecting = true
        defer { connecting = false }
        do {
            if SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil { try await restoreProxy() }
            var prepared: String?
            if connectionMode == "tun" {
                guard let selected else { throw ProxyError.invalid(L("سرور انتخاب کنید.", "Select a server.")) }
                let content = selected.content
                prepared = try await Task.detached(priority: .userInitiated) {
                    try GlobalTunnel.prepare(content, interface: GlobalTunnel.physicalInterface()).configuration
                }.value
            }
            try start(engine, override: prepared)
            if connectionMode == "tun" { engine.dnsServer = nil }
            guard engine.busy else { notice = engine.message; return }
            let token = engine.sessionID
            for _ in 0..<45 {
                guard engine.sessionID == token, engine.busy else { return }
                if engine.ready { break }
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            guard engine.sessionID == token, engine.ready else { return }
            await finishConnection(engine, token: token)
        } catch { notice = error.localizedDescription }
    }
    func retryConnection(_ engine: ProxyController) async {
        guard !connecting, !proxyBusy, engine.ready else { return }
        connecting = true
        defer { connecting = false }
        await finishConnection(engine, token: engine.sessionID)
    }
    private func finishConnection(_ engine: ProxyController, token: UUID) async {
        await engine.verifyInternet()
        guard engine.sessionID == token, engine.internetReady else { return }
        if connectionMode == "tun" && !tunnelActive {
            proxyBusy = true
            defer { proxyBusy = false; needsProxyRecovery = GlobalTunnel.shared.session != nil }
            do {
                try await GlobalTunnel.shared.enable()
                guard engine.sessionID == token, engine.ready else { try await GlobalTunnel.shared.stop(); return }
                tunnelActive = true
            }
            catch { notice = error.localizedDescription }
        } else if connectionMode != "tun" && useSystemProxy && !systemProxyActive {
            proxyBusy = true
            defer { proxyBusy = false; needsProxyRecovery = SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil }
            do {
                try await SystemProxyManager.shared.enable()
                systemProxyActive = true
            } catch { notice = error.localizedDescription }
        }
    }
    func disconnect(_ engine: ProxyController) async {
        guard !proxyBusy else { return }
        do {
            try await restoreProxy()
            engine.stop()
            runningProfile = nil
        } catch { notice = error.localizedDescription }
    }
    func restoreProxy() async throws {
        proxyBusy = true
        defer { proxyBusy = false; needsProxyRecovery = SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil }
        try await GlobalTunnel.shared.stop()
        tunnelActive = false
        try await SystemProxyManager.shared.restore()
        systemProxyActive = false
    }
    func handleCoreStopped() async {
        guard !proxyBusy else { return }
        guard SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil else { return }
        do { try await restoreProxy() } catch { notice = error.localizedDescription }
    }
    static func validDNS(_ text: String) -> Bool {
        var ipv4 = in_addr(); var ipv6 = in6_addr()
        if inet_pton(AF_INET, text, &ipv4) == 1 || inet_pton(AF_INET6, text, &ipv6) == 1 { return true }
        return URLComponents(string: text).map { $0.scheme == "https" && $0.host != nil && $0.user == nil && $0.password == nil } ?? false
    }
    func startSpeedTest(_ engine: ProxyController) {
        guard !testing else { return }
        speedTask = Task { [weak self] in await self?.speedTest(engine) }
    }
    func stopOptionalWork() {
        stopPings()
        speedTask?.cancel(); speedTask = nil
    }
    func speedTest(_ engine: ProxyController) async {
        guard engine.ready, !testing else { return }
        testing = true
        testDownload = nil; testUpload = nil; latency = nil; testDate = nil
        defer { testing = false; testStage = "" }
        do {
            testStage = L("اندازه‌گیری پاسخ…", "Measuring response…")
            let first = try await CurlProbe.run(["https://speed.cloudflare.com/__down?bytes=0"])
            guard engine.ready else { return }
            latency = first["time_starttransfer"] * 1000
            testStage = L("آزمون دانلود…", "Testing download…")
            let down = try await CurlProbe.run(["https://speed.cloudflare.com/__down?bytes=5000000"])
            guard engine.ready else { return }
            testDownload = down["speed_download"] * 8 / 1_000_000
            testStage = L("آزمون آپلود…", "Testing upload…")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(count: 1_000_000).write(to: file, options: .atomic)
            defer { try? FileManager.default.removeItem(at: file) }
            let up = try await CurlProbe.run(["--data-binary", "@" + file.path, "https://speed.cloudflare.com/__up"])
            guard engine.ready else { return }
            testUpload = up["speed_upload"] * 8 / 1_000_000
            testDate = Date()
            notice = L("آزمون سرعت کامل شد.", "Speed test completed.")
        } catch { if !Task.isCancelled { notice = L("آزمون سرعت ناموفق: ", "Speed test failed: ") + error.localizedDescription } }
    }
    func copy(_ value: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string) }
}

struct ProbeResult: Sendable {
    var values: [String: Double]
    subscript(_ key: String) -> Double { values[key] ?? 0 }
}
enum CurlProbe {
    static func run(_ arguments: [String], timeout: Int = 25, proxyPort: UInt16 = 10808) async throws -> ProbeResult {
        let control = ProcessControl()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await Task.detached(priority: .utility) {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                process.arguments = ["--disable", "--silent", "--show-error", "--fail", "--proto", "=https", "--proxy", "socks5h://127.0.0.1:\(proxyPort)", "--noproxy", "", "--connect-timeout", "5", "--max-time", String(timeout), "--max-filesize", "6000000", "--output", "/dev/null", "--write-out", "%{json}"] + arguments
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                process.environment = ["PATH": "/usr/bin:/bin"]
                try control.launch(process)
                defer { control.stop() }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw ProxyError.invalid(L("درخواست از پراکسی ناموفق بود (curl \(process.terminationStatus)).", "Proxy request failed (curl \(process.terminationStatus))."))
                }
                return ProbeResult(values: object.compactMapValues { ($0 as? NSNumber)?.doubleValue })
            }.value
        } onCancel: { control.stop() }
    }
}
