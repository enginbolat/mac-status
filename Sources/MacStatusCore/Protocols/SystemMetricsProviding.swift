import Foundation

public protocol SystemMetricsProviding: Sendable {
    func sample() async -> SystemMetricsSnapshot
}
