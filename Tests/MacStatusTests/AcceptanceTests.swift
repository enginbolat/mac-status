import Darwin
import Foundation
import Testing
@testable import MacStatusCore

private struct UnavailableMetricsProvider: SystemMetricsProviding {
    let thermalReason: String
    let cpuReason: String
    let fanState: SensorState<[FanReading]>
    let batteryState: SensorState<BatteryStatus>
    let memoryReason: String

    func sample() async -> SystemMetricsSnapshot {
        SystemMetricsSnapshot(
            timestamp: Date(),
            thermal: ThermalSummary(state: .unavailable(reason: thermalReason)),
            cpuUsagePercent: .unavailable(reason: cpuReason),
            fans: fanState,
            battery: batteryState,
            memory: .unavailable(reason: memoryReason)
        )
    }
}

private actor StaticProcessMonitor: ProcessMonitoring {
    func sampleProcesses() async -> [ProcessMetric] { [] }
}

private struct NoopProcessTerminator: ProcessTerminating {
    func terminate(pid: pid_t, force: Bool) async -> TerminationResult {
        .notFound(pid: pid)
    }
}

private func parseCSVRow(_ line: String) -> [String] {
    var fields: [String] = []
    var current = ""
    var inQuotes = false
    var iterator = line.makeIterator()

    while let char = iterator.next() {
        if inQuotes {
            if char == "\"" {
                // Look ahead for escaped quote or end of quoted field
                if let nextChar = iterator.next() {
                    if nextChar == "\"" {
                        current.append("\"")
                    } else if nextChar == "," {
                        fields.append(current)
                        current = ""
                        inQuotes = false
                    } else {
                        current.append(nextChar)
                        inQuotes = false
                    }
                } else {
                    inQuotes = false
                }
            } else {
                current.append(char)
            }
        } else if char == "\"" {
            inQuotes = true
        } else if char == "," {
            fields.append(current)
            current = ""
        } else {
            current.append(char)
        }
    }
    fields.append(current)
    return fields
}

@Suite("Black-Box End-to-End Acceptance")
@MainActor
struct AcceptanceTests {
    @Test("Live MonitorStore refreshes metrics, ranks Energy/RAM processes, and terminates a controlled child process")
    func liveSamplingRankingAndControlledTermination() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusAcceptLive-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let historyURL = tempDir.appending(path: "temperature-history.jsonl")
        let store = MonitorStore(
            metricsProvider: MacSystemMetricsProvider(),
            processMonitor: LibprocProcessSampler(),
            processTerminator: PosixProcessTerminator(),
            historyStore: JSONLTemperatureHistoryStore(storageURL: historyURL),
            historyPersistInterval: .seconds(60)
        )

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        let childPID = child.processIdentifier

        defer {
            if child.isRunning {
                child.terminate()
                child.waitUntilExit()
            }
        }

        // First refresh establishes sampler baseline and persists initial history record immediately
        await store.refreshNow()
        #expect(store.latestSnapshot != nil)
        #expect(store.historyCount == 1)

        // Poll briefly until the spawned child appears in the real refreshed process list
        var observedChild = store.processes.contains(where: { $0.pid == childPID })
        if !observedChild {
            for _ in 0..<15 {
                try await Task.sleep(for: .milliseconds(60))
                await store.refreshNow()
                if store.processes.contains(where: { $0.pid == childPID }) {
                    observedChild = true
                    break
                }
            }
        }
        #expect(observedChild, "Controlled child PID \(childPID) must appear in MonitorStore.processes")

        // Verify Energy / Battery ranking order and consumption details
        store.selectedSort = .energyImpact
        let energyList = store.processes
        #expect(!energyList.isEmpty)
        #expect(energyList.contains(where: { $0.residentMemoryBytes > 0 }))
        for (lhs, rhs) in zip(energyList, energyList.dropFirst()) {
            #expect(lhs.energyImpactScore >= rhs.energyImpactScore)
        }

        // Verify RAM ranking order
        store.selectedSort = .memory
        let memoryList = store.processes
        #expect(memoryList.count == energyList.count)
        for (lhs, rhs) in zip(memoryList, memoryList.dropFirst()) {
            #expect(lhs.residentMemoryBytes >= rhs.residentMemoryBytes)
        }

        // Terminate the controlled child via MonitorStore and verify exit + removal
        let result = await store.terminateProcess(pid: childPID, force: false)
        #expect(result == .terminatedGracefully(pid: childPID))
        #expect(store.lastTerminationStatus == .terminatedGracefully(pid: childPID))

        child.waitUntilExit()
        #expect(!child.isRunning)
        #expect(!store.processes.contains(where: { $0.pid == childPID }))
    }

    @Test("Live MonitorStore enforces 7-day temperature history window and exports readable CSV/JSON")
    func sevenDayRetentionAndExportEndToEnd() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusAcceptHistory-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let historyURL = tempDir.appending(path: "temperature-history.jsonl")
        let historyStore = JSONLTemperatureHistoryStore(storageURL: historyURL)

        let now = Date()
        let expiredEightDaysAgo = now.addingTimeInterval(-8 * 24 * 60 * 60)
        let insideSevenDays = now.addingTimeInterval(-(7 * 24 * 60 * 60) + 300)
        let threeDaysAgo = now.addingTimeInterval(-3 * 24 * 60 * 60)

        try await historyStore.append(
            TemperatureHistoryRecord(
                timestamp: expiredEightDaysAgo,
                averageCelsius: 39.0,
                peakCelsius: 41.0,
                sensors: [TemperatureSensorReading(id: "old", label: "CPU", celsius: 39.0, source: "IOHID")]
            )
        )
        try await historyStore.append(
            TemperatureHistoryRecord(
                timestamp: insideSevenDays,
                averageCelsius: 47.25,
                peakCelsius: 50.5,
                sensors: [TemperatureSensorReading(id: "edge", label: "CPU", celsius: 47.25, source: "IOHID")]
            )
        )
        try await historyStore.append(
            TemperatureHistoryRecord(
                timestamp: threeDaysAgo,
                averageCelsius: 53.75,
                peakCelsius: 57.0,
                sensors: [TemperatureSensorReading(id: "mid", label: "CPU", celsius: 53.75, source: "IOHID")]
            )
        )

        let store = MonitorStore(
            metricsProvider: MacSystemMetricsProvider(),
            processMonitor: LibprocProcessSampler(),
            processTerminator: PosixProcessTerminator(),
            historyStore: historyStore
        )

        // Appends live sample and compacts >7-day expired record
        await store.refreshNow()
        #expect(store.historyCount == 3)

        let csvURL = tempDir.appending(path: "mac-status-7gun.csv")
        let csvStatus = await store.exportHistory(to: csvURL, format: .csv)
        guard case let .succeeded(url: outURL, recordCount: csvCount, byteCount: csvBytes, format: csvFormat) = csvStatus else {
            Issue.record("Expected CSV export to succeed, got \(csvStatus)")
            return
        }
        #expect(outURL == csvURL)
        #expect(csvCount == 3)
        #expect(csvBytes > 0)
        #expect(csvFormat == .csv)

        let csvContent = try String(contentsOf: csvURL, encoding: .utf8)
        let lines = csvContent.split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines.count == 4)
        #expect(lines[0] == "timestamp_iso8601,average_celsius,peak_celsius,sensor_count,sensors_detail,status_note")

        let isoParser = ISO8601DateFormatter()
        isoParser.formatOptions = [.withInternetDateTime]
        let windowStart = now.addingTimeInterval(-JSONLTemperatureHistoryStore.retentionSeconds - 5)
        let windowEnd = Date().addingTimeInterval(5)

        var parsedTimestamps: [Date] = []
        for rowLine in lines.dropFirst() {
            let cols = parseCSVRow(rowLine)
            #expect(cols.count == 6)

            let parsedDate = isoParser.date(from: cols[0])
            #expect(parsedDate != nil, "Invalid ISO-8601 timestamp in CSV: \(cols[0])")
            if let parsedDate {
                #expect(parsedDate >= windowStart && parsedDate <= windowEnd)
                parsedTimestamps.append(parsedDate)
            }

            let sensorCount = Int(cols[3])
            #expect(sensorCount != nil)
            if let sensorCount, sensorCount > 0 {
                #expect(Double(cols[1]) != nil)
                #expect(Double(cols[2]) != nil)
            } else {
                #expect(cols[1].isEmpty && cols[2].isEmpty)
                #expect(!cols[5].isEmpty)
            }
        }
        #expect(parsedTimestamps.count == 3)
        #expect(!csvContent.contains("39.00"))

        // Also validate JSON export parity
        let jsonURL = tempDir.appending(path: "mac-status-7gun.json")
        let jsonStatus = await store.exportHistory(to: jsonURL, format: .json)
        guard case let .succeeded(url: _, recordCount: jsonCount, byteCount: jsonBytes, format: jsonFormat) = jsonStatus else {
            Issue.record("Expected JSON export to succeed, got \(jsonStatus)")
            return
        }
        #expect(jsonCount == 3)
        #expect(jsonBytes > 0)
        #expect(jsonFormat == .json)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([TemperatureHistoryRecord].self, from: Data(contentsOf: jsonURL))
        #expect(decoded.count == 3)
        #expect(decoded.allSatisfy { $0.timestamp >= windowStart && $0.timestamp <= windowEnd })
    }

    @Test("Unavailable sensors surface explicit status across statusBarTitle, history record, and CSV export")
    func unavailableSensorsNeverFabricateData() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusAcceptUnavailable-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let thermalReason = "AppleSMC erişimi reddedildi"
        let provider = UnavailableMetricsProvider(
            thermalReason: thermalReason,
            cpuReason: "CPU sensör hatası",
            fanState: .notEquipped(reason: "Fan donanımı yok"),
            batteryState: .notEquipped(reason: "Pil donanımı yok"),
            memoryReason: "Bellek okunamadı"
        )
        let historyStore = JSONLTemperatureHistoryStore(storageURL: tempDir.appending(path: "history.jsonl"))

        let store = MonitorStore(
            metricsProvider: provider,
            processMonitor: StaticProcessMonitor(),
            processTerminator: NoopProcessTerminator(),
            historyStore: historyStore
        )

        await store.refreshNow()
        #expect(store.statusBarTitle == "Sıcaklık N/A • CPU N/A")
        #expect(store.historyCount == 1)

        let records = try await historyStore.records(withinWindowEndingAt: Date().addingTimeInterval(5))
        #expect(records.count == 1)
        #expect(records[0].averageCelsius == nil)
        #expect(records[0].peakCelsius == nil)
        #expect(records[0].sensors.isEmpty)
        #expect(records[0].statusNote == thermalReason)

        let csvURL = tempDir.appending(path: "unavailable-export.csv")
        let exportStatus = await store.exportHistory(to: csvURL, format: .csv)
        guard case .succeeded = exportStatus else {
            Issue.record("Expected CSV export to succeed even when sensors are unavailable, got \(exportStatus)")
            return
        }

        let csvContent = try String(contentsOf: csvURL, encoding: .utf8)
        let lines = csvContent.split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines.count == 2)
        let cols = parseCSVRow(lines[1])
        #expect(cols.count == 6)
        #expect(cols[1].isEmpty)
        #expect(cols[2].isEmpty)
        #expect(cols[3] == "0")
        #expect(cols[5] == thermalReason)
    }
}
