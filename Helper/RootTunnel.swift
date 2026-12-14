import Foundation
import Darwin

// Privileged surface: fixed TUN -> localhost SOCKS bridge only. No user profiles,
// arbitrary executable paths, commands or configuration are accepted.
struct State: Codable {
    var session: String
    var uid: UInt32
    var parent: Int32
    var interface: String
    var service: String
    var dns: [String]
    var install: String
    var corePID: Int32
}
func command(_ path: String, _ arguments: [String]) throws -> (Int32, String) {
    let p = Process(); let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments
    p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
    p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}
func fixedConfig(name: String) -> [String: Any] {
    ["log": ["loglevel": "warning"], "inbounds": [["tag": "system-tun", "protocol": "tun", "settings": ["name": name, "mtu": 1400,
      "gateway": ["198.18.0.1/30"], "autoSystemRoutingTable": ["0.0.0.0/1", "128.0.0.0/1", "::/1", "8000::/1"], "autoOutboundsInterface": "auto"]]],
     "outbounds": [["tag": "local-core", "protocol": "socks", "settings": ["servers": [["address": "127.0.0.1", "port": 10808]]]]]]
}
if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--check" {
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: fixedConfig(name: "utun89")))
    exit(0)
}
guard geteuid() == 0, CommandLine.arguments.count == 4,
      let parent = Int32(CommandLine.arguments[1]), parent > 1,
      let uid = UInt32(CommandLine.arguments[2]), uid > 0,
      let uuid = UUID(uuidString: CommandLine.arguments[3]) else { exit(64) }
umask(0o077)
let session = uuid.uuidString
let directory = URL(fileURLWithPath: "/private/var/run/armonix-" + session, isDirectory: true)
let install = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().resolvingSymlinksInPath()
let coreURL = install.appendingPathComponent("xray")
let fm = FileManager.default
func trusted(_ url: URL, directory: Bool = false) -> Bool {
    var info = stat()
    guard lstat(url.path, &info) == 0, info.st_uid == 0, info.st_mode & 0o022 == 0,
          info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else { return false }
    return true
}
guard install.path.hasPrefix("/private/var/tmp/armonix-"), trusted(install, directory: true), trusted(coreURL),
      let (_, owner) = try? command("/bin/ps", ["-o", "uid=", "-p", String(parent)]), UInt32(owner.trimmingCharacters(in: .whitespacesAndNewlines)) == uid else { exit(77) }
// A second invocation for an orphaned session performs recovery from root-owned state.
let stateURL = directory.appendingPathComponent("state.json")
@Sendable func restoreDNS(_ state: State) throws {
    let (_, current) = try command("/usr/sbin/networksetup", ["-getdnsservers", state.service])
    let values = current.components(separatedBy: .newlines).filter { !$0.isEmpty }
    if values == ["1.1.1.1", "1.0.0.1"] {
        let result = try command("/usr/sbin/networksetup", ["-setdnsservers", state.service] + (state.dns.isEmpty ? ["Empty"] : state.dns))
        if result.0 != 0 { throw NSError(domain: "DNS restoration failed", code: 1) }
    }
}
if fm.fileExists(atPath: directory.path) {
    guard trusted(directory, directory: true), trusted(stateURL),
          let bytes = try? Data(contentsOf: stateURL), let state = try? JSONDecoder().decode(State.self, from: bytes),
          state.uid == uid, state.session == session else { exit(77) }
    // Match the root-owned, per-session executable path, never a reused PID alone.
    if let (_, processes) = try? command("/bin/ps", ["-axo", "pid=,uid=,comm="]) {
        for line in processes.components(separatedBy: .newlines) {
            let fields = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            if fields.count == 3, let pid = Int32(fields[0]), pid > 1, fields[1] == "0",
               String(fields[2]) == state.install + "/xray" { kill(pid, SIGTERM) }
        }
        usleep(300_000)
    }
    do { try restoreDNS(state); try fm.removeItem(at: directory)
        let oldInstall = URL(fileURLWithPath: state.install)
        if oldInstall.path.hasPrefix("/private/var/tmp/armonix-"), trusted(oldInstall, directory: true) { try? fm.removeItem(at: oldInstall) }
        try? fm.removeItem(at: install); exit(0) }
    catch { exit(1) }
}
try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o711])
try fm.setAttributes([.posixPermissions: 0o711], ofItemAtPath: directory.path)
var state: State?
var core: Process?
var finished = false
var sources: [DispatchSourceSignal] = []
var parentSource: DispatchSourceProcess?
var socketFD: Int32 = -1
func finish(_ code: Int32) -> Never {
    if finished { exit(code) }; finished = true
    if let core, core.isRunning {
        core.terminate()
        for _ in 0..<20 { if !core.isRunning { break }; usleep(100_000) }
        if core.isRunning { kill(core.processIdentifier, SIGKILL) }
    }
    var restored = true
    if let state { do { try restoreDNS(state) } catch { restored = false } }
    if socketFD >= 0 { close(socketFD) }
    if restored { try? fm.removeItem(at: directory); try? fm.removeItem(at: install) }
    exit(restored ? code : 1)
}
func fields(_ text: String) -> [String: String] {
    var result: [String: String] = [:]
    for line in text.components(separatedBy: .newlines) {
        let split = line.split(separator: ":", maxSplits: 1)
        if split.count == 2 { result[String(split[0]).trimmingCharacters(in: .whitespaces)] = String(split[1]).trimmingCharacters(in: .whitespaces) }
    }; return result
}
do {
    let route = try command("/sbin/route", ["-n", "get", "default"])
    guard let physical = fields(route.1)["interface"], !physical.hasPrefix("utun"), physical.range(of: "^[a-zA-Z][a-zA-Z0-9]{0,15}$", options: .regularExpression) != nil else { throw NSError(domain: "Unsupported default interface", code: 1) }
    let order = try command("/usr/sbin/networksetup", ["-listnetworkserviceorder"]).1
    var candidate: String?; var service: String?
    for line in order.components(separatedBy: .newlines) {
        let clean = line.trimmingCharacters(in: .whitespaces)
        if clean.hasPrefix("("), !clean.hasPrefix("(Hardware"), let end = clean.firstIndex(of: ")") { candidate = String(clean[clean.index(after: end)...]).trimmingCharacters(in: .whitespaces) }
        if clean.contains("Device: \(physical))") { service = candidate; break }
    }
    guard let service, !service.isEmpty else { throw NSError(domain: "No physical network service", code: 1) }
    let previousDNS = try command("/usr/sbin/networksetup", ["-getdnsservers", service])
    guard previousDNS.0 == 0 else { throw NSError(domain: "Cannot snapshot DNS", code: 1) }
    let dns = previousDNS.1.components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("There aren't") }
    let existing = Set(try command("/sbin/ifconfig", ["-l"]).1.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    guard let tun = (100..<1024).map({ "utun\($0)" }).first(where: { !existing.contains($0) }) else { throw NSError(domain: "No available utun", code: 1) }
    let configURL = directory.appendingPathComponent("bridge.json")
    try JSONSerialization.data(withJSONObject: fixedConfig(name: tun)).write(to: configURL, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
    let child = Process(); child.executableURL = coreURL; child.arguments = ["run", "-config", configURL.path]
    child.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    child.standardInput = FileHandle.nullDevice; child.standardOutput = FileHandle.nullDevice; child.standardError = FileHandle.nullDevice
    // Persist recovery metadata before creating a privileged child.
    state = State(session: session, uid: uid, parent: parent, interface: tun, service: service, dns: dns, install: install.path, corePID: 0)
    try JSONEncoder().encode(state!).write(to: stateURL, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    try child.run(); core = child
    state!.corePID = child.processIdentifier
    try JSONEncoder().encode(state!).write(to: stateURL, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    var routed = false
    for _ in 0..<40 {
        guard child.isRunning else { throw NSError(domain: "TUN core exited", code: 1) }
        let v4 = try command("/sbin/route", ["-n", "get", "8.8.8.8"]).1
        let v6 = try command("/sbin/route", ["-n", "get", "-inet6", "2001:4860:4860::8888"]).1
        if fields(v4)["interface"] == tun && fields(v6)["interface"] == tun { routed = true; break }
        usleep(150_000)
    }
    guard routed else { throw NSError(domain: "IPv4/IPv6 routes not installed", code: 1) }
    guard try command("/usr/sbin/networksetup", ["-setdnsservers", service, "1.1.1.1", "1.0.0.1"]).0 == 0 else { throw NSError(domain: "Cannot set DNS", code: 1) }
    let socketPath = directory.appendingPathComponent("control.sock").path
    socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
    guard socketFD >= 0 else { throw NSError(domain: "socket", code: 1) }
    var address = sockaddr_un(); address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size); address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(socketPath.utf8) + [0]
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw NSError(domain: "socket path", code: 1) }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    guard bound == 0, listen(socketFD, 4) == 0 else { throw NSError(domain: "bind", code: 1) }
    chown(socketPath, uid, gid_t.max); chmod(socketPath, 0o600)
    DispatchQueue.global(qos: .utility).async {
        var watchers = 0
        while true {
            let fd = accept(socketFD, nil, nil)
            if fd < 0 { return }
            var peer: uid_t = 0; var group: gid_t = 0
            if getpeereid(fd, &peer, &group) == 0, peer == uid {
                var timeout = timeval(tv_sec: 1, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                var bytes = [UInt8](repeating: 0, count: 42)
                let size = recv(fd, &bytes, bytes.count, MSG_WAITALL)
                let request = size > 0 ? String(decoding: bytes.prefix(size), as: UTF8.self) : ""
                if request == "STOP " + session + "\n" {
                    close(fd); DispatchQueue.main.async { finish(0) }; return
                }
                if request == "WATCH " + session, watchers < 4 {
                    watchers += 1
                    // Keep the connection open. Process exit closes it, notifying the UI without polling.
                    continue
                }
            }; close(fd)
        }
    }
    child.terminationHandler = { _ in DispatchQueue.main.async { finish(1) } }
    parentSource = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
    parentSource?.setEventHandler { finish(0) }; parentSource?.resume()
    for sig in [SIGTERM, SIGINT, SIGHUP] {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler { finish(0) }; source.resume(); sources.append(source)
    }
    try Data(tun.utf8).write(to: directory.appendingPathComponent("ready"), options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: directory.appendingPathComponent("ready").path)
    if kill(parent, 0) != 0 { finish(0) }
    RunLoop.main.run()
} catch { finish(1) }
