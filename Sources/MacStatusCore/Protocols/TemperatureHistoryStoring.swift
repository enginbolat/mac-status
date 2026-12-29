import Foundation

public protocol TemperatureHistoryStoring: Sendable {
    func append(_ record: TemperatureHistoryRecord) async throws
    func records(withinWindowEndingAt referenceDate: Date) async throws -> [TemperatureHistoryRecord]
    func prune(olderThan cutoffDate: Date) async throws
}
