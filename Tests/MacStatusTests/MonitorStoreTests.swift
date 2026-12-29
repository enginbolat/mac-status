import Foundation
import Testing
@testable import MacStatusCore

private actor MockMetricsProvider: SystemMetricsProviding {
    private var snapshots: [SystemMetricsSnapshot]
    private var index = 0

    init(snapshots: [SystemMetricsSnapshot]) {
        self.snapshots = snapshots
    }

    func sample() async -> SystemMetricsSnapshot {
        let current = snapshots[min(index, snapshots.count - 1)]
        index += 1
        return current
    }
}

private actor MockProcessMonitor: ProcessMonitoring {
    var currentProcesses: [ProcessMetric]

    init(processes: [ProcessMetric]) {
        self.currentProcesses = processes
    }

    func sampleProcesses() async -> [ProcessMetric] {
        currentProcesses
    }

    func remove(pid: pid_t) {
        currentProcesses.removeAll { $0.pid == pid }
    }
}

private struct MockProcessTerminator: ProcessTerminating {
    let monitor: MockProcessMonitor

    func terminate(pid: pid_t, force: Bool) async -> TerminationResult {
        await monitor.remove(pid: pid)
        return force ? .terminatedForcefully(pid: pid) : .terminatedGracefully(pid: pid)
    }
}

@Suite("MonitorStore Behavior & Contracts")
@MainActor
struct MonitorStoreTests {
    @Test("StatusBarTitle reflects real temperatures or explicit unavailability")
    func statusBarTitleReflectsAvailability() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date()
        let availableSnapshot = SystemMetricsSnapshot(
            timestamp: now,
            thermal: ThermalSummary(state: .available([
                TemperatureSensorReading(id: "t1", label: "CPU", celsius: 54.4, source: "IOHID")
            ])),
            cpuUsagePercent: .available(23.7),
            fans: .notEquipped(reason: "Fan yok"),
            battery: .notEquipped(reason: "Pil yok"),
            memory: .available(MemoryUsage(usedBytes: 8_000_000_000, totalBytes: 16_000_000_000, compressedBytes: 1_000_000_000, pressure: .normal))
        )
        let unavailableSnapshot = SystemMetricsSnapshot(
            timestamp: now.addingTimeInterval(5),
            thermal: ThermalSummary(state: .unavailable(reason: "Sandbox kısıtı")),
            cpuUsagePercent: .available(18.2),
            fans: .unavailable(reason: "Sandbox kısıtı"),
            battery: .unavailable(reason: "Sandbox kısıtı"),
            memory: .available(MemoryUsage(usedBytes: 8_000_000_000, totalBytes: 16_000_000_000, compressedBytes: 1_000_000_000, pressure: .normal))
        )

        let metricsProvider = MockMetricsProvider(snapshots: [availableSnapshot, unavailableSnapshot])
        let processMonitor = MockProcessMonitor(processes: [])
        let historyStore = JSONLTemperatureHistoryStore(storageURL: tempDir.appending(path: "history.jsonl"))

        let store = MonitorStore(
            metricsProvider: metricsProvider,
            processMonitor: processMonitor,
            processTerminator: MockProcessTerminator(monitor: processMonitor),
            historyStore: historyStore,
            historyPersistInterval: .seconds(60)
        )

        #expect(store.statusBarTitle == "MacStatus")

        await store.refreshNow()
        #expect(store.statusBarTitle == "54°C • CPU 24%")
        #expect(store.historyCount == 1)

        // Second refresh within 60s should update live title without duplicating persisted history
        await store.refreshNow()
        #expect(store.statusBarTitle == "Sıcaklık N/A • CPU 18%")
        #expect(store.historyCount == 1)
    }

    @Test("Sorting, process termination, and history export update MonitorStore state")
    func sortingTerminationAndExport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusStoreOps-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date()
        let snapshot = SystemMetricsSnapshot(
            timestamp: now,
            thermal: ThermalSummary(state: .available([
                TemperatureSensorReading(id: "t1", label: "CPU", celsius: 61.0, source: "IOHID")
            ])),
            cpuUsagePercent: .available(35.0),
            fans: .available([FanReading(id: 0, actualRPM: 0)]),
            battery: .available(BatteryStatus(chargePercent: 85, isCharging: false, powerSource: "Battery Power")),
            memory: .available(MemoryUsage(usedBytes: 8_000_000_000, totalBytes: 16_000_000_000, compressedBytes: 500_000_000, pressure: .normal))
        )

        let pLowEnergyHighRAM = ProcessMetric(
            pid: 101,
            name: "MemoryHog",
            residentMemoryBytes: 4_000_000_000,
            cpuPercent: 1.0,
            wakeupsPerSecond: 2.0,
            energyImpactScore: 1.1,
            isProtectedSystemProcess: false
        )
        let pHighEnergyLowRAM = ProcessMetric(
            pid: 202,
            name: "BatteryDrainer",
            residentMemoryBytes: 200_000_000,
            cpuPercent: 95.0,
            wakeupsPerSecond: 500.0,
            energyImpactScore: 120.0,
            isProtectedSystemProcess: false
        )

        let monitor = MockProcessMonitor(processes: [pLowEnergyHighRAM, pHighEnergyLowRAM])
        let historyStore = JSONLTemperatureHistoryStore(storageURL: tempDir.appending(path: "history.jsonl"))

        let store = MonitorStore(
            metricsProvider: MockMetricsProvider(snapshots: [snapshot]),
            processMonitor: monitor,
            processTerminator: MockProcessTerminator(monitor: monitor),
            historyStore: historyStore
        )

        await store.refreshNow()
        #expect(store.processes.map(\.pid) == [202, 101])

        store.selectedSort = .memory
        #expect(store.processes.map(\.pid) == [101, 202])

        let terminationResult = await store.terminateProcess(pid: 202, force: false)
        #expect(terminationResult == .terminatedGracefully(pid: 202))
        #expect(store.lastTerminationStatus == .terminatedGracefully(pid: 202))
        #expect(store.processes.map(\.pid) == [101])

        let exportURL = tempDir.appending(path: "7day-export.csv")
        let exportStatus = await store.exportHistory(to: exportURL, format: .csv)
        guard case let .succeeded(url: url, recordCount: count, byteCount: _, format: format) = exportStatus else {
            Issue.record("Expected succeeded export, got \(exportStatus)")
            return
        }
        #expect(url == exportURL)
        #expect(count == 1)
        #expect(format == .csv)
        #expect(FileManager.default.fileExists(atPath: exportURL.path))
    }
}
