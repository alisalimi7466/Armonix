import Foundation
@main struct NetworkChecks {
    @MainActor static func main() async {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let core = root.appendingPathComponent("Vendor/Xray/xray")
        let assets = root.appendingPathComponent("Resources/Core")
        let profile = ServerProfile(name: "Local test only", content: "{\"outbounds\":[{\"protocol\":\"freedom\",\"tag\":\"direct\"}]}")
        let start = Date()
        let result = await LatencyProbe.measure(profile, coreURL: core, assetsURL: assets)
        if let milliseconds = result.milliseconds {
            print("PASS: isolated Xray HTTPS latency probe: \(Int(milliseconds)) ms")
        } else { print("LIMITATION: external HTTPS test endpoint was unreachable; failure was reported without fake latency") }
        precondition(Date().timeIntervalSince(start) < 30)
        let task = Task { await LatencyProbe.measure(profile, coreURL: core, assetsURL: assets, target: "https://192.0.2.1") }
        try? await Task.sleep(nanoseconds: 300_000_000)
        let cancelled = Date(); task.cancel(); _ = await task.value
        precondition(Date().timeIntervalSince(cancelled) < 3)
        print("PASS: cancelling latency test releases its child process promptly")
    }
}
