import Foundation
import CryptoKit
import Combine
import Darwin

struct TunnelProfile: Sendable { var configuration: String; var interface: String }

@MainActor
final class GlobalTunnel: ObservableObject {
    @Published private(set) var active = false
    private var watch: DispatchSourceRead?
    private var stopping = false
    static let shared = GlobalTunnel()
    private let key = "tunSession-v1"
    var session: UUID? { UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) }
    private func directory(_ id: UUID) -> URL { URL(fileURLWithPath: "/private/var/run/armonix-" + id.uuidString) }
    nonisolated static func prepare(_ content: String, interface: String) throws -> TunnelProfile {
        guard interface.range(of: "^[a-zA-Z][a-zA-Z0-9]{0,15}$", options: .regularExpression) != nil, !interface.hasPrefix("utun") else {
            throw ProxyError.invalid(L("ابتدا VPN دیگر را قطع کنید؛ شبکهٔ فیزیکی لازم است.", "Disconnect other VPNs first; a physical interface is required."))
        }
        var config = try ConfigSecurity.runtime(ConfigParser.parse(content))
        let proxies = Set(["vless", "vmess", "trojan", "shadowsocks", "socks", "http"])
        guard var primary = (config["outbounds"] as? [[String: Any]])?.first(where: { proxies.contains($0["protocol"] as? String ?? "") }),
              primary["proxySettings"] == nil else {
            throw ProxyError.invalid(L("حالت سراسری فعلاً به یک خروجی مستقیم VLESS/VMess/Trojan/SS/SOCKS/HTTP نیاز دارد؛ زنجیرهٔ پروکسی پشتیبانی نمی‌شود.", "Global mode requires a single supported proxy outbound; chained outbounds are not supported."))
        }
        var stream = primary["streamSettings"] as? [String: Any] ?? [:]
        var sockopt = stream["sockopt"] as? [String: Any] ?? [:]
        guard (sockopt["dialerProxy"] as? String ?? "").isEmpty else { throw ProxyError.invalid("Chained dialer is unsupported in TUN mode") }
        sockopt["interface"] = interface; stream["sockopt"] = sockopt
        var settings = primary["settings"] as? [String: Any] ?? [:]
        let field = settings["vnext"] != nil ? "vnext" : "servers"
        guard var servers = settings[field] as? [[String: Any]], !servers.isEmpty else { throw ProxyError.invalid("Missing proxy endpoint") }
        for index in servers.indices {
            guard let host = servers[index]["address"] as? String else { throw ProxyError.invalid("Missing server address") }
            var hints = addrinfo(); hints.ai_family = AF_UNSPEC; hints.ai_socktype = SOCK_STREAM; hints.ai_flags = AI_ADDRCONFIG
            var addresses: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &addresses) == 0, let first = addresses else {
                throw ProxyError.invalid(L("آدرس سرور پیش از تونل قابل حل نیست.", "Cannot resolve server before creating tunnel."))
            }
            defer { freeaddrinfo(first) }
            var cursor: UnsafeMutablePointer<addrinfo>? = first
            var literal: String?
            while let current = cursor {
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                    literal = String(cString: buffer); break
                }; cursor = current.pointee.ai_next
            }
            guard let literal else { throw ProxyError.invalid("No resolved server address") }
            servers[index]["address"] = literal
            for key in ["tlsSettings", "realitySettings"] {
                if var tls = stream[key] as? [String: Any], (tls["serverName"] as? String ?? "").isEmpty {
                    tls["serverName"] = host; stream[key] = tls
                }
            }
        }
        settings[field] = servers; primary["settings"] = settings
        primary["streamSettings"] = stream; primary["tag"] = "global-proxy"
        config["outbounds"] = [primary]
        // Force internet payloads through this proxy; old direct-routing rules are not used in global mode.
        config["routing"] = ["domainStrategy": "AsIs", "rules": []]
        config["dns"] = ["servers": ["https://1.1.1.1/dns-query"]]
        config.removeValue(forKey: "observatory"); config.removeValue(forKey: "burstObservatory")
        return TunnelProfile(configuration: String(decoding: try JSONSerialization.data(withJSONObject: config), as: UTF8.self), interface: interface)
    }
    nonisolated static func physicalInterface() throws -> String {
        let output = try LocalCommand.run("/sbin/route", ["-n", "get", "default"])
        guard output.code == 0, let value = SystemProxyManager.fields(output.text)["interface"], !value.hasPrefix("utun") else {
            throw ProxyError.invalid(L("VPN دیگر را قطع و از Wi-Fi یا Ethernet استفاده کنید.", "Disconnect other VPNs and use Wi-Fi or Ethernet."))
        }
        let external = try LocalCommand.run("/sbin/route", ["-n", "get", "8.8.8.8"])
        guard SystemProxyManager.fields(external.text)["interface"] == value else {
            throw ProxyError.invalid(L("یک تونل یا مسیر سفارشی دیگر فعال است؛ ابتدا آن را قطع کنید.", "Another tunnel or custom internet route is active. Disconnect it first."))
        }
        return value
    }
    private func launchHelper(_ id: UUID) async throws {
        let helper = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("Core/armonix-tun-helper")
        let core = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("Core/xray")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw ProxyError.invalid("TUN helper is missing from this build") }
        let helperHash = SHA256.hash(data: try Data(contentsOf: helper)).map { String(format: "%02x", $0) }.joined()
        let coreHash = SHA256.hash(data: try Data(contentsOf: core)).map { String(format: "%02x", $0) }.joined()
        let q = SystemProxyManager.shellQuote
        let script = """
        set -eu
        install=$(/usr/bin/mktemp -d /private/var/tmp/armonix-XXXXXXXX)
        /bin/chmod 700 "$install"
        /usr/bin/install -o root -g wheel -m 500 \(q(helper.path)) "$install/helper"
        /usr/bin/install -o root -g wheel -m 500 \(q(core.path)) "$install/xray"
        test "$(/usr/bin/shasum -a 256 "$install/helper" | /usr/bin/awk '{print $1}')" = \(q(helperHash))
        test "$(/usr/bin/shasum -a 256 "$install/xray" | /usr/bin/awk '{print $1}')" = \(q(coreHash))
        /usr/bin/codesign --verify --strict "$install/helper"
        /usr/bin/codesign --verify --strict "$install/xray"
        "$install/helper" \(getpid()) \(getuid()) \(q(id.uuidString)) >/dev/null 2>&1 &
        """
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let result = try await Task.detached(priority: .userInitiated) {
            try LocalCommand.run("/usr/bin/osascript", [], input: Data(appleScript.utf8))
        }.value
        guard result.code == 0 else { throw ProxyError.invalid(L("اجازهٔ مدیر برای تونل صادر نشد یا نصب موقت شکست خورد.", "Administrator authorization or temporary TUN helper installation failed.")) }
    }
    func enable() async throws {
        if session != nil { try await stop() }
        let id = UUID(); UserDefaults.standard.set(id.uuidString, forKey: key)
        do {
            try await launchHelper(id)
            let ready = directory(id).appendingPathComponent("ready")
            var active = false
            for _ in 0..<50 {
                try await Task.sleep(nanoseconds: 200_000_000)
                if let name = try? String(contentsOf: ready, encoding: .utf8), name.hasPrefix("utun") { active = true; break }
            }
            guard active else { throw ProxyError.invalid(L("تونل یا مسیر IPv4/IPv6 آماده نشد. تنظیمات قبلی بازگردانی می‌شود.", "TUN or IPv4/IPv6 routing did not become ready. Restoring settings.")) }
            let check = try await Task.detached {
                try LocalCommand.run("/usr/bin/curl", ["--disable", "--silent", "--fail", "--noproxy", "*", "--max-time", "10", "--output", "/dev/null", "https://www.gstatic.com/generate_204"], timeout: 12)
            }.value
            guard check.code == 0 else { throw ProxyError.invalid(L("درخواست بدون پراکسی از تونل عبور نکرد؛ تونل فعال اعلام نمی‌شود.", "A direct request through the tunnel failed; global mode was not activated.")) }
            try startWatch(id)
            active = true
        } catch {
            do { try await stop() } catch { throw error }
            throw error
        }
    }
    private func startWatch(_ id: UUID) throws {
        let path = directory(id).appendingPathComponent("control.sock").path
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ProxyError.invalid("TUN health socket failed") }
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un(); address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { close(fd); throw ProxyError.invalid("Invalid health socket path") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let result = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard result == 0 else { close(fd); throw ProxyError.invalid("Cannot monitor TUN helper") }
        let request = Array(("WATCH " + id.uuidString).utf8)
        guard request.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == request.count else { close(fd); throw ProxyError.invalid("TUN watch request failed") }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            var byte: UInt8 = 0
            if Darwin.read(fd, &byte, 1) <= 0 {
                MainActor.assumeIsolated {
                    self?.active = false
                    self?.watch?.cancel(); self?.watch = nil
                }
            }
        }
        source.setCancelHandler { close(fd) }
        watch?.cancel(); watch = source; source.resume()
    }
    nonisolated private static func requestStop(path: String, id: UUID) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { throw ProxyError.invalid("Cannot open TUN control socket") }
        defer { close(fd) }
        var noSignal: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un(); address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw ProxyError.invalid("Invalid control socket") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let result = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard result == 0 else { throw ProxyError.invalid("TUN helper recovery needs administrator authorization") }
        let data = Array(("STOP " + id.uuidString + "\n").utf8)
        let sent = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard sent == data.count else { throw ProxyError.invalid("Could not stop TUN helper") }
    }
    func stop() async throws {
        stopping = true
        defer { stopping = false }
        watch?.cancel(); watch = nil
        active = false
        guard let id = session else { return }
        let folder = directory(id)
        if !FileManager.default.fileExists(atPath: folder.path) { UserDefaults.standard.removeObject(forKey: key); return }
        do { try await Task.detached { try Self.requestStop(path: folder.appendingPathComponent("control.sock").path, id: id) }.value }
        catch { try await launchHelper(id) } // Recover root-owned DNS state, never execute a user profile as root.
        for _ in 0..<60 {
            if !FileManager.default.fileExists(atPath: folder.path) { UserDefaults.standard.removeObject(forKey: key); return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        throw ProxyError.invalid(L("بازگردانی تونل/DNS کامل نشد. حالت بازیابی را نگه دارید و دوباره بازگردانی را بزنید.", "TUN/DNS recovery did not finish. Retry recovery before quitting."))
    }
}
