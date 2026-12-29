import Foundation
import Testing
@testable import MacStatusCore

@Suite("7-Day Temperature History & Export")
struct TemperatureHistoryAndExportTests {
    @Test("JSONLTemperatureHistoryStore enforces 7-day rolling retention across reloads and tolerates corrupt lines")
    func rollingSevenDayRetentionAndReload() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusHistoryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appending(path: "temperature-history.jsonl")
        let store = JSONLTemperatureHistoryStore(storageURL: storeURL)

        let now = Date()
        let eightDaysAgo = now.addingTimeInterval(-8 * 24 * 60 * 60)
        let almostSevenDaysAgo = now.addingTimeInterval(-(7 * 24 * 60 * 60) + 120)
        let oneHourAgo = now.addingTimeInterval(-3600)

        let expiredRecord = TemperatureHistoryRecord(
            timestamp: eightDaysAgo,
            averageCelsius: 42.0,
            peakCelsius: 44.0,
            sensors: [TemperatureSensorReading(id: "s1", label: "CPU", celsius: 42.0, source: "IOHID")]
        )
        let edgeInsideRecord = TemperatureHistoryRecord(
            timestamp: almostSevenDaysAgo,
            averageCelsius: 49.5,
            peakCelsius: 51.0,
            sensors: [TemperatureSensorReading(id: "s1", label: "CPU", celsius: 49.5, source: "IOHID")]
        )
        let recentRecord = TemperatureHistoryRecord(
            timestamp: oneHourAgo,
            averageCelsius: 55.0,
            peakCelsius: 58.5,
            sensors: [TemperatureSensorReading(id: "s1", label: "CPU", celsius: 55.0, source: "IOHID")]
        )
        let currentRecord = TemperatureHistoryRecord(
            timestamp: now,
            averageCelsius: 60.0,
            peakCelsius: 64.0,
            sensors: [TemperatureSensorReading(id: "s1", label: "CPU", celsius: 60.0, source: "IOHID")]
        )

        try await store.append(expiredRecord)
        try await store.append(edgeInsideRecord)
        try await store.append(recentRecord)
        try await store.append(currentRecord)

        let activeRecords = try await store.records(withinWindowEndingAt: now)
        #expect(activeRecords.count == 3)
        #expect(!activeRecords.contains(where: { $0.id == expiredRecord.id }))
        #expect(activeRecords.map(\.id) == [edgeInsideRecord.id, recentRecord.id, currentRecord.id])

        // Append a corrupt truncated line to verify resilience on reload
        let corruptLine = Data("{corrupt_json_line\n".utf8)
        let handle = try FileHandle(forUpdating: storeURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: corruptLine)
        try handle.close()

        let reloadedStore = JSONLTemperatureHistoryStore(storageURL: storeURL)
        let reloadedRecords = try await reloadedStore.records(withinWindowEndingAt: now)
        #expect(reloadedRecords.count == 3)
        #expect(reloadedRecords.map(\.id) == [edgeInsideRecord.id, recentRecord.id, currentRecord.id])
    }

    @Test("TemperatureHistoryExporter exports valid UTF-8 CSV and JSON")
    func exporterProducesValidCSVAndJSON() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "MacStatusExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date()
        let records = [
            TemperatureHistoryRecord(
                timestamp: now.addingTimeInterval(-3600),
                averageCelsius: 51.25,
                peakCelsius: 54.5,
                sensors: [
                    TemperatureSensorReading(id: "s1", label: "CPU, Main", celsius: 51.25, source: "IOHID"),
                    TemperatureSensorReading(id: "s2", label: "GPU", celsius: 54.5, source: "IOHID")
                ]
            ),
            TemperatureHistoryRecord(
                timestamp: now,
                averageCelsius: nil,
                peakCelsius: nil,
                sensors: [],
                statusNote: "Sensör erişimi yok"
            )
        ]

        let exporter = TemperatureHistoryExporter()
        let csvURL = tempDir.appending(path: "export.csv")
        let csvStatus = try exporter.export(records: records, to: csvURL, format: .csv)

        guard case let .succeeded(url: outURL, recordCount: count, byteCount: bytes, format: fmt) = csvStatus else {
            Issue.record("Expected succeeded CSV export, got \(csvStatus)")
            return
        }
        #expect(outURL == csvURL)
        #expect(count == 2)
        #expect(bytes > 0)
        #expect(fmt == .csv)

        let csvContent = try String(contentsOf: csvURL, encoding: .utf8)
        let lines = csvContent.split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines.count == 3)
        #expect(lines[0] == "timestamp_iso8601,average_celsius,peak_celsius,sensor_count,sensors_detail,status_note")
        #expect(lines[1].contains("51.25"))
        #expect(lines[1].contains("54.50"))
        #expect(lines[2].contains("Sensör erişimi yok"))

        // Verify JSON export
        let jsonURL = tempDir.appending(path: "export.json")
        let jsonStatus = try exporter.export(records: records, to: jsonURL, format: .json)
        guard case .succeeded = jsonStatus else {
            Issue.record("Expected succeeded JSON export")
            return
        }

        let jsonData = try Data(contentsOf: jsonURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([TemperatureHistoryRecord].self, from: jsonData)
        #expect(decoded.count == 2)
        #expect(decoded[0].averageCelsius == 51.25)
        #expect(decoded[1].statusNote == "Sensör erişimi yok")
    }
}
