import DialKitSaveCore
import Foundation
import Network

// dialkit-save: lets DialKit's Save changes button write tuned values into your Swift code.
//
//   dialkit-save [--root <folder>] [--port <port>] [--no-lan]
//
// Run it from your app's project folder while you work. The Simulator connects over
// this Mac's loopback. A phone on the same Wi-Fi finds it with Bonjour and pairs once
// with the code printed below.

setvbuf(stdout, nil, _IOLBF, 0)

struct Options {
    var root = FileManager.default.currentDirectoryPath
    var port: UInt16 = 47474
    var lan = true
}

func parseOptions() -> Options {
    var options = Options()
    var arguments = CommandLine.arguments.dropFirst().makeIterator()
    while let argument = arguments.next() {
        switch argument {
        case "--root":
            guard let value = arguments.next() else { fail("--root needs a folder") }
            options.root = (value as NSString).expandingTildeInPath
        case "--port":
            guard let value = arguments.next(), let port = UInt16(value) else { fail("--port needs a number") }
            options.port = port
        case "--no-lan":
            options.lan = false
        case "-h", "--help":
            print("""
            Usage: dialkit-save [--root <folder>] [--port <port>] [--no-lan]

              --root    The folder that holds your app's Swift code. Defaults to the current folder.
              --port    The port to listen on. Defaults to 47474.
              --no-lan  Accept the Simulator only, not phones on your network.
            """)
            exit(0)
        default:
            fail("unknown option \(argument). Run dialkit-save --help.")
        }
    }
    return options
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("[dialkit] \(message)\n".utf8))
    exit(1)
}

// MARK: - Pairing code

/// A six-digit code, kept in ~/.dialkit/save-code so a phone pairs only once.
func pairingCode() -> String {
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dialkit", isDirectory: true)
    let file = folder.appendingPathComponent("save-code")
    if let saved = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       saved.count == 6, saved.allSatisfy(\.isNumber) {
        return saved
    }
    let code = String(format: "%06d", Int.random(in: 0...999_999))
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
    FileManager.default.createFile(atPath: file.path, contents: Data(code.utf8), attributes: [.posixPermissions: 0o600])
    return code
}

// MARK: - Who is connecting

/// This Mac's own addresses. The Simulator can reach the helper through any of them.
func ownAddresses() -> Set<String> {
    var addresses: Set<String> = ["127.0.0.1", "::1"]
    var pointer: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&pointer) == 0, let first = pointer else { return addresses }
    defer { freeifaddrs(pointer) }
    for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
        guard let address = entry.pointee.ifa_addr else { continue }
        let family = address.pointee.sa_family
        guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(family == UInt8(AF_INET) ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
        if getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            addresses.insert(normalize(String(cString: host)))
        }
    }
    return addresses
}

func normalize(_ address: String) -> String {
    var value = address
    if let percent = value.firstIndex(of: "%") { value = String(value[..<percent]) }
    if value.hasPrefix("::ffff:") { value = String(value.dropFirst(7)) }
    return value.lowercased()
}

func remoteAddress(of connection: NWConnection) -> String? {
    guard case let .hostPort(host, _) = connection.endpoint else { return nil }
    switch host {
    case let .ipv4(address): return normalize("\(address)")
    case let .ipv6(address): return normalize("\(address)")
    case let .name(name, _): return normalize(name)
    @unknown default: return nil
    }
}

// MARK: - Server

final class Server {
    let options: Options
    let saver: SourceSaver
    let code: String
    let queue = DispatchQueue(label: "dialkit-save")
    var wrongCodes = 0
    var listener: NWListener?

    init(options: Options) {
        self.options = options
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: options.root, isDirectory: &isDirectory), isDirectory.boolValue else {
            fail("\(options.root) is not a folder")
        }
        saver = SourceSaver(root: URL(fileURLWithPath: options.root, isDirectory: true))
        code = pairingCode()
    }

    func start() {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if !options.lan {
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: options.port)!)
        }
        let listener: NWListener
        do {
            listener = options.lan
                ? try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: options.port)!)
                : try NWListener(using: parameters)
        } catch {
            fail("could not start on port \(options.port): \(error.localizedDescription)")
        }
        if options.lan {
            let host = Host.current().localizedName ?? "Mac"
            listener.service = NWListener.Service(name: "DialKit on \(host)", type: "_dialkit-save._tcp")
        }
        listener.stateUpdateHandler = { [options, saver, code] state in
            switch state {
            case .ready:
                print("[dialkit] Save changes is on: writing to \(saver.root.path)")
                if options.lan {
                    print("[dialkit] Phone pairing code: \(code) (asked once per phone)")
                } else {
                    print("[dialkit] Simulator only (--no-lan)")
                }
            case let .failed(error):
                fail("stopped: \(error.localizedDescription)")
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.handle(connection) }
        listener.start(queue: queue)
        self.listener = listener
    }

    func handle(_ connection: NWConnection) {
        var buffer = Data()
        func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] chunk, _, isComplete, error in
                guard let self else { return }
                if let chunk { buffer.append(chunk) }
                if let newline = buffer.firstIndex(of: 0x0A) {
                    self.respond(to: buffer[..<newline], on: connection)
                } else if error != nil || isComplete || buffer.count > SaveLimits.requestBytes {
                    connection.cancel()
                } else {
                    receive()
                }
            }
        }
        connection.start(queue: queue)
        receive()
        queue.asyncAfter(deadline: .now() + 15) { connection.cancel() }
    }

    func respond(to data: Data, on connection: NWConnection) {
        let reply: SaveReply
        if let request = try? JSONDecoder().decode(SaveRequest.self, from: data) {
            reply = answer(request, from: connection)
        } else {
            reply = SaveReply(error: "dialkit-save couldn't read the request. Update DialKit and dialkit-save to the same version.")
        }
        var payload = (try? JSONEncoder().encode(reply)) ?? Data("{}".utf8)
        payload.append(0x0A)
        connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
    }

    func answer(_ request: SaveRequest, from connection: NWConnection) -> SaveReply {
        let address = remoteAddress(of: connection)
        let isLocal = address.map { ownAddresses().contains($0) } ?? false
        if !isLocal {
            guard options.lan else { return SaveReply(error: "dialkit-save is running with --no-lan") }
            if wrongCodes >= 10 { return SaveReply(error: "locked") }
            guard request.code == code else {
                if request.code != nil {
                    wrongCodes += 1
                    print("[dialkit] wrong pairing code from \(address ?? "unknown device")")
                }
                return SaveReply(error: "pair")
            }
        }
        switch request.op {
        case "hello":
            return SaveReply(ok: true)
        case "apply":
            let outcome = saver.apply(request)
            log(outcome, panel: request.panel)
            return SaveReply(ok: true, results: outcome.results, files: outcome.files)
        default:
            return SaveReply(error: "dialkit-save doesn't know \"\(request.op)\". Update dialkit-save.")
        }
    }

    func log(_ outcome: SourceSaver.Outcome, panel: String?) {
        let saved = outcome.results.filter(\.saved).count
        let name = panel.map { " from \"\($0)\"" } ?? ""
        if saved > 0 {
            let files = outcome.files.isEmpty ? "your code (already up to date)" : outcome.files.joined(separator: ", ")
            print("[dialkit] saved \(saved) value\(saved == 1 ? "" : "s")\(name) to \(files)")
        }
        for skipped in outcome.results where !skipped.saved {
            print("[dialkit]   skipped \(skipped.path): \(skipped.reason ?? "not written")")
        }
    }
}

let server = Server(options: parseOptions())
server.start()
signal(SIGINT) { _ in
    print("\n[dialkit] Save changes is off")
    exit(0)
}
dispatchMain()
