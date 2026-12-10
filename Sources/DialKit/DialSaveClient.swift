import Foundation
import Network
import DialKitCore

/// Finds the `dialkit-save` helper on your Mac and sends it values to write.
///
/// The helper advertises itself on the local network as `_dialkit-save._tcp`.
/// In the Simulator, DialKit also tries the helper's default port on this Mac
/// directly, so Bonjour isn't required there.
@MainActor
final class DialSaveClient: ObservableObject {
    static let shared = DialSaveClient()

    static let serviceType = "_dialkit-save._tcp"
    static let defaultPort: UInt16 = 47474
    private static let codeKey = "DialKit.saveChanges.pairingCode"

    /// True while a helper is reachable. The panel shows Save changes only then.
    @Published private(set) var isAvailable = false

    private var browser: NWBrowser?
    private var serviceEndpoint: NWEndpoint?
    private var localHelperFound = false
    private var started = false

    private init() {}

    var pairingCode: String? {
        get { UserDefaults.standard.string(forKey: Self.codeKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.codeKey) }
    }

    /// Start looking for the helper. Safe to call repeatedly.
    func start() {
        #if DEBUG
        if !started {
            started = true
            startBrowsing()
        }
        probeLocalHelper()
        #endif
    }

    private func startBrowsing() {
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoint = results.first?.endpoint
            Task { @MainActor in
                self?.serviceEndpoint = endpoint
                self?.updateAvailability()
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                Task { @MainActor in
                    self?.serviceEndpoint = nil
                    self?.updateAvailability()
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private var localEndpoint: NWEndpoint? {
        #if targetEnvironment(simulator) || os(macOS)
        return .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.defaultPort)!)
        #else
        return nil
        #endif
    }

    private func probeLocalHelper() {
        guard let localEndpoint else { return }
        Task {
            let reply = try? await Self.exchange(DialSourceRequest(op: "hello"), with: localEndpoint, timeout: 1.5)
            localHelperFound = reply?.ok == true
            updateAvailability()
        }
    }

    private func updateAvailability() {
        let available = serviceEndpoint != nil || localHelperFound
        if available != isAvailable { isAvailable = available }
    }

    /// Send a request to the helper, preferring this Mac's helper in the Simulator.
    func send(_ request: DialSourceRequest) async throws -> DialSourceReply {
        var request = request
        request.code = pairingCode
        if localHelperFound, let localEndpoint {
            if let reply = try? await Self.exchange(request, with: localEndpoint, timeout: 10) {
                return reply
            }
            localHelperFound = false
            updateAvailability()
        }
        guard let serviceEndpoint else { throw DialSaveError.helperNotFound }
        return try await Self.exchange(request, with: serviceEndpoint, timeout: 10)
    }

    /// One JSON line out, one JSON line back.
    private nonisolated static func exchange(_ request: DialSourceRequest, with endpoint: NWEndpoint,
                                             timeout: TimeInterval) async throws -> DialSourceReply {
        var payload = try JSONEncoder().encode(request)
        payload.append(0x0A)
        let connection = NWConnection(to: endpoint, using: .tcp)
        let queue = DispatchQueue(label: "DialKit.saveChanges")
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            let gate = DialOnce()
            var buffer = Data()
            func finish(_ result: Result<Data, Error>) {
                guard gate.claim() else { return }
                connection.cancel()
                continuation.resume(with: result)
            }
            func receive() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { chunk, _, isComplete, error in
                    if let chunk { buffer.append(chunk) }
                    if let newline = buffer.firstIndex(of: 0x0A) {
                        finish(.success(buffer[..<newline]))
                    } else if let error {
                        finish(.failure(error))
                    } else if isComplete {
                        buffer.isEmpty ? finish(.failure(DialSaveError.noReply)) : finish(.success(buffer))
                    } else if buffer.count > 1_000_000 {
                        finish(.failure(DialSaveError.noReply))
                    } else {
                        receive()
                    }
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: payload, completion: .contentProcessed { error in
                        if let error { finish(.failure(error)) } else { receive() }
                    })
                case let .failed(error), let .waiting(error):
                    finish(.failure(error))
                case .cancelled:
                    finish(.failure(DialSaveError.noReply))
                default:
                    break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { finish(.failure(DialSaveError.timedOut)) }
            connection.start(queue: queue)
        }
        return try JSONDecoder().decode(DialSourceReply.self, from: data)
    }
}

enum DialSaveError: LocalizedError {
    case helperNotFound
    case noReply
    case timedOut

    var errorDescription: String? {
        switch self {
        case .helperNotFound: return "DialKit couldn't find dialkit-save on your Mac."
        case .noReply: return "dialkit-save closed the connection without answering."
        case .timedOut: return "dialkit-save didn't answer in time."
        }
    }
}

/// Lets exactly one caller through, from any thread.
private final class DialOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
