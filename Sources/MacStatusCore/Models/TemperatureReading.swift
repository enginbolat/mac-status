import Foundation

public struct TemperatureSensorReading: Identifiable, Sendable, Equatable, Codable {
    public let id: String
    public let label: String
    public let celsius: Double
    public let source: String

    public init(id: String, label: String, celsius: Double, source: String) {
        self.id = id
        self.label = label
        self.celsius = celsius
        self.source = source
    }
}

public struct ThermalSummary: Sendable, Equatable {
    public let state: SensorState<[TemperatureSensorReading]>

    public init(state: SensorState<[TemperatureSensorReading]>) {
        self.state = state
    }

    public var readings: [TemperatureSensorReading] {
        state.value ?? []
    }

    public var averageCelsius: Double? {
        guard case let .available(sensors) = state, !sensors.isEmpty else {
            return nil
        }
        let sum = sensors.reduce(0.0) { $0 + $1.celsius }
        return sum / Double(sensors.count)
    }

    public var peakCelsius: Double? {
        guard case let .available(sensors) = state else {
            return nil
        }
        return sensors.map(\.celsius).max()
    }
}
