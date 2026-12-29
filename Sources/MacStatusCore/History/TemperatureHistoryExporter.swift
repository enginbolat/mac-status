import Foundation

public struct TemperatureHistoryExporter: Sendable {
    public init() {}

    public func export(
        records: [TemperatureHistoryRecord],
        to destinationURL: URL,
        format: ExportFormat
    ) throws -> ExportStatus {
        let sorted = records.sorted { $0.timestamp < $1.timestamp }
        let parentDir = destinationURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parentDir.path) {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let data: Data
        switch format {
        case .csv:
            data = encodeCSV(sorted)
        case .json:
            data = try encodeJSON(sorted)
        }

        try data.write(to: destinationURL, options: .atomic)
        return .succeeded(
            url: destinationURL,
            recordCount: sorted.count,
            byteCount: data.count,
            format: format
        )
    }

    private func encodeCSV(_ records: [TemperatureHistoryRecord]) -> Data {
        let posixLocale = Locale(identifier: "en_US_POSIX")
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime]

        var lines: [String] = [
            "timestamp_iso8601,average_celsius,peak_celsius,sensor_count,sensors_detail,status_note"
        ]
        lines.reserveCapacity(records.count + 1)

        for record in records {
            let timestampStr = isoFormatter.string(from: record.timestamp)
            let avgStr = record.averageCelsius.map {
                String(format: "%.2f", locale: posixLocale, $0)
            } ?? ""
            let peakStr = record.peakCelsius.map {
                String(format: "%.2f", locale: posixLocale, $0)
            } ?? ""
            let countStr = "\(record.sensors.count)"
            let sensorsDetail = record.sensors
                .map { "\($0.label):\(String(format: "%.1f", locale: posixLocale, $0.celsius))C" }
                .joined(separator: "; ")
            let statusNote = record.statusNote ?? ""

            let row = [
                csvEscape(timestampStr),
                avgStr,
                peakStr,
                countStr,
                csvEscape(sensorsDetail),
                csvEscape(statusNote)
            ].joined(separator: ",")
            lines.append(row)
        }

        let csvString = lines.joined(separator: "\n") + "\n"
        return Data(csvString.utf8)
    }

    private func encodeJSON(_ records: [TemperatureHistoryRecord]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(records)
    }

    private func csvEscape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let doubled = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(doubled)\""
        }
        return field
    }
}
