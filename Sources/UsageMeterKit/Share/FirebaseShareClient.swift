import Foundation

/// Firebase project and hosting settings for publishing public share cards.
public struct FirebaseShareConfig: Sendable, Equatable {
    public let projectID: String
    public let hostingBaseURL: URL

    public init(projectID: String, hostingBaseURL: URL? = nil) {
        self.projectID = projectID
        if let hostingBaseURL {
            self.hostingBaseURL = hostingBaseURL
        } else {
            self.hostingBaseURL = URL(string: "https://\(projectID).web.app")
                ?? URL(string: "https://usagemeter-social.web.app")!
        }
    }

    public static let `default` = FirebaseShareConfig(projectID: "usagemeter-social")

    fileprivate var isValid: Bool {
        let validID = !projectID.isEmpty
            && projectID.count <= 63
            && projectID.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 0x30 && scalar.value <= 0x39) // 0-9
                    || (scalar.value >= 0x41 && scalar.value <= 0x5A) // A-Z
                    || (scalar.value >= 0x61 && scalar.value <= 0x7A) // a-z
                    || scalar == "-"
            }
        guard validID,
              let scheme = hostingBaseURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = hostingBaseURL.host,
              !host.isEmpty else {
            return false
        }
        return true
    }
}

/// Successful publish receipt pointing to the public hosted share card.
public struct SharePublishResult: Sendable, Equatable {
    public let shareID: String
    public let url: URL

    public init(shareID: String, url: URL) {
        self.shareID = shareID
        self.url = url
    }
}

/// Typed errors produced by `SharePublishing` implementations.
public enum SharePublishError: Error, LocalizedError, Sendable, Equatable {
    case network(String)
    case httpStatus(Int, String)
    case invalidConfig

    public var errorDescription: String? {
        switch self {
        case .network(let message):
            return "Network error while publishing share card: \(message)"
        case .httpStatus(let code, let body):
            if body.isEmpty {
                return "Server returned HTTP \(code) while publishing share card."
            }
            return "Server returned HTTP \(code): \(body)"
        case .invalidConfig:
            return "Invalid Firebase share configuration."
        }
    }
}

/// Abstraction for uploading anonymized `ShareSnapshotPayload` records.
public protocol SharePublishing: Sendable {
    func publish(_ payload: ShareSnapshotPayload) async throws -> SharePublishResult
}

/// Zero-dependency Firestore REST API v1 client using `URLSession`.
public struct FirestoreRESTShareClient: SharePublishing {
    public static let shareIDLength = 14
    private static let shareIDAlphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")

    public let config: FirebaseShareConfig
    private let session: URLSession
    private let idGenerator: @Sendable () -> String

    public init(
        config: FirebaseShareConfig = .default,
        session: URLSession = .shared,
        idGenerator: @escaping @Sendable () -> String = FirestoreRESTShareClient.generateShareID
    ) {
        self.config = config
        self.session = session
        self.idGenerator = idGenerator
    }

    public func publish(_ payload: ShareSnapshotPayload) async throws -> SharePublishResult {
        guard config.isValid else {
            throw SharePublishError.invalidConfig
        }

        let shareID = idGenerator()
        guard Self.isValidShareID(shareID) else {
            throw SharePublishError.invalidConfig
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "firestore.googleapis.com"
        components.path = "/v1/projects/\(config.projectID)/databases/(default)/documents/shares"
        components.queryItems = [URLQueryItem(name: "documentId", value: shareID)]

        guard let endpoint = components.url else {
            throw SharePublishError.invalidConfig
        }

        let body = try Self.firestoreDocumentJSON(for: payload)

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SharePublishError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SharePublishError.network("Unexpected non-HTTP response.")
        }

        guard (200...299).contains(http.statusCode) else {
            let preview = Self.errorBodyPreview(data)
            throw SharePublishError.httpStatus(http.statusCode, preview)
        }

        let shareURL = config.hostingBaseURL
            .appendingPathComponent("s")
            .appendingPathComponent(shareID)
        return SharePublishResult(shareID: shareID, url: shareURL)
    }

    /// Encodes a `ShareSnapshotPayload` into Firestore REST API v1 document JSON.
    public static func firestoreDocumentJSON(for payload: ShareSnapshotPayload) throws -> Data {
        var providerFields: [String: FirestoreValue] = [:]
        for (key, value) in payload.providers {
            providerFields[key] = .integer(value)
        }

        let modelValues: [FirestoreValue] = payload.topModels.map { model in
            .map([
                "name": .string(model.name),
                "provider": .string(model.provider),
                "tokens": .integer(model.tokens),
                "sharePercent": .integer(model.sharePercent),
                "cacheHitPercent": .integer(model.cacheHitPercent)
            ])
        }

        let sparklineValues: [FirestoreValue] = payload.dailySparkline.map { .integer($0) }

        let document = FirestoreDocument(fields: [
            "schemaVersion": .integer(payload.schemaVersion),
            "theme": .string(payload.theme.rawValue),
            "displayName": .string(payload.displayName),
            "createdAt": .string(payload.createdAt),
            "periodLabel": .string(payload.periodLabel),
            "totalTokens": .integer(payload.totalTokens),
            "todayTokens": .integer(payload.todayTokens),
            "cacheHitPercent": .integer(payload.cacheHitPercent),
            "efficiencyScore": .integer(payload.efficiencyScore),
            "activeDays": .integer(payload.activeDays),
            "sessions": .integer(payload.sessions),
            "providers": .map(providerFields),
            "topModels": .array(modelValues),
            "insightHighlight": .string(payload.insightHighlight),
            "dailySparkline": .array(sparklineValues)
        ])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(document)
    }

    /// Generates a URL-safe random 14-character alphanumeric share identifier (`[A-Za-z0-9]`).
    public static func generateShareID() -> String {
        var generator = SystemRandomNumberGenerator()
        var chars = String()
        chars.reserveCapacity(shareIDLength)
        for _ in 0..<shareIDLength {
            let index = Int.random(in: 0..<shareIDAlphabet.count, using: &generator)
            chars.append(shareIDAlphabet[index])
        }
        return chars
    }

    private static func isValidShareID(_ shareID: String) -> Bool {
        guard shareID.count == shareIDLength else { return false }
        return shareID.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
        }
    }

    private static func errorBodyPreview(_ data: Data) -> String {
        guard let text = String(data: data, encoding: .utf8) else { return "" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 240 {
            return String(trimmed.prefix(240))
        }
        return trimmed
    }
}

// MARK: - Firestore REST v1 Wire Encoding

private struct FirestoreDocument: Encodable {
    let fields: [String: FirestoreValue]
}

private enum FirestoreValue: Encodable {
    case integer(Int)
    case string(String)
    case map([String: FirestoreValue])
    case array([FirestoreValue])

    private enum CodingKeys: String, CodingKey {
        case integerValue
        case stringValue
        case mapValue
        case arrayValue
    }

    private struct MapContainer: Encodable {
        let fields: [String: FirestoreValue]
    }

    private struct ArrayContainer: Encodable {
        let values: [FirestoreValue]
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .integer(let value):
            try container.encode(String(value), forKey: .integerValue)
        case .string(let value):
            try container.encode(value, forKey: .stringValue)
        case .map(let fields):
            try container.encode(MapContainer(fields: fields), forKey: .mapValue)
        case .array(let values):
            try container.encode(ArrayContainer(values: values), forKey: .arrayValue)
        }
    }
}
