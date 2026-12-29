import Foundation

public struct TemperatureHistoryRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let averageCelsius: Double?
    public let peakCelsius: Double?
    public let sensors: [TemperatureSensorReading]
    public let statusNote: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        averageCelsius: Double?,
        peakCelsius: Double?,
        sensors: [TemperatureSensorReading],
        statusNote: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.averageCelsius = averageCelsius
        self.peakCelsius = peakCelsius
        self.sensors = sensors
        self.statusNote = statusNote
    }
}

public enum ExportFormat: String, Sendable, Equatable {
    case csv
    case json
}

public enum ExportStatus: Sendable, Equatable {
    case succeeded(url: URL, recordCount: Int, byteCount: Int, format: ExportFormat)
    case failed(message: String)
}
