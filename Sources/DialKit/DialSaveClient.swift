import Foundation
import Network
import DialKitCore

/// Finds the `dialkit-save` helper on your Mac and sends it values to write.
///
/// On a phone, DialKit finds the helper on the local network as `_dialkit-save._tcp`.
/// The Simulator runs on the Mac itself, so it talks to the helper's port on this
/// Mac directly and never uses Bonjour.
@MainActor
final class DialSaveClient: ObservableObject {
    static let shared = DialSaveClient()

    static let serviceType = "_dialkit-save._tcp"
    static let defaultPort: UInt16 = 47474
    /// A large project can take a while to search; don't report a failure for a save that's still working.
    static let saveTimeout: TimeInterval = 30

    /// The key that proves to `dialkit-save` that you built this app. A Debug-only build
    /// phase copies it from your project's `.dialkit/save-key` into the app as `DialKitSaveKey`.
    nonisolated static let saveKey: String? = {
        let file = Bundle.main.url(forResource: "DialKitSaveKey", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let info = Bundle.main.object(forInfoDictionaryKey: "DialKitSaveKey") as? String
        return dialSaveKey(bundledFile: file, infoValue: info)
    }()

    /// True while a helper is reachable. The panel shows Save changes only then.
    @Published private(set) var isAvailable = false

    private var browser: NWBrowser?
    private var serviceEndpoint: NWEndpoint?
    /// Every helper Bonjour sees. With two Macs on one network, the one that owns the
    /// panel's file is the one to use.
    private var serviceEndpoints: [NWEndpoint] = []
    /// Helpers that refused this build's save key. They stay hidden until the app is rebuilt.
    private var refusedEndpoints: Set<NWEndpoint> = []
    private var checkingEndpoint: NWEndpoint?
    private var loggedKeyProblem = false
    private var localHelperFound = false
    private var started = false

    private init() {}

    /// Start looking for the helper. Safe to call repeatedly.
    func start() {
        #if DEBUG
        if localEndpoint != nil {
            probeLocalHelper()
        } else if !started {
            started = true
            startBrowsing()
        }
        #endif
    }

    private func startBrowsing() {
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.map(\.endpoint)
            Task { @MainActor in
                self?.serviceEndpoints = endpoints
                self?.browseResultsChanged(endpoints.first)
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                Task { @MainActor in
                    self?.restartBrowsing()
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// Bonjour can drop a service for a moment, for example while the phone's Wi-Fi
    /// saves power right after a save. Keep Save showing while the helper still answers.
    private func browseResultsChanged(_ endpoint: NWEndpoint?) {
        if endpoint != nil {
            // Keep a helper that already worked if it's still listed.
            if let current = serviceEndpoint, serviceEndpoints.contains(current) { return }
            if let candidate = serviceEndpoints.first(where: { !refusedEndpoints.contains($0) }) {
                checkKey(with: candidate)
            } else if serviceEndpoint != nil {
                serviceEndpoint = nil
                updateAvailability()
            }
            return
        }
        guard let last = serviceEndpoint else { return }
        Task {
            let reply = try? await Self.exchange(DialSourceRequest(op: "hello"), with: last, timeout: 2)
            if reply?.ok != true, serviceEndpoint == last {
                serviceEndpoint = nil
                updateAvailability()
            }
        }
    }

    /// Show Save only for a helper that accepts this build's key and proves it with a signed
    /// reply. A device that only claims to be the helper is ignored. No answer at all keeps the
    /// old behavior of showing Save, since Wi-Fi can be slow to answer.
    private func checkKey(with endpoint: NWEndpoint) {
        guard checkingEndpoint != endpoint else { return }
        checkingEndpoint = endpoint
        Task {
            let outcome: Result<DialSourceReply, Error>
            do {
                outcome = .success(try await Self.exchange(DialSourceRequest(op: "hello"), with: endpoint, timeout: 3))
            } catch {
                outcome = .failure(error)
            }
            checkingEndpoint = nil
            switch outcome {
            case let .success(reply) where reply.error == DialSourceReply.wrongKey:
                refuse(endpoint)
                return
            case .failure(DialSaveAuth.ReplyError.unverified):
                refuse(endpoint, logKeyProblem: false)
                return
            default:
                break
            }
            if serviceEndpoint == nil || !serviceEndpoints.contains(serviceEndpoint!) {
                serviceEndpoint = endpoint
                updateAvailability()
            }
        }
    }

    private func refuse(_ endpoint: NWEndpoint, logKeyProblem: Bool = true) {
        refusedEndpoints.insert(endpoint)
        if serviceEndpoint == endpoint {
            serviceEndpoint = nil
            updateAvailability()
        }
        #if DEBUG
        if logKeyProblem, !loggedKeyProblem {
            loggedKeyProblem = true
            print("""
            [DialKit] dialkit-save on your Mac refused this build: it has \(Self.saveKey == nil ? "no" : "a different") save key. \
            Set up Save changes as DialKit's README describes, then build and run in Debug. Copy still works.
            """)
        }
        #endif
        // Another helper on the network may still accept this build.
        if let next = serviceEndpoints.first(where: { !refusedEndpoints.contains($0) }) {
            checkKey(with: next)
        }
    }

    /// Start a fresh browser after the old one failed, so Save comes back by itself.
    private func restartBrowsing() {
        browser?.cancel()
        browser = nil
        Task {
            try? await Task.sleep(for: .seconds(2))
            if browser == nil { startBrowsing() }
        }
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
        if let localEndpoint {
            do {
                return try await Self.exchange(request, with: localEndpoint, timeout: Self.saveTimeout)
            } catch {
                localHelperFound = false
                updateAvailability()
                throw error
            }
        }
        guard let first = serviceEndpoint else { throw DialSaveError.helperNotFound }
        // Try the helper that last worked, then any other one on the network. A helper
        // answers "outside" when the panel's file isn't in its project.
        var candidates = [first] + serviceEndpoints.filter { $0 != first && !refusedEndpoints.contains($0) }
        var lastReply: DialSourceReply?
        while !candidates.isEmpty {
            let endpoint = candidates.removeFirst()
            let reply: DialSourceReply
            do {
                reply = try await Self.exchange(request, with: endpoint, timeout: Self.saveTimeout)
            } catch DialSaveAuth.ReplyError.unverified {
                // Not the real helper: it couldn't sign its answer with this build's key.
                refuse(endpoint, logKeyProblem: false)
                lastReply = DialSourceReply(error: "A device on this network answered like dialkit-save but couldn't prove it. Nothing was saved there.")
                continue
            }
            if reply.error == DialSourceReply.outsideProject {
                lastReply = reply
                continue
            }
            if reply.error == DialSourceReply.wrongKey {
                refuse(endpoint)
                lastReply = DialSourceReply(error: "dialkit-save refused this build's save key. Rebuild the app in Debug, then save again.")
                continue
            }
            serviceEndpoint = endpoint
            return reply
        }
        return lastReply ?? DialSourceReply(error: "No dialkit-save on this network is watching this project.")
    }

    /// One JSON line out, one JSON line back.
    private nonisolated static func exchange(_ request: DialSourceRequest, with endpoint: NWEndpoint,
                                             timeout: TimeInterval) async throws -> DialSourceReply {
        // Sign with the key; never send it. Only this Mac's loopback may answer unsigned.
        let (line, nonce) = try DialSaveAuth.encode(request, key: saveKey)
        let payload = line + Data([0x0A])
        let requireSigned = !Self.isLoopback(endpoint)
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
        return try DialSaveAuth.decodeReply(data, key: saveKey, nonce: nonce, requireSigned: requireSigned)
    }

    private nonisolated static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case let .ipv4(address): return address.isLoopback
        case let .ipv6(address): return address.isLoopback
        default: return false
        }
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
