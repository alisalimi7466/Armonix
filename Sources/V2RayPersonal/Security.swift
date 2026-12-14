import Foundation
import Darwin

/// Imported profiles are data. Never allow them to request local executable code,
/// local certificate files or disabled certificate verification.
enum ConfigSecurity {
    static func validate(_ config: [String: Any]) throws {
        func walk(_ value: Any) throws {
            if let object = value as? [String: Any] {
                for (key, value) in object {
                    let normalized = key.lowercased()
                    if ["allowinsecure", "insecure", "skip-cert-verify", "allowinsecureciphers"].contains(normalized),
                       (value as? Bool == true || ["true", "1"].contains((value as? String ?? "").lowercased())) {
                        throw ProxyError.invalid(L("این کانفیگ تأیید امن TLS را غیرفعال می‌کند و پذیرفته نمی‌شود.", "This profile disables secure TLS verification and is not allowed."))
                    }
                    if ["luasettings", "lua", "exec", "command", "script", "certificatefile", "keyfile", "masterkeyfile", "sessionkeyfile"].contains(normalized) {
                        throw ProxyError.invalid(L("کانفیگ دارای کد اجرایی یا دسترسی به فایل محلی است و پذیرفته نمی‌شود.", "Profiles cannot execute code or read local key/certificate files."))
                    }
                    if normalized == "pinnedpeercertsha256", let pins = value as? [String], !pins.isEmpty,
                       (object["serverName"] as? String ?? "").isEmpty {
                        throw ProxyError.invalid(L("پین گواهی باید نام سرور مشخص داشته باشد.", "Certificate pinning requires an explicit server name."))
                    }
                    try walk(value)
                }
            } else if let values = value as? [Any] { for value in values { try walk(value) } }
        }
        try walk(config)
        guard let outbounds = config["outbounds"] as? [[String: Any]], !outbounds.isEmpty, outbounds.count <= 128 else {
            throw ProxyError.invalid(L("تعداد خروجی‌های کانفیگ معتبر نیست.", "Invalid outbound count."))
        }
        let allowed = Set(["vless", "vmess", "trojan", "shadowsocks", "freedom", "blackhole", "dns", "http", "socks", "wireguard", "loopback", "hysteria", "hysteria2", "masque"])
        for outbound in outbounds {
            guard let proto = outbound["protocol"] as? String, allowed.contains(proto) else {
                throw ProxyError.invalid(L("پروتکل خروجی این کانفیگ مجاز یا پشتیبانی‌شده نیست.", "Unsupported or disallowed outbound protocol."))
            }
        }
    }
    static func runtime(_ config: [String: Any]) throws -> [String: Any] {
        try validate(config)
        let allowed = Set(["outbounds", "routing", "dns", "policy", "fakedns", "observatory", "burstObservatory", "transport"])
        return config.filter { allowed.contains($0.key) }
    }
    static func redact(_ text: String) -> String {
        var result = text
        let patterns = [
            #"(?i)(?:vless|vmess|trojan|ss|https?)://[^\s\"<>]+"#,
            #"(?i)(?:password|secretKey|privateKey|token|authorization)\s*[\"']?\s*[:=]\s*[\"']?[^\s,\"'}]+"#,
            #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#
        ]
        for pattern in patterns { result = result.replacingOccurrences(of: pattern, with: "[redacted]", options: .regularExpression) }
        return result
    }
    static func environment(assets: URL) -> [String: String] {
        ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": FileManager.default.temporaryDirectory.path, "XRAY_LOCATION_ASSET": assets.path]
    }
}

final class ProcessControl: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    func launch(_ child: Process) throws {
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }
        try child.run()
        process = child
    }
    func stop() {
        lock.lock(); cancelled = true; let child = process; lock.unlock()
        guard let child, child.isRunning else { return }
        child.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
    }
}
