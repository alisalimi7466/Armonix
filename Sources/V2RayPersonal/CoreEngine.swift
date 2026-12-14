import SwiftUI
import AppKit
import Combine
import Network
import Darwin

@MainActor
final class ProxyController: ObservableObject {
    @Published var configuration = ""
    private var corePath: String {
        Bundle.main.executableURL!.deletingLastPathComponent()
            .appendingPathComponent("Core/xray").path
    }
    @Published var phase = "قطع"
    @Published var busy = false
    @Published var ready = false
    @Published var internetReady = false
    @Published var checkingInternet = false
    @Published var internetError: String?
    var sessionID: UUID { generation }
    @Published var message = "کانفیگ کامل JSON یا لینک VLESS را وارد کنید."
    @Published var logs = ""
    @Published var downloaded: Double = 0
    @Published var uploaded: Double = 0
    @Published var downloadRate: Double = 0
    @Published var uploadRate: Double = 0
    @Published var statsAvailable = false
    @Published var connectedAt: Date?
    var dnsServer: String?
    private var energy = EnergyPolicy()
    private var metricsVisible = false
    private var networkMonitor: NWPathMonitor?
    private var networkSignature: String?
    private var originalInterface: String?
    private var recheckTask: Task<Void, Never>?
    private var verificationTask: Task<Bool, Never>?
    @Published var networkChanged = false

    func updateEnergy(_ policy: EnergyPolicy, metricsVisible: Bool) {
        let wasSleeping = energy.sleeping
        let before = energy.metricsInterval
        let oldVisible = self.metricsVisible
        energy = policy
        self.metricsVisible = metricsVisible
        if policy.sleeping { recheckTask?.cancel(); verificationTask?.cancel(); internetReady = false }
        if ready && (before != policy.metricsInterval || oldVisible != metricsVisible) {
            metricsTask?.cancel(); metricsTask = nil
            if metricsVisible, policy.metricsInterval != nil { beginMetrics(token: generation) }
            else { downloadRate = 0; uploadRate = 0; statsAvailable = false }
        }
        if wasSleeping && !policy.sleeping && ready { scheduleRecheck(token: generation) }
    }
    private var metricsTask: Task<Void, Never>?
    private var metricsPort: UInt16 = 0
    private var process: Process?
    private var pipe: Pipe?
    private var directory: URL?
    private var generation = UUID()
    private var quitObserver: NSObjectProtocol?

    init() {
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func start() {
        guard !busy else { return }
        guard FileManager.default.isExecutableFile(atPath: corePath) else {
            message = "هستهٔ داخلی در بستهٔ برنامه موجود یا قابل اجرا نیست؛ برنامه را دوباره بیلد کنید."
            return
        }
        do {
            let socketFD = socket(AF_INET, SOCK_STREAM, 0)
            guard socketFD >= 0 else { throw ProxyError.invalid("ساخت سوکت محلی ممکن نشد.") }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(10808).bigEndian
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let available = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                }
            }
            close(socketFD)
            guard available else { throw ProxyError.invalid("پورت 10808 اشغال است؛ برنامهٔ پراکسی دیگر را متوقف کنید.") }
            metricsPort = try Self.freePort()
            let config = try Self.preparedConfig(configuration, dnsServer: dnsServer, metricsPort: metricsPort)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            directory = folder
            let file = folder.appendingPathComponent("config.json")
            try JSONSerialization.data(withJSONObject: config).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            let child = Process()
            let output = Pipe()
            child.executableURL = URL(fileURLWithPath: corePath)
            child.currentDirectoryURL = Bundle.main.resourceURL!.appendingPathComponent("Core", isDirectory: true)
            child.arguments = ["run", "-config", file.path]
            child.environment = ConfigSecurity.environment(assets: child.currentDirectoryURL!)
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = output
            child.standardError = output
            let token = UUID()
            generation = token
            output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let bytes = handle.availableData
                guard !bytes.isEmpty else { return }
                let value = String(decoding: bytes, as: UTF8.self)
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.logs = ConfigSecurity.redact(String((self.logs + value).suffix(16000)))
                }
            }
            child.terminationHandler = { [weak self] child in
                let code = child.terminationStatus
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.cleanup()
                    self.phase = "قطع"
                    self.message = "هسته متوقف شد (کد \(code)). جزئیات را در گزارش بررسی کنید."
                }
            }
            process = child
            pipe = output
            logs = ""
            downloaded = 0; uploaded = 0
            busy = true
            ready = false
            phase = "در حال شروع"
            message = "در انتظار آماده‌شدن پراکسی…"
            try child.run()
            Task { [weak self] in
                for _ in 0..<30 {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard let self, self.generation == token, self.process?.isRunning == true else { return }
                    if await Self.probeSOCKS() {
                        guard self.generation == token, self.process?.isRunning == true else { return }
                        self.ready = true
                        self.connectedAt = Date()
                        if self.metricsVisible && self.energy.metricsInterval != nil { self.beginMetrics(token: token) }
                        self.beginNetworkMonitoring(token: token)
                        self.phase = "پراکسی آماده"
                        self.message = "SOCKS5: 127.0.0.1:10808 — دسترسی اینترنت به کانفیگ و سرور شما بستگی دارد."
                        return
                    }
                }
                guard let self, self.generation == token else { return }
                self.stop()
                self.message = "پراکسی آماده نشد؛ گزارش خطا و اشغال‌نبودن پورت 10808 را بررسی کنید."
            }
        } catch {
            stop()
            message = error.localizedDescription
        }
    }

    func stop() {
        generation = UUID()
        let old = process
        cleanup()
        if let old, old.isRunning {
            old.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if old.isRunning { kill(old.processIdentifier, SIGKILL) }
            }
        }
        phase = "قطع"
        message = "پراکسی متوقف است."
    }

    private func cleanup() {
        verificationTask?.cancel(); verificationTask = nil
        recheckTask?.cancel(); recheckTask = nil
        networkMonitor?.cancel(); networkMonitor = nil
        networkSignature = nil; originalInterface = nil; networkChanged = false
        metricsTask?.cancel()
        metricsTask = nil
        connectedAt = nil
        statsAvailable = false
        downloadRate = 0
        uploadRate = 0
        pipe?.fileHandleForReading.readabilityHandler = nil
        pipe = nil
        process = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        busy = false
        ready = false
        internetReady = false
        checkingInternet = false
        internetError = nil
    }

    func verifyInternet() async {
        guard ready, !checkingInternet, !energy.sleeping else { return }
        let token = generation
        checkingInternet = true
        internetError = nil
        let task = Task { () -> Bool in
            for endpoint in ["https://www.gstatic.com/generate_204", "https://api.ipify.org"] {
                guard !Task.isCancelled else { return false }
                do { _ = try await CurlProbe.run([endpoint], timeout: 8); return !Task.isCancelled }
                catch { }
            }
            return false
        }
        verificationTask = task
        let success = await task.value
        guard generation == token else { return }
        verificationTask = nil
        checkingInternet = false
        guard !task.isCancelled, ready, !energy.sleeping else { return }
        internetReady = success
        if !success {
            internetError = L("هسته روشن است، اما اینترنت تأیید نشد. کانفیگ، شبکه و اعتبار اشتراک را بررسی کنید.", "Core is running but internet could not be verified. Check network, config and subscription.")
        }
    }

    private func beginNetworkMonitoring(token: UUID) {
        networkMonitor?.cancel()
        let monitor = NWPathMonitor()
        networkMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            let interface = [NWInterface.InterfaceType.wifi, .wiredEthernet, .cellular, .other]
                .filter { path.usesInterfaceType($0) }.map { String(describing: $0) }.joined(separator: ",")
            let signature = "\(available)-\(interface)"
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                let previous = self.networkSignature
                guard previous != signature else { return }
                self.networkSignature = signature
                if available {
                    if self.originalInterface == nil { self.originalInterface = interface }
                    else if self.originalInterface != interface { self.networkChanged = true }
                    if previous != nil { self.scheduleRecheck(token: token) }
                } else {
                    self.recheckTask?.cancel(); self.verificationTask?.cancel()
                    self.internetReady = false
                    self.internetError = L("شبکه در دسترس نیست؛ پس از برگشت شبکه اتصال دوباره بررسی می‌شود.", "Network unavailable. Connection will be checked when it returns.")
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "armonix.network", qos: .utility))
    }
    private func scheduleRecheck(token: UUID) {
        recheckTask?.cancel()
        guard !energy.sleeping else { return }
        recheckTask = Task { [weak self] in
            for delay in [2, 4, 8] {
                do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000) } catch { return }
                guard let self, self.generation == token, self.ready, !self.energy.sleeping, !Task.isCancelled else { return }
                await self.verifyInternet()
                if self.internetReady { return }
            }
        }
    }

    private func beginMetrics(token: UUID) {
        let port = metricsPort
        metricsTask = Task { [weak self] in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = [:]
            configuration.timeoutIntervalForRequest = 2
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            var previous: (Date, Double, Double)?
            while !Task.isCancelled {
                guard let self, self.generation == token, self.metricsVisible, let interval = self.energy.metricsInterval else { return }
                do {
                    let (data, _) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/debug/vars")!)
                    guard !Task.isCancelled, self.generation == token else { return }
                    let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                    let stats = root?["stats"] as? [String: Any]
                    let inbound = stats?["inbound"] as? [String: Any]
                    let personal = inbound?["personal-socks"] as? [String: Any] ?? [:]
                    let down = (personal["downlink"] as? NSNumber)?.doubleValue ?? 0
                    let up = (personal["uplink"] as? NSNumber)?.doubleValue ?? 0
                    let now = Date()
                    if let (time, lastDown, lastUp) = previous {
                        let elapsed = max(now.timeIntervalSince(time), 0.01)
                        self.downloadRate = max(0, down - lastDown) / elapsed
                        self.uploadRate = max(0, up - lastUp) / elapsed
                    }
                    previous = (now, down, up)
                    self.downloaded = down
                    self.uploaded = up
                    self.statsAvailable = stats != nil
                } catch {
                    guard !Task.isCancelled, self.generation == token else { return }
                    self.statsAvailable = false
                }
                do { try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000)) } catch { return }
            }
        }
    }

    private static func freePort() throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ProxyError.invalid("Cannot allocate metrics socket") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafeMutablePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddr in
                guard Darwin.bind(fd, sockaddr, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 else { return Int32(-1) }
                var size = socklen_t(MemoryLayout<sockaddr_in>.size)
                return getsockname(fd, sockaddr, &size)
            }
        }
        guard result == 0 else { throw ProxyError.invalid("Cannot allocate metrics port") }
        return UInt16(bigEndian: address.sin_port)
    }

    nonisolated static func probeSOCKS(port: UInt16 = 10808) async -> Bool {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "personal.socks.probe")
            let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            var finished = false
            func finish(_ value: Bool) {
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data([5, 1, 0]), completion: .contentProcessed { error in
                        if error != nil { finish(false); return }
                        connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, _ in
                            finish(data == Data([5, 0]))
                        }
                    })
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 0.5) { finish(false) }
        }
    }

    nonisolated static func preparedConfig(_ input: String, dnsServer: String?, metricsPort: UInt16, socksPort: UInt16 = 10808) throws -> [String: Any] {
        var config = try ConfigSecurity.runtime(Self.parse(input))
            guard let outbounds = config["outbounds"] as? [[String: Any]], !outbounds.isEmpty else {
                throw ProxyError.invalid("کانفیگ باید حداقل یک outbound داشته باشد.")
            }
            // Bind only to loopback; do not expose an unauthenticated proxy on the LAN.
            config["inbounds"] = [["tag": "personal-socks", "listen": "127.0.0.1", "port": socksPort,
                                     "protocol": "socks", "settings": ["auth": "noauth", "udp": true]]]
            config.removeValue(forKey: "api")
            config["stats"] = [String: Any]()
            config["metrics"] = ["tag": "personal-metrics", "listen": "127.0.0.1:\(metricsPort)"]
            var policy = config["policy"] as? [String: Any] ?? [:]
            var system = policy["system"] as? [String: Any] ?? [:]
            system["statsInboundUplink"] = true
            system["statsInboundDownlink"] = true
            policy["system"] = system
            config["policy"] = policy
            if let dnsServer, !dnsServer.isEmpty {
                config["dns"] = ["servers": [dnsServer]]
                var routing = config["routing"] as? [String: Any] ?? [:]
                routing["domainStrategy"] = "IPIfNonMatch"
                config["routing"] = routing
            }
            config["log"] = ["loglevel": "warning"]
        return config
    }

    nonisolated static func parse(_ input: String) throws -> [String: Any] {
        try ConfigParser.parse(input)
    }

}

enum ProxyError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

