import Foundation
import Synchronization
import UIKit

/// When the phone can spare the work.
protocol AnalysisConditions: Sendable {
    /// False in Low Power Mode and when the phone is hot. Then nothing is measured.
    var allowsAnalysis: Bool { get }
    /// Also charging. Then the whole library is measured.
    var allowsBackfill: Bool { get }
    /// Something above may have changed.
    func changes() -> AsyncStream<Void>
}

final class DeviceConditions: AnalysisConditions {
    private let isCharging = Mutex(false)

    @MainActor
    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
    }

    var allowsAnalysis: Bool {
        let process = ProcessInfo.processInfo
        return !process.isLowPowerModeEnabled && (process.thermalState == .nominal || process.thermalState == .fair)
    }

    var allowsBackfill: Bool { allowsAnalysis && isCharging.withLock { $0 } }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let names = [UIDevice.batteryStateDidChangeNotification, .NSProcessInfoPowerStateDidChange,
                         ProcessInfo.thermalStateDidChangeNotification]
            let tasks = names.map { name in
                Task { @MainActor [weak self] in
                    for await _ in NotificationCenter.default.notifications(named: name).map({ _ in }) {
                        self?.readBattery()
                        continuation.yield()
                    }
                }
            }
            continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        }
    }

    @MainActor
    private func readBattery() {
        let state = UIDevice.current.batteryState
        isCharging.withLock { $0 = state == .charging || state == .full }
    }
}
