import Foundation
import AppKit

struct ProxySnapshot: Codable, Sendable {
    var service: String
    var enabled: Bool
    var server: String
    var port: Int
}

struct CommandOutput: Sendable { var code: Int32; var text: String }
enum LocalCommand {
    nonisolated static func run(_ executable: String, _ arguments: [String], input: Data? = nil, timeout: Double = 90) throws -> CommandOutput {
        let child = Process()
        let output = Pipe()
        child.executableURL = URL(fileURLWithPath: executable)
        child.arguments = arguments
        child.standardOutput = output
        child.standardError = output
        let stdin = Pipe()
        if input != nil { child.standardInput = stdin } else { child.standardInput = FileHandle.nullDevice }
        try child.run()
        if let input { stdin.fileHandleForWriting.write(input); try? stdin.fileHandleForWriting.close() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { if child.isRunning { child.terminate() } }
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        return CommandOutput(code: child.terminationStatus, text: String(decoding: bytes, as: UTF8.self))
    }
}

@MainActor
final class SystemProxyManager {
    static let shared = SystemProxyManager()
    private let key = "pendingSystemProxy-v1"
    var pending: ProxySnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ProxySnapshot.self, from: data)
    }
    private func save(_ value: ProxySnapshot?) throws {
        if let value { UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }
    nonisolated static func fields(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2 { result[String(pair[0]).trimmingCharacters(in: .whitespaces)] = String(pair[1]).trimmingCharacters(in: .whitespaces) }
        }
        return result
    }
    nonisolated static func current(_ service: String) throws -> ProxySnapshot {
        let output = try LocalCommand.run("/usr/sbin/networksetup", ["-getsocksfirewallproxy", service])
        guard output.code == 0 else { throw ProxyError.invalid(L("خواندن تنظیم پراکسی سیستم ممکن نشد.", "Cannot read system proxy settings.")) }
        let data = fields(output.text)
        guard data["Authenticated Proxy Enabled"] != "1", data["Authenticated Proxy Enabled"]?.lowercased() != "yes" else {
            throw ProxyError.invalid(L("پراکسی سیستم شما نام کاربری و رمز دارد؛ ابتدا آن را از تنظیمات شبکه غیرفعال کنید یا حالت پراکسی سیستم اپ را خاموش کنید.", "An authenticated system proxy already exists. Disable it in Network settings or use local-only mode."))
        }
        return ProxySnapshot(service: service, enabled: data["Enabled"]?.lowercased() == "yes", server: data["Server"] ?? "", port: Int(data["Port"] ?? "") ?? 0)
    }
    nonisolated static func activeService() throws -> String {
        let route = try LocalCommand.run("/sbin/route", ["-n", "get", "default"])
        guard let interface = fields(route.text)["interface"] else { throw ProxyError.invalid(L("رابط شبکهٔ فعال پیدا نشد.", "No active network interface found.")) }
        let order = try LocalCommand.run("/usr/sbin/networksetup", ["-listnetworkserviceorder"])
        var service: String?
        for line in order.text.components(separatedBy: .newlines) {
            let clean = line.trimmingCharacters(in: .whitespaces)
            if clean.hasPrefix("("), !clean.hasPrefix("(Hardware"), let end = clean.firstIndex(of: ")") {
                service = clean.contains("(*)") ? nil : String(clean[clean.index(after: end)...]).trimmingCharacters(in: .whitespaces)
            }
            if clean.contains("Device: \(interface))"), let service, !service.isEmpty { return service }
        }
        throw ProxyError.invalid(L("سرویس شبکهٔ فعال قابل تشخیص نیست؛ از حالت پراکسی محلی استفاده کنید.", "Cannot identify the active network service. Use local proxy mode."))
    }
    nonisolated static func shellQuote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    nonisolated static func privileged(_ commands: [[String]]) throws {
        let shell = commands.map { "/usr/sbin/networksetup " + $0.map(shellQuote).joined(separator: " ") }.joined(separator: " && ")
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        let output = try LocalCommand.run("/usr/bin/osascript", [], input: Data(script.utf8))
        guard output.code == 0 else {
            throw ProxyError.invalid(L("تغییر پراکسی سیستم تأیید نشد یا ناموفق بود. رمز مدیر مک را فقط در پنجرهٔ خود macOS وارد کنید؛ حالت محلی همچنان قابل استفاده است.", "System proxy change was cancelled or failed. Enter your Mac admin password only in the macOS dialog. Local mode remains available."))
        }
    }
    func enable() async throws {
        if pending != nil { try await restore() }
        let snapshot = try await Task.detached(priority: .userInitiated) {
            try Self.current(Self.activeService())
        }.value
        try save(snapshot)
        do {
            try await Task.detached(priority: .userInitiated) {
                try Self.privileged([["-setsocksfirewallproxy", snapshot.service, "127.0.0.1", "10808"],
                                     ["-setsocksfirewallproxystate", snapshot.service, "on"]])
            }.value
            let actual = try await Task.detached { try Self.current(snapshot.service) }.value
            guard actual.enabled, actual.server == "127.0.0.1", actual.port == 10808 else { throw ProxyError.invalid("System proxy verification failed") }
        } catch {
            // Keep recovery state if the OS changed only part of the configuration.
            throw error
        }
    }
    func restore() async throws {
        guard let snapshot = pending else { return }
        try await Task.detached(priority: .userInitiated) {
            let current = try Self.current(snapshot.service)
            // Do not overwrite changes made by another network app after us.
            guard current.server == "127.0.0.1", current.port == 10808 else { return }
            var commands: [[String]] = []
            if !snapshot.server.isEmpty, (1...65535).contains(snapshot.port) {
                commands.append(["-setsocksfirewallproxy", snapshot.service, snapshot.server, String(snapshot.port)])
            }
            commands.append(["-setsocksfirewallproxystate", snapshot.service, snapshot.enabled ? "on" : "off"])
            try Self.privileged(commands)
            let restored = try Self.current(snapshot.service)
            guard restored.enabled == snapshot.enabled else { throw ProxyError.invalid("Proxy restoration verification failed") }
        }.value
        try save(nil)
    }
}

@MainActor
final class JetAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard SystemProxyManager.shared.pending != nil || GlobalTunnel.shared.session != nil else { return .terminateNow }
        Task {
            do {
                try await GlobalTunnel.shared.stop()
                try await SystemProxyManager.shared.restore()
                sender.reply(toApplicationShouldTerminate: true)
            } catch {
                let alert = NSAlert()
                alert.messageText = L("تنظیمات شبکه هنوز بازگردانی نشده", "Network settings have not been restored")
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: L("بازگشت به برنامه", "Return to app"))
                alert.runModal()
                sender.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }
}
