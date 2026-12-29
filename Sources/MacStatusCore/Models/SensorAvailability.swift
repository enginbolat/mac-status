import Foundation

public enum SensorState<Value: Sendable & Equatable>: Sendable, Equatable {
    case available(Value)
    case notEquipped(reason: String)
    case unavailable(reason: String)

    public var value: Value? {
        if case let .available(value) = self {
            return value
        }
        return nil
    }

    public var statusReason: String? {
        switch self {
        case .available:
            return nil
        case let .notEquipped(reason), let .unavailable(reason):
            return reason
        }
    }

    public var isAvailable: Bool {
        if case .available = self {
            return true
        }
        return false
    }
}
