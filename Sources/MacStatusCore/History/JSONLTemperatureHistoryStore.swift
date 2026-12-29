import Foundation

public actor JSONLTemperatureHistoryStore: TemperatureHistoryStoring {
    public static let retentionSeconds: TimeInterval = 7 * 24 * 60 * 60 // 604_800 seconds (7 days)

    public static var defaultStorageURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "MacStatus", directoryHint: .isDirectory)
            .appending(path: "temperature-history.jsonl", directoryHint: .notDirectory)
    }

    public let storageURL: URL

    private var cachedRecords: [TemperatureHistoryRecord] = []
    private var isLoaded = false
    private var needsRewrite = false

    public init(storageURL: URL = JSONLTemperatureHistoryStore.defaultStorageURL) {
        self.storageURL = storageURL
    }

    public func append(_ record: TemperatureHistoryRecord) async throws {
        try loadIfNeeded()

        let existingMax = cachedRecords.map(\.timestamp).max()
        cachedRecords.append(record)

        let effectiveLatest = existingMax.map { max($0, record.timestamp) } ?? record.timestamp
        let cutoff = effectiveLatest.addingTimeInterval(-Self.retentionSeconds)

        let beforeCount = cachedRecords.count
        cachedRecords.removeAll { $0.timestamp < cutoff }
        let didCompact = cachedRecords.count != beforeCount

        if didCompact || needsRewrite || !FileManager.default.fileExists(atPath: storageURL.path) {
            try rewriteAllAtomically()
            needsRewrite = false
        } else {
            try appendSingleLine(record)
        }
    }

    public func records(withinWindowEndingAt referenceDate: Date) async throws -> [TemperatureHistoryRecord] {
        try loadIfNeeded()
        let cutoff = referenceDate.addingTimeInterval(-Self.retentionSeconds)
        return cachedRecords
            .filter { $0.timestamp >= cutoff && $0.timestamp <= referenceDate }
            .sorted { $0.timestamp < $1.timestamp }
    }

    public func prune(olderThan cutoffDate: Date) async throws {
        try loadIfNeeded()
        let beforeCount = cachedRecords.count
        cachedRecords.removeAll { $0.timestamp < cutoffDate }
        if cachedRecords.count != beforeCount || needsRewrite {
            try rewriteAllAtomically()
            needsRewrite = false
        }
    }

    // MARK: - Persistence Helpers

    private func loadIfNeeded() throws {
        guard !isLoaded else { return }
        isLoaded = true

        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            cachedRecords = []
            return
        }

        let data = try Data(contentsOf: storageURL)
        guard !data.isEmpty else {
            cachedRecords = []
            return
        }

        let decoder = Self.makeDecoder()
        let content = String(decoding: data, as: UTF8.self)
        var loaded: [TemperatureHistoryRecord] = []
        var sawCorruptLine = false

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let lineData = trimmed.data(using: .utf8) else {
                sawCorruptLine = true
                continue
            }
            do {
                let record = try decoder.decode(TemperatureHistoryRecord.self, from: lineData)
                loaded.append(record)
            } catch {
                // Skip malformed or truncated JSONL line cleanly
                sawCorruptLine = true
            }
        }

        cachedRecords = loaded
        if sawCorruptLine {
            needsRewrite = true
        }
    }

    private func appendSingleLine(_ record: TemperatureHistoryRecord) throws {
        try ensureParentDirectoryExists()
        let encoder = Self.makeEncoder()
        var lineData = try encoder.encode(record)
        lineData.append(0x0A) // '\n'

        let handle = try FileHandle(forUpdating: storageURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: lineData)
        try handle.synchronize()
    }

    private func rewriteAllAtomically() throws {
        try ensureParentDirectoryExists()
        let encoder = Self.makeEncoder()
        var output = Data()
        for record in cachedRecords {
            let encoded = try encoder.encode(record)
            output.append(encoded)
            output.append(0x0A)
        }
        try output.write(to: storageURL, options: .atomic)
    }

    private func ensureParentDirectoryExists() throws {
        let parentDir = storageURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parentDir.path) {
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let timestamp = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: timestamp)
            }
            let str = try container.decode(String.self)

            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: str) {
                return date
            }

            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: str) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid date value: \(str)"
            )
        }
        return decoder
    }
}
