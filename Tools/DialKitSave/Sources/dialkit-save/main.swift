import DialKitSaveCore
import Foundation
import Network

// dialkit-save: lets DialKit's Save changes button write tuned values into your Swift code.
//
//   dialkit-save [--root <folder>] [--port <port>] [--no-lan]
//   dialkit-save start [--root <folder>]    run it in the background, once
//   dialkit-save stop
//
// Run it from your app's project folder while you work. The Simulator connects over
// this Mac's loopback; a phone on the same Wi-Fi finds it with Bonjour and must send the
// save key from <root>/.dialkit/save-key, which a Debug build phase bundles into your app.
// It only ever replaces literal values in .swift files under --root, and prints every save.

setvbuf(stdout, nil, _IOLBF, 0)

struct Options {
    enum Command { case run, start, stop }
    var command = Command.run
    var root = FileManager.default.currentDirectoryPath
    var port: UInt16 = 47474
    var lan = true
}

func parseOptions() -> Options {
    var options = Options()
    var rest = CommandLine.arguments.dropFirst()
    switch rest.first {
    case "start": options.command = .start; rest = rest.dropFirst()
    case "stop": options.command = .stop; rest = rest.dropFirst()
    default: break
    }
    var arguments = rest.makeIterator()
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

            dialkit-save start [--root <folder>] runs it in the background, with no Terminal, if it isn't
            already running for that folder. DialKit's Debug build phase calls this for you.
            Its log is in ~/Library/Logs/DialKitSave.log. dialkit-save stop turns it off.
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

// MARK: - Who may connect

/// Only this Mac and devices on the local network: loopback, private IPv4 ranges,
/// link-local and unique-local IPv6. Connections over a VPN or a public address are refused.
func isLocalNetwork(_ endpoint: NWEndpoint) -> Bool {
    guard case let .hostPort(host, _) = endpoint else { return false }
    switch host {
    case let .ipv4(address):
        let b = [UInt8](address.rawValue)
        guard b.count == 4 else { return false }
        return b[0] == 127 || b[0] == 10 || (b[0] == 172 && (16...31).contains(b[1]))
            || (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254)
    case let .ipv6(address):
        if address.isLoopback || address.isLinkLocal { return true }
        if let mapped = address.asIPv4 { return isLocalNetwork(.hostPort(host: .ipv4(mapped), port: 0)) }
        let b = [UInt8](address.rawValue)
        return b.count == 16 && (b[0] & 0xFE) == 0xFC
    default:
        return false
    }
}

func isLoopback(_ endpoint: NWEndpoint) -> Bool {
    guard case let .hostPort(host, _) = endpoint else { return false }
    switch host {
    case let .ipv4(address):
        return address.isLoopback
    case let .ipv6(address):
        if address.isLoopback { return true }
        if let mapped = address.asIPv4 { return mapped.isLoopback }
        return false
    default:
        return false
    }
}

/// Request text shown in the log: no control or invisible characters, and kept short,
/// so a request can't rewrite or hide lines in this terminal.
func printable(_ text: String) -> String {
    let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: return "?"
        default: return scalar
        }
    }))
    return cleaned.count > 120 ? String(cleaned.prefix(120)) + "…" : cleaned
}

// MARK: - Server

final class Server {
    let options: Options
    let saver: SourceSaver
    let key: String
    let queue = DispatchQueue(label: "dialkit-save")
    var listener: NWListener?

    init(options: Options) {
        self.options = options
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: options.root, isDirectory: &isDirectory), isDirectory.boolValue else {
            fail("\(options.root) is not a folder")
        }
        let root = URL(fileURLWithPath: options.root, isDirectory: true)
        saver = SourceSaver(root: root)
        do {
            key = try SaveKey.loadOrCreate(root: root)
        } catch {
            fail("could not read or create \(SaveKey.url(root: root).path): \(error.localizedDescription)")
        }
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
        listener.stateUpdateHandler = { [options, saver] state in
            switch state {
            case .ready:
                print("[dialkit] Save changes is on: writing to \(saver.root.path)")
                if options.lan {
                    print("[dialkit] The Simulator and phones on this Wi-Fi can save. Run with --no-lan for the Simulator only.")
                    print("[dialkit] Phones need the save key in \(SaveKey.url(root: saver.root).path), bundled into Debug builds.")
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

    /// At most this many connections at once, so one device can't tie the helper up.
    static let maxConnections = 16
    var openConnections = Set<ObjectIdentifier>()

    func handle(_ connection: NWConnection) {
        guard isLocalNetwork(connection.endpoint), openConnections.count < Self.maxConnections else {
            connection.cancel()
            return
        }
        let id = ObjectIdentifier(connection)
        openConnections.insert(id)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                self?.openConnections.remove(id)
            default:
                break
            }
        }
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

    let nonces = NonceCache()

    func respond(to data: Data, on connection: NWConnection) {
        var reply: SaveReply
        var payload: Data
        switch SaveAuth.verify(data, key: key, fromLoopback: isLoopback(connection.endpoint), nonces: nonces) {
        case let .accept(request, signReply):
            reply = answer(request, from: connection)
            if signReply {
                // Sign the answer, with the request's nonce inside, so the app can tell it came
                // from this helper and answers its own request.
                reply.nonce = request.nonce
                payload = (try? JSONEncoder().encode(SaveAuth.sign(reply, key: key))) ?? Data("{}".utf8)
            } else {
                payload = (try? JSONEncoder().encode(reply)) ?? Data("{}".utf8)
            }
        case .refuse:
            if !warnedAboutKey {
                warnedAboutKey = true
                print("[dialkit] refused a device without the right save key. Rebuild the app so it bundles \(SaveKey.url(root: saver.root).path).")
            }
            payload = (try? JSONEncoder().encode(SaveReply(error: SaveReply.wrongKey))) ?? Data("{}".utf8)
        case .unreadable:
            reply = SaveReply(error: "dialkit-save couldn't read the request. Update DialKit and dialkit-save to the same version.")
            payload = (try? JSONEncoder().encode(reply)) ?? Data("{}".utf8)
        }
        payload.append(0x0A)
        connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
    }

    var warnedAboutKey = false
    let startedAt = Date().timeIntervalSince1970

    func answer(_ request: SaveRequest, from connection: NWConnection) -> SaveReply {
        switch request.op {
        case "status" where isLoopback(connection.endpoint):
            return SaveReply(ok: true, root: saver.root.standardizedFileURL.path, started: startedAt,
                             pid: Int(getpid()))
        case "hello":
            return SaveReply(ok: true)
        case "apply":
            let outcome = saver.apply(request)
            // Another helper on the network may own this panel's project; the app tries it next.
            if outcome.outsideProject { return SaveReply(error: SaveReply.outsideProject) }
            log(outcome, panel: request.panel)
            return SaveReply(ok: true, results: outcome.results, files: outcome.files)
        default:
            return SaveReply(error: "dialkit-save doesn't know \"\(request.op)\". Update dialkit-save.")
        }
    }

    func log(_ outcome: SourceSaver.Outcome, panel: String?) {
        let saved = outcome.results.filter(\.saved).count
        let name = panel.map { " from \"\(printable($0))\"" } ?? ""
        if saved > 0 {
            let files = outcome.files.isEmpty ? "your code (already up to date)" : outcome.files.joined(separator: ", ")
            print("[dialkit] saved \(saved) value\(saved == 1 ? "" : "s")\(name) to \(files)")
        }
        for skipped in outcome.results where !skipped.saved {
            print("[dialkit]   skipped \(printable(skipped.path)): \(printable(skipped.reason ?? "not written"))")
        }
    }
}

// MARK: - Background helper (start / stop)

let backgroundLog = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/DialKitSave.log").path

/// Asks the helper on this Mac's loopback what it is doing. Nil when nothing answers.
func runningStatus(port: UInt16, timeout: TimeInterval = 1.5) -> SaveReply? {
    let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    let queue = DispatchQueue(label: "dialkit-save.status")
    let done = DispatchSemaphore(value: 0)
    var buffer = Data()
    var reply: SaveReply?
    func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { chunk, _, isComplete, error in
            if let chunk { buffer.append(chunk) }
            if let newline = buffer.firstIndex(of: 0x0A) {
                reply = try? JSONDecoder().decode(SaveReply.self, from: buffer[..<newline])
                done.signal()
            } else if error != nil || isComplete {
                done.signal()
            } else {
                receive()
            }
        }
    }
    connection.stateUpdateHandler = { state in
        switch state {
        case .ready:
            var payload = (try? JSONEncoder().encode(SaveRequest(op: "status"))) ?? Data()
            payload.append(0x0A)
            connection.send(content: payload, completion: .contentProcessed { _ in receive() })
        case .failed, .waiting:
            done.signal()
        default:
            break
        }
    }
    connection.start(queue: queue)
    _ = done.wait(timeout: .now() + timeout)
    connection.cancel()
    return reply
}

func waitFor(_ condition: () -> Bool, seconds: Double) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.2)
    }
    return condition()
}

/// Stops the helper running on this Mac's loopback, if it's one of ours.
func stopBackground(port: UInt16) {
    guard let status = runningStatus(port: port), let pid = status.pid, pid > 1 else { return }
    kill(pid_t(pid), SIGTERM)
    _ = waitFor({ runningStatus(port: port, timeout: 0.5) == nil }, seconds: 5)
}

/// Starts the helper in the background, detached from this process, so it keeps running
/// with no Terminal window. It inherits the permissions of whatever started it (Xcode, when
/// the build pre-action runs this), so it can read a project in a protected folder such as
/// Downloads. A helper already running for the same folder, and as new as this build, is left
/// alone, so there's only ever one.
func startBackground(_ options: Options) -> Never {
    let root = URL(fileURLWithPath: options.root).standardizedFileURL.path
    guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
        fail("couldn't find this program's path")
    }
    let built = ((try? FileManager.default.attributesOfItem(atPath: executable.path)[.modificationDate]) as? Date)?
        .timeIntervalSince1970 ?? 0

    if let status = runningStatus(port: options.port) {
        if status.root == root, (status.started ?? 0) >= built {
            print("[dialkit] Save changes is already on for \(root)")
            exit(0)
        }
        print("[dialkit] restarting the helper for \(root)")
        stopBackground(port: options.port)
        if runningStatus(port: options.port) != nil {
            fail("another dialkit-save is using port \(options.port). Stop it with Control-C, then build again.")
        }
    }

    // Append mode, so the helper's lines and ours never overwrite each other.
    let fd = open(backgroundLog, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    guard fd >= 0 else { fail("couldn't open \(backgroundLog)") }
    let log = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    let process = Process()
    process.executableURL = executable
    // Separate arguments, never a shell string, so any folder name is safe.
    process.arguments = ["--root", root, "--port", String(options.port)] + (options.lan ? [] : ["--no-lan"])
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = log
    process.standardError = log
    do { try process.run() } catch { fail("couldn't start the helper: \(error.localizedDescription)") }
    if waitFor({ runningStatus(port: options.port, timeout: 0.5)?.root == root }, seconds: 10) {
        print("[dialkit] Save changes is on for \(root). Log: \(backgroundLog)")
        exit(0)
    }
    fail("the helper didn't start. See \(backgroundLog)")
}

let options = parseOptions()
switch options.command {
case .start:
    startBackground(options)
case .stop:
    stopBackground(port: options.port)
    print("[dialkit] Save changes is off")
    exit(0)
case .run:
    break
}

let server = Server(options: options)
server.start()
signal(SIGINT) { _ in
    print("\n[dialkit] Save changes is off")
    exit(0)
}
signal(SIGTERM) { _ in
    print("[dialkit] Save changes is off")
    exit(0)
}
// Running in the background, keep going when the build that started it ends.
signal(SIGHUP, SIG_IGN)
dispatchMain()
