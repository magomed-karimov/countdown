import Foundation

/// JSON export / import format. Versioned so future changes stay readable.
public enum EventTransfer {
    public static let currentVersion = 1

    public struct Document: Codable, Sendable {
        public var version: Int
        public var exportedAt: Date
        public var events: [CountdownEvent]
    }

    public enum TransferError: Error, Equatable, LocalizedError {
        case unreadable
        case unsupportedVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .unreadable: "The file isn’t a valid Countdown export."
            case .unsupportedVersion(let v): "This export was made by a newer version of Countdown (format \(v))."
            }
        }
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        // Millisecond precision so an export/import round trip keeps timestamps.
        e.dateEncodingStrategy = .custom { date, encoder in
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var c = encoder.singleValueContainer()
            try c.encode(f.string(from: date))
        }
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: s) { return d }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date \(s)")
        }
        return d
    }

    public static func export(_ events: [CountdownEvent], exportedAt: Date = .now) throws -> Data {
        try encoder.encode(Document(version: currentVersion, exportedAt: exportedAt, events: events))
    }

    public static func `import`(_ data: Data) throws -> [CountdownEvent] {
        struct VersionProbe: Decodable { var version: Int }
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else { throw TransferError.unreadable }
        guard probe.version <= currentVersion else { throw TransferError.unsupportedVersion(probe.version) }
        guard let doc = try? decoder.decode(Document.self, from: data) else { throw TransferError.unreadable }
        return doc.events
    }

    public struct MergeResult: Sendable {
        public var toInsertOrUpdate: [CountdownEvent]
    }

    /// Incoming events win only when they are new or newer than the local copy.
    public static func merge(existing: [CountdownEvent], incoming: [CountdownEvent]) -> MergeResult {
        let byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b })
        var out: [CountdownEvent] = []
        var seen = Set<UUID>()
        for e in incoming where seen.insert(e.id).inserted {
            if let local = byID[e.id], local.updatedAt >= e.updatedAt { continue }
            out.append(e)
        }
        return MergeResult(toInsertOrUpdate: out)
    }
}
