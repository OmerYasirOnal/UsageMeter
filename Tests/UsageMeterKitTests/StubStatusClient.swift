import UsageMeterKit

/// Answers with a fixed status or error.
struct StubStatusClient: StatusClient {
    private let result: Result<ServiceStatus, any Error>

    init(_ status: ServiceStatus) { result = .success(status) }
    init(error: any Error) { result = .failure(error) }

    func fetch() async throws -> ServiceStatus { try result.get() }
}
