import Foundation

public protocol ProcessMonitoring: Sendable {
    func sampleProcesses() async -> [ProcessMetric]
}
