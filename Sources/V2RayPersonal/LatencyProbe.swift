import Foundation
import Darwin

struct LatencyResult: Sendable, Equatable {
    var milliseconds: Double?
    var measuredAt = Date()
    var failed: Bool { milliseconds == nil }
}

enum LatencyProbe {
    static func freePort() throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ProxyError.invalid("Cannot allocate probe port") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { ptr in
                guard Darwin.bind(fd, ptr, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 else { return Int32(-1) }
                var size = socklen_t(MemoryLayout<sockaddr_in>.size)
                return getsockname(fd, ptr, &size)
            }
        }
        guard result == 0 else { throw ProxyError.invalid("Cannot allocate probe port") }
        return UInt16(bigEndian: address.sin_port)
    }
    static func measure(_ profile: ServerProfile, coreURL: URL? = nil, assetsURL: URL? = nil,
                        target: String = "https://www.gstatic.com/generate_204") async -> LatencyResult {
        let control = ProcessControl()
        return await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                let port = try freePort()
                var config = try ProxyController.preparedConfig(profile.content, dnsServer: nil, metricsPort: 0, socksPort: port)
                config.removeValue(forKey: "metrics")
                config.removeValue(forKey: "stats")
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: folder) }
                let file = folder.appendingPathComponent("probe.json")
                try JSONSerialization.data(withJSONObject: config).write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
                let assets = assetsURL ?? Bundle.main.resourceURL!.appendingPathComponent("Core")
                let core = Process()
                core.executableURL = coreURL ?? Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("Core/xray")
                core.arguments = ["run", "-config", file.path]
                core.currentDirectoryURL = assets
                core.environment = ConfigSecurity.environment(assets: assets)
                core.standardOutput = FileHandle.nullDevice; core.standardError = FileHandle.nullDevice
                core.standardInput = FileHandle.nullDevice
                try control.launch(core)
                defer { control.stop() }
                var started = false
                for _ in 0..<30 {
                    try Task.checkCancellation()
                    guard core.isRunning else { return LatencyResult() }
                    if await ProxyController.probeSOCKS(port: port) { started = true; break }
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                guard started else { return LatencyResult() }
                var samples: [Double] = []
                for _ in 0..<2 {
                    try Task.checkCancellation()
                    let response = try await CurlProbe.run([target], timeout: 6, proxyPort: port)
                    guard core.isRunning else { return LatencyResult() }
                    let value = response["time_starttransfer"] * 1000
                    guard value > 0, value.isFinite else { return LatencyResult() }
                    samples.append(value)
                }
                return LatencyResult(milliseconds: samples.reduce(0, +) / Double(samples.count))
            } catch { return LatencyResult() }
        } onCancel: { control.stop() }
    }
}
