import DialKitSaveCore
import Foundation
import Network

// dialkit-save: lets DialKit's Save changes button write tuned values into your Swift code.
//
//   dialkit-save [--root <folder>] [--port <port>] [--no-lan]
//
// Run it from your app's project folder while you work. The Simulator connects over
// this Mac's loopback; a phone on the same Wi-Fi finds it with Bonjour and must send the
// save key from <root>/.dialkit/save-key, which a Debug build phase bundles into your app.
// It only ever replaces literal values in .swift files under --root, and prints every save.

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

    func handle(_ connection: NWConnection) {
        guard isLocalNetwork(connection.endpoint) else {
            connection.cancel()
            return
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

    var warnedAboutKey = false

    func answer(_ request: SaveRequest, from connection: NWConnection) -> SaveReply {
        guard SaveKey.allows(request.key, expected: key, fromLoopback: isLoopback(connection.endpoint)) else {
            if !warnedAboutKey {
                warnedAboutKey = true
                print("[dialkit] refused a device without the right save key. Rebuild the app so it bundles \(SaveKey.url(root: saver.root).path).")
            }
            return SaveReply(error: SaveReply.wrongKey)
        }
        switch request.op {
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

let server = Server(options: parseOptions())
server.start()
signal(SIGINT) { _ in
    print("\n[dialkit] Save changes is off")
    exit(0)
}
dispatchMain()
