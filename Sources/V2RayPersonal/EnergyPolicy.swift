import Foundation
import AppKit
import Combine

struct EnergyPolicy: Equatable {
    var visible = true
    var sleeping = false
    var lowPower = false
    var thermalPressure = false
    var metricsInterval: TimeInterval? {
        guard visible, !sleeping else { return nil }
        return thermalPressure ? 10 : lowPower ? 5 : 2
    }
    var animate: Bool { visible && !sleeping && !thermalPressure }
    var frameInterval: TimeInterval { lowPower ? 1.0 / 10 : 1.0 / 20 }
    var probeConcurrency: Int { lowPower || thermalPressure ? 1 : 3 }
}

@MainActor
final class EnergyState: ObservableObject {
    @Published private(set) var policy = EnergyPolicy()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var sleeping = false
    private var screenSleeping = false
    init() {
        let center = NotificationCenter.default
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification,
                     NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            observers.append((center, token))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if notification.name == NSWorkspace.willSleepNotification { self.sleeping = true }
                    if notification.name == NSWorkspace.didWakeNotification { self.sleeping = false }
                    if notification.name == NSWorkspace.screensDidSleepNotification { self.screenSleeping = true }
                    if notification.name == NSWorkspace.screensDidWakeNotification { self.screenSleeping = false }
                    self.refresh()
                }
            }
            observers.append((workspace, token))
        }
        refresh()
    }
    func refresh() {
        let visible = NSApp.isActive && NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) }
        let next = EnergyPolicy(visible: visible && !screenSleeping, sleeping: sleeping,
                                lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                thermalPressure: ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
        if policy != next { policy = next }
    }
    deinit { for (center, observer) in observers { center.removeObserver(observer) } }
}
