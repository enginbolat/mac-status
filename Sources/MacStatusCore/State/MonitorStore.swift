import Foundation
import Observation

@MainActor
@Observable
public final class MonitorStore {
    private let metricsProvider: any SystemMetricsProviding
    private let processMonitor: any ProcessMonitoring
    private let processTerminator: any ProcessTerminating
    private let historyStore: any TemperatureHistoryStoring
    private let exporter: TemperatureHistoryExporter
    private let sampleInterval: Duration
    private let historyPersistInterval: Duration

    private var pollingTask: Task<Void, Never>?
    private var lastHistoryPersistDate: Date?
    private var rawProcesses: [ProcessMetric] = []

    public private(set) var latestSnapshot: SystemMetricsSnapshot?
    public private(set) var processes: [ProcessMetric] = []
    public var selectedSort: ProcessSortMetric = .energyImpact {
        didSet {
            processes = Self.sortProcesses(rawProcesses, by: selectedSort)
        }
    }
    public private(set) var historyCount: Int = 0
    public private(set) var oldestHistoryDate: Date?
    public private(set) var newestHistoryDate: Date?
    public private(set) var lastTerminationStatus: TerminationResult?
    public private(set) var lastExportStatus: ExportStatus?
    public private(set) var isRefreshing: Bool = false
    public private(set) var isRunning: Bool = false

    public init(
        metricsProvider: any SystemMetricsProviding = MacSystemMetricsProvider(),
        processMonitor: any ProcessMonitoring = LibprocProcessSampler(),
        processTerminator: any ProcessTerminating = PosixProcessTerminator(),
        historyStore: any TemperatureHistoryStoring = JSONLTemperatureHistoryStore(),
        exporter: TemperatureHistoryExporter = TemperatureHistoryExporter(),
        sampleInterval: Duration = .seconds(2),
        historyPersistInterval: Duration = .seconds(60)
    ) {
        self.metricsProvider = metricsProvider
        self.processMonitor = processMonitor
        self.processTerminator = processTerminator
        self.historyStore = historyStore
        self.exporter = exporter
        self.sampleInterval = sampleInterval
        self.historyPersistInterval = historyPersistInterval
    }

    public var statusBarTitle: String {
        guard let snapshot = latestSnapshot else {
            return "MacStatus"
        }

        let thermalPart: String
        if let avg = snapshot.thermal.averageCelsius {
            thermalPart = "\(Int(avg.rounded()))°C"
        } else {
            thermalPart = "Sıcaklık N/A"
        }

        let cpuPart: String
        if case let .available(cpu) = snapshot.cpuUsagePercent {
            cpuPart = "CPU \(Int(cpu.rounded()))%"
        } else {
            cpuPart = "CPU N/A"
        }

        return "\(thermalPart) • \(cpuPart)"
    }

    public func start() {
        guard pollingTask == nil else { return }
        isRunning = true
        pollingTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshNow()
            while !Task.isCancelled {
                try? await Task.sleep(for: self.sampleInterval)
                if Task.isCancelled { break }
                await self.refreshNow()
            }
        }
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        isRunning = false
    }

    public func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let snapshotTask = metricsProvider.sample()
        async let processesTask = processMonitor.sampleProcesses()

        let snapshot = await snapshotTask
        let sampledProcesses = await processesTask

        latestSnapshot = snapshot
        rawProcesses = sampledProcesses
        processes = Self.sortProcesses(sampledProcesses, by: selectedSort)

        let persistSeconds = Self.durationSeconds(historyPersistInterval)
        let shouldPersist: Bool
        if let lastDate = lastHistoryPersistDate {
            shouldPersist = snapshot.timestamp.timeIntervalSince(lastDate) >= persistSeconds
        } else {
            shouldPersist = true
        }

        if shouldPersist {
            let record = TemperatureHistoryRecord(
                timestamp: snapshot.timestamp,
                averageCelsius: snapshot.thermal.averageCelsius,
                peakCelsius: snapshot.thermal.peakCelsius,
                sensors: snapshot.thermal.readings,
                statusNote: snapshot.thermal.state.statusReason
            )
            do {
                try await historyStore.append(record)
                lastHistoryPersistDate = snapshot.timestamp
            } catch {
                // History persistence failure shouldn't crash live telemetry updates
            }
        }

        await refreshHistoryMetadata(referenceDate: snapshot.timestamp)
    }

    @discardableResult
    public func terminateProcess(pid: pid_t, force: Bool) async -> TerminationResult {
        let result = await processTerminator.terminate(pid: pid, force: force)
        lastTerminationStatus = result

        switch result {
        case .terminatedGracefully, .terminatedForcefully, .notFound:
            rawProcesses.removeAll { $0.pid == pid }
            processes = Self.sortProcesses(rawProcesses, by: selectedSort)
            let updated = await processMonitor.sampleProcesses()
            rawProcesses = updated
            processes = Self.sortProcesses(updated, by: selectedSort)
        case .protectedProcess, .permissionDenied, .failed:
            break
        }

        return result
    }

    @discardableResult
    public func exportHistory(to url: URL, format: ExportFormat) async -> ExportStatus {
        do {
            let records = try await historyStore.records(withinWindowEndingAt: Date())
            let status = try exporter.export(records: records, to: url, format: format)
            lastExportStatus = status
            return status
        } catch {
            let status = ExportStatus.failed(message: error.localizedDescription)
            lastExportStatus = status
            return status
        }
    }

    private func refreshHistoryMetadata(referenceDate: Date) async {
        do {
            let records = try await historyStore.records(withinWindowEndingAt: referenceDate)
            historyCount = records.count
            oldestHistoryDate = records.first?.timestamp
            newestHistoryDate = records.last?.timestamp
        } catch {
            // Keep prior metadata if history read temporarily fails
        }
    }

    private static func sortProcesses(_ list: [ProcessMetric], by metric: ProcessSortMetric) -> [ProcessMetric] {
        switch metric {
        case .energyImpact:
            return list.sorted { lhs, rhs in
                if lhs.energyImpactScore != rhs.energyImpactScore {
                    return lhs.energyImpactScore > rhs.energyImpactScore
                }
                if lhs.cpuPercent != rhs.cpuPercent {
                    return lhs.cpuPercent > rhs.cpuPercent
                }
                if lhs.residentMemoryBytes != rhs.residentMemoryBytes {
                    return lhs.residentMemoryBytes > rhs.residentMemoryBytes
                }
                return lhs.pid < rhs.pid
            }
        case .memory:
            return list.sorted { lhs, rhs in
                if lhs.residentMemoryBytes != rhs.residentMemoryBytes {
                    return lhs.residentMemoryBytes > rhs.residentMemoryBytes
                }
                if lhs.energyImpactScore != rhs.energyImpactScore {
                    return lhs.energyImpactScore > rhs.energyImpactScore
                }
                return lhs.pid < rhs.pid
            }
        }
    }

    private static func durationSeconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds) + (TimeInterval(components.attoseconds) / 1e18)
    }
}
