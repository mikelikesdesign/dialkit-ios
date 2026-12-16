import Combine
import Foundation

public struct DialStep: Equatable, Codable {
    public var duration: Double
    public var to: [String: Double]
    public var transition: DialTransition?

    public init(duration: Double, to: [String: Double], transition: DialTransition? = nil) {
        self.duration = duration
        self.to = to
        self.transition = transition
    }
}

public struct DialTrack: Equatable, Codable {
    public var delay: Double
    public var from: Double
    public var steps: [DialStep]

    /// Steps use "value" as the property name for this scalar track.
    public init(delay: Double = 0, from: Double, steps: [DialStep]) {
        self.delay = delay
        self.from = from
        self.steps = steps
    }

    public init(delay: Double = 0, from: Double, to: Double, duration: Double, transition: DialTransition? = nil) {
        self.init(delay: delay, from: from, steps: [.init(duration: duration, to: ["value": to], transition: transition)])
    }

    public var length: Double { steps.reduce(0) { $0 + max(0.001, $1.duration) } }
}

public struct DialClip: Equatable, Codable {
    public var at: Double
    public var duration: Double
    public var from: [String: Double]
    public var to: [String: Double]
    public var transition: DialTransition
    public var loop: Bool
    public var steps: [DialStep]
    public var props: [String: DialTrack]

    public init(
        at: Double = 0, duration: Double? = nil, from: [String: Double] = [:], to: [String: Double] = [:],
        transition: DialTransition = .spring(.time(duration: 0.5, bounce: 0.2)), loop: Bool = false,
        steps: [DialStep] = [], props: [String: DialTrack] = [:]
    ) {
        self.at = max(0, at)
        self.duration = max(0.001, duration ?? transition.timelineDuration)
        self.from = from
        self.to = to
        self.transition = transition
        self.loop = loop
        self.steps = steps
        self.props = props
    }

    public var length: Double {
        if !props.isEmpty { return max(0.001, props.values.map { $0.delay + $0.length }.max() ?? 0) }
        return steps.isEmpty ? max(0.001, duration) : steps.reduce(0) { $0 + max(0.001, $1.duration) }
    }

    package mutating func resize(to newLength: Double) {
        let ratio = max(0.01, newLength) / length
        if steps.isEmpty && props.isEmpty {
            if case let .easing(d, bezier) = transition, d == duration {
                transition = .easing(duration: d * ratio, bezier: bezier)
            }
            duration *= ratio
        }
        for i in steps.indices { steps[i].duration *= ratio }
        for key in props.keys {
            guard var track = props[key] else { continue }
            track.delay *= ratio
            for i in track.steps.indices { track.steps[i].duration *= ratio }
            props[key] = track
        }
    }

    public func sample(at time: Double, wrapped: Double = 0, ended: Bool = false) -> DialClipSample {
        let elapsed = time - at + (loop ? wrapped : 0)
        func phase(_ t: Double, length: Double) -> Double {
            guard t > 0, length > 0 else { return 0 }
            return loop && !ended ? t.truncatingRemainder(dividingBy: length) : min(t, length)
        }
        let local = phase(elapsed, length: length)
        var start = from, end = to, index = 0
        var current: [String: Double]
        if !props.isEmpty {
            start = [:]
            end = [:]
            current = [:]
            for (key, track) in props {
                let t = phase(elapsed - track.delay, length: track.length)
                let result = sequence(track.steps, start: ["value": track.from], time: t)
                start[key] = track.from
                end[key] = result.end["value"]
                current[key] = result.current["value"]
            }
        } else if !steps.isEmpty {
            let result = sequence(steps, start: from, time: local)
            current = result.current
            end = result.end
            index = result.index
        } else {
            current = interpolate(from, to, transition.fraction(local / length))
        }
        let done = loop ? ended : elapsed >= length
        return .init(
            at: at, duration: length, started: elapsed >= 0, active: elapsed >= 0 && !done,
            done: done, progress: local / length, step: index, from: start, to: end, current: current)
    }

    private func sequence(_ steps: [DialStep], start: [String: Double], time: Double)
        -> (current: [String: Double], end: [String: Double], index: Int)
    {
        var elapsed = time, previous = start, current = start, index = 0
        for (i, step) in steps.enumerated() {
            let duration = max(0.001, step.duration)
            if elapsed >= 0 {
                let fraction = (step.transition ?? transition).fraction(min(1, elapsed / duration))
                current = interpolate(previous, step.to, fraction)
                index = i
            }
            previous.merge(step.to) { _, next in next }
            elapsed -= duration
        }
        return (current, previous, index)
    }

    private func interpolate(_ start: [String: Double], _ end: [String: Double], _ fraction: Double) -> [String: Double] {
        start.merging(end) { a, b in a + fraction * (b - a) }
    }
}

public struct DialClipSample: Equatable {
    public let at, duration: Double
    public let started, active, done: Bool
    public let progress: Double
    public let step: Int
    public let from, to, current: [String: Double]
    public var animate: [String: Double] { started ? to : from }
}

extension DialTransition {
    package var timelineDuration: Double {
        switch self {
        case .easing(let duration, _), .spring(.time(let duration, _)): return duration
        case .spring(let spring):
            let physics = spring.resolvedPhysics
            let omega = sqrt(physics.stiffness / physics.mass)
            let decay = physics.damping / (2 * physics.mass)
            let rate = decay > omega ? decay - sqrt(decay * decay - omega * omega) : decay
            return min(60, 6 / max(0.001, rate))
        }
    }

    func fraction(_ t: Double) -> Double {
        guard t > 0 && t < 1 else { return t <= 0 ? 0 : 1 }
        switch self {
        case let .easing(_, curve):
            func coordinate(_ a: Double, _ b: Double, _ u: Double) -> Double {
                let v = 1 - u
                return 3 * v * v * u * a + 3 * v * u * u * b + u * u * u
            }
            var lo = 0.0, hi = 1.0
            for _ in 0..<20 {
                let mid = (lo + hi) / 2
                if coordinate(curve.x1, curve.x2, mid) < t { lo = mid } else { hi = mid }
            }
            return coordinate(curve.y1, curve.y2, (lo + hi) / 2)
        case let .spring(spring):
            let physics = spring.resolvedPhysics
            let w = sqrt(physics.stiffness / physics.mass)
            let z = physics.damping / (2 * physics.mass * w)
            let x: Double
            switch spring {
            case .time: x = t * 2 * .pi
            case .physics: x = t * timelineDuration * w
            }
            if abs(z - 1) < 0.0001 { return 1 - exp(-x) * (1 + x) }
            let d = sqrt(abs(1 - z * z))
            if z < 1 { return 1 - exp(-z * x) * (cos(d * x) + z / d * sin(d * x)) }
            return 1 - ((z + d) * exp((-z + d) * x) - (z - d) * exp((-z - d) * x)) / (2 * d)
        }
    }
}

@MainActor public final class DialTimelineState: ObservableObject {
    public let panel: DialPanelState<[String: DialClip]>
    public var clips: [String: DialClip] {
        get { panel.values }
        set { panel.values = newValue }
    }
    @Published public private(set) var time = 0.0
    @Published public private(set) var isPlaying = false
    @Published public var loopFrom: Double?
    @Published public var minimumDuration: Double
    private var wrapped = 0.0
    private var task: Task<Void, Never>?
    private var subscription: AnyCancellable?

    #if DEBUG
        public convenience init(
            name: String, clips: [String: DialClip], duration: Double = 0, loopFrom: Double? = nil,
            autoplay: Bool = true, persistKey: String? = nil, sourceFile: String = #filePath, sourceLine: Int = #line
        ) {
            self.init(name, clips, duration, loopFrom, autoplay, persistKey, .init(file: sourceFile, line: sourceLine))
        }
    #else
        public convenience init(
            name: String, clips: [String: DialClip], duration: Double = 0, loopFrom: Double? = nil,
            autoplay: Bool = true, persistKey: String? = nil, sourceFile: String = #fileID, sourceLine: Int = #line
        ) {
            self.init(name, clips, duration, loopFrom, autoplay, persistKey, .init(file: sourceFile, line: sourceLine))
        }
    #endif

    private init(
        _ name: String, _ clips: [String: DialClip], _ duration: Double, _ loopFrom: Double?,
        _ autoplay: Bool, _ persistKey: String?, _ site: DialSourceSite
    ) {
        panel = DialPanelState(
            name: name, initial: clips, controls: [], versionStorage: persistKey.map { .init($0) },
            register: false, sourceSite: site)
        minimumDuration = duration
        self.loopFrom = loopFrom
        subscription = panel.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        if autoplay { play() }
    }

    deinit { task?.cancel() }

    public var duration: Double { max(0.01, minimumDuration, clips.values.map { $0.at + $0.length }.max() ?? 0) }
    public subscript(_ key: String) -> DialClipSample? {
        clips[key]?.sample(at: time, wrapped: wrapped, ended: time >= duration)
    }

    public func seek(_ seconds: Double) {
        wrapped = 0
        time = min(duration, max(0, seconds))
    }

    public func replay() { seek(0); play() }
    public func pause() { task?.cancel(); task = nil; isPlaying = false }

    public func play() {
        guard !isPlaying else { return }
        if time >= duration { seek(0) }
        isPlaying = true
        task = Task { [weak self] in
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard let self else { return }
                self.advance(now - previous)
                previous = now
            }
        }
    }

    func advance(_ delta: Double) {
        let next = time + delta * DialPlayback.shared.speed
        let end = duration
        if next < end {
            time = next
        } else if let start = loopFrom, (0..<end).contains(start) {
            let window = end - start
            let overshoot = (next - end).truncatingRemainder(dividingBy: window)
            wrapped += next - start - overshoot
            time = start + overshoot
        } else {
            time = end; pause()
        }
    }
}
