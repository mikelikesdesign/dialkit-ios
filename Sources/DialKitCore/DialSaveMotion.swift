import Foundation

// The Save changes button's motion, ported from DialKit web (2.3.0):
// - the icon (save-icon.ts and ".dialkit-save-icon" in theme.css): a page whose
//   arrow opens into two lines of code while saving, then folds into a check;
// - the label morph (morph-text.ts): letters two labels share stay put, the
//   rest fade, and the width eases.
// Everything here is plain math on time, so it can be tested; the SwiftUI views
// in DialSaveAnimation.swift draw it.

// MARK: - Easing

/// CSS cubic-bezier(x1, y1, x2, y2).
public struct DialCubicBezier: Sendable {
    public let x1: Double, y1: Double, x2: Double, y2: Double

    public init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }

    private func sample(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }

    private func slope(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
    }

    public func callAsFunction(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // Solve x(t) = x: Newton, then bisection if it stalls.
        var t = x
        for _ in 0..<8 {
            let error = sample(x1, x2, t) - x
            if abs(error) < 1e-7 { return sample(y1, y2, t) }
            let d = slope(x1, x2, t)
            if abs(d) < 1e-6 { break }
            t -= error / d
        }
        var lo = 0.0, hi = 1.0
        t = x
        for _ in 0..<40 {
            let value = sample(x1, x2, t)
            if abs(value - x) < 1e-7 { break }
            if value < x { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return sample(y1, y2, t)
    }
}

/// A CSS easing: cubic-bezier, linear(...) with evenly spaced stops, or linear.
public enum DialEasing: Sendable {
    case bezier(DialCubicBezier)
    case stops([Double])
    case linear

    public func callAsFunction(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        switch self {
        case let .bezier(curve):
            return curve(x)
        case let .stops(values):
            guard values.count > 1 else { return x }
            let position = x * Double(values.count - 1)
            let i = min(Int(position), values.count - 2)
            let f = position - Double(i)
            return values[i] + (values[i + 1] - values[i]) * f
        case .linear:
            return x
        }
    }

    /// cubic-bezier(0.2, 0, 0, 1): the library's standard ease-out.
    public static let standard = DialEasing.bezier(.init(0.2, 0, 0, 1))
    /// cubic-bezier(0.5, 0, 1, 0.7): accelerating out.
    public static let accelerate = DialEasing.bezier(.init(0.5, 0, 1, 0.7))
    /// The arms' spring, sampled into linear() (5% overshoot).
    public static let armSpring = DialEasing.stops([
        0, 0.064, 0.211, 0.389, 0.563, 0.715, 0.836, 0.925, 0.985, 1.022, 1.04, 1.046,
        1.044, 1.038, 1.03, 1.021, 1.014, 1.008, 1.004, 1.001, 0.999, 0.998, 0.998, 0.998, 1,
    ])
    /// Torph's default, used by the label morph: cubic-bezier(0.19, 1, 0.22, 1).
    public static let morph = DialEasing.bezier(.init(0.19, 1, 0.22, 1))
}

/// A CSS @keyframes track for one number. Each frame's easing runs to the next
/// frame; `hold` is step-end (keep the value, jump at the next frame).
struct DialKeyframes {
    enum Ease { case curve(DialEasing), hold }
    let frames: [(at: Double, value: Double, ease: Ease)]

    func value(at progress: Double) -> Double {
        guard let first = frames.first else { return 0 }
        if progress <= first.at { return first.value }
        for i in 0..<(frames.count - 1) {
            let a = frames[i], b = frames[i + 1]
            guard progress < b.at else { continue }
            switch a.ease {
            case .hold:
                return a.value
            case let .curve(easing):
                let f = b.at > a.at ? (progress - a.at) / (b.at - a.at) : 1
                return a.value + (b.value - a.value) * easing(f)
            }
        }
        return frames[frames.count - 1].value
    }
}

// MARK: - The icon

public enum DialSaveIconState: Sendable, Equatable {
    case idle, saving, saved
}

/// Every value the icon's CSS moves, in viewBox units (24) and degrees.
///
/// The strokes have pathLength 1 and dasharray "1 2": `offset` is
/// stroke-dashoffset, 0 drawn, 1.01 retracted into the path's start, -1.01 into its end.
/// The arms turn about the check's vertex (11, 17): point → vertex + t + R(angle)(point − vertex).
public struct DialSaveIconPose: Sendable, Equatable {
    public var markX: Double
    public var stemOffset: Double
    public var stemOpacity: Double
    public var longX: Double, longY: Double, longAngle: Double, longOffset: Double
    public var shortX: Double, shortY: Double, shortAngle: Double, shortOffset: Double
    public var dipY: Double
    public var popScale: Double

    /// Where each state comes to rest.
    public static func rest(_ state: DialSaveIconState) -> DialSaveIconPose {
        switch state {
        case .idle:
            // The arrow: the mark 1px to the right, the long arm shorter and a touch steeper.
            return .init(markX: 1, stemOffset: 0, stemOpacity: 1,
                         longX: 0, longY: 0, longAngle: 3.37, longOffset: 0.413,
                         shortX: 0, shortY: 0, shortAngle: 0, shortOffset: 0,
                         dipY: 0, popScale: 1)
        case .saving:
            // Two lines of code: top 9,13 → 15,13, bottom 9,16.5 → 12.5,16.5.
            return .init(markX: 0, stemOffset: 1.01, stemOpacity: 0,
                         longX: -2, longY: -4, longAngle: 48.37, longOffset: 0,
                         shortX: 1.54, shortY: -0.5, shortAngle: -45, shortOffset: 0,
                         dipY: 0, popScale: 1)
        case .saved:
            // The check, as drawn.
            return .init(markX: 0, stemOffset: 1.01, stemOpacity: 0,
                         longX: 0, longY: 0, longAngle: 0, longOffset: 0,
                         shortX: 0, shortY: 0, shortAngle: 0, shortOffset: 0,
                         dipY: 0, popScale: 1)
        }
    }

    /// The trim a stroke-dashoffset leaves visible, as (from, to) along the path.
    public static func trim(offset: Double) -> (from: Double, to: Double) {
        let from = min(max(-offset, 0), 1)
        let to = min(max(1 - offset, 0), 1)
        return to > from ? (from, to) : (0, 0)
    }
}

/// The icon moving into `state`, from `from` (the pose it had when the state
/// changed, mid-loop or mid-transition: web pins that pose so nothing resets).
public struct DialSaveIconMotion: Sendable {
    public let state: DialSaveIconState
    public let from: DialSaveIconPose
    public let reduceMotion: Bool

    public init(state: DialSaveIconState, from: DialSaveIconPose, reduceMotion: Bool = false) {
        self.state = state
        self.from = from
        self.reduceMotion = reduceMotion
    }

    /// A motion that starts at rest in `state`.
    public static func resting(_ state: DialSaveIconState) -> DialSaveIconMotion {
        .init(state: state, from: .rest(state))
    }

    /// After this long the pose stops changing, except while saving, which loops.
    public static let settleTime: TimeInterval = 0.8

    // theme.css timeline: saving 0/90/640ms, loop 1300ms; saved 0/40/160ms.
    static let armsDelay = 0.09
    static let loopStart = 0.64
    static let loopLength = 1.3

    static let dip = DialKeyframes(frames: [
        (0, 0, .curve(.accelerate)), (0.32, 1.5, .curve(.standard)), (1, 0, .hold),
    ])
    static let lineTop = DialKeyframes(frames: [
        (0, 0, .curve(.accelerate)), (0.16, -1.01, .hold), (0.26, 1.01, .curve(.standard)), (0.54, 0, .hold), (1, 0, .hold),
    ])
    // The bottom line's path runs right to left, so its signs are flipped.
    static let lineBottom = DialKeyframes(frames: [
        (0, 0, .hold), (0.06, 0, .curve(.accelerate)), (0.22, 1.01, .hold), (0.48, -1.01, .curve(.standard)), (0.76, 0, .hold), (1, 0, .hold),
    ])
    static let pop = DialKeyframes(frames: [
        (0, 1, .curve(.standard)), (0.38, 1.09, .curve(.bezier(.init(0.4, 0, 0.2, 1)))), (1, 1, .hold),
    ])

    private func transition(_ a: Double, _ b: Double, _ t: Double,
                            duration: Double, delay: Double = 0, ease: DialEasing) -> Double {
        if a == b || t >= delay + duration { return b }
        if t <= delay { return a }
        return a + (b - a) * ease((t - delay) / duration)
    }

    /// The pose `t` seconds after the change.
    public func pose(at t: TimeInterval) -> DialSaveIconPose {
        let to = DialSaveIconPose.rest(state)
        // prefers-reduced-motion: no animations, transitions done at once.
        if reduceMotion { return to }
        var p = to

        p.markX = transition(from.markX, to.markX, t, duration: 0.3, ease: .standard)

        // The stem draws back in (to idle) after the head closes, or sinks into the head.
        if state == .idle {
            p.stemOffset = transition(from.stemOffset, to.stemOffset, t, duration: 0.2, delay: 0.14, ease: .standard)
            p.stemOpacity = t < 0.14 ? from.stemOpacity : to.stemOpacity
        } else {
            p.stemOffset = transition(from.stemOffset, to.stemOffset, t, duration: 0.16, ease: .accelerate)
            p.stemOpacity = t < 0.16 ? from.stemOpacity : to.stemOpacity
        }

        let longDelay = state == .saving ? Self.armsDelay : 0
        let shortDelay = state == .saving ? Self.armsDelay : state == .saved ? 0.04 : 0
        func arm(_ a: Double, _ b: Double, _ delay: Double) -> Double {
            transition(a, b, t, duration: 0.46, delay: delay, ease: .armSpring)
        }
        func draw(_ a: Double, _ b: Double, _ delay: Double) -> Double {
            transition(a, b, t, duration: 0.3, delay: delay, ease: .standard)
        }
        p.longX = arm(from.longX, to.longX, longDelay)
        p.longY = arm(from.longY, to.longY, longDelay)
        p.longAngle = arm(from.longAngle, to.longAngle, longDelay)
        p.longOffset = draw(from.longOffset, to.longOffset, longDelay)
        p.shortX = arm(from.shortX, to.shortX, shortDelay)
        p.shortY = arm(from.shortY, to.shortY, shortDelay)
        p.shortAngle = arm(from.shortAngle, to.shortAngle, shortDelay)
        p.shortOffset = draw(from.shortOffset, to.shortOffset, shortDelay)

        switch state {
        case .saving:
            p.dipY = Self.dip.value(at: t / 0.42)
            if t >= Self.loopStart {
                let cycle = (t - Self.loopStart).truncatingRemainder(dividingBy: Self.loopLength) / Self.loopLength
                p.longOffset = Self.lineTop.value(at: cycle)
                p.shortOffset = Self.lineBottom.value(at: cycle)
            }
        case .saved:
            p.popScale = Self.pop.value(at: (t - 0.16) / 0.44)
        case .idle:
            break
        }
        return p
    }
}

// MARK: - The label morph

public enum DialMorph {
    /// morph-text.ts: 400ms; leaving letters fade over the first 100ms, arriving
    /// ones wait 100ms and fade in over 200ms.
    public static let duration: TimeInterval = 0.4
    public static let fadeOut: TimeInterval = 0.1
    public static let fadeInDelay: TimeInterval = 0.1
    public static let fadeIn: TimeInterval = 0.2

    private struct Word {
        var text: String
        var start: Int
        var chars: [String]
        var isSpace: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Runs of non-space characters; every space is a word of its own.
    private static func words(_ chars: [String]) -> [Word] {
        var out: [Word] = []
        for (i, char) in chars.enumerated() {
            let blank = char.trimmingCharacters(in: .whitespaces).isEmpty
            if !blank, var last = out.last, !last.isSpace {
                last.text += char
                last.chars.append(char)
                out[out.count - 1] = last
            } else {
                out.append(Word(text: char, start: i, chars: [char]))
            }
        }
        return out
    }

    /// Longest common subsequence, as (index in a, index in b) pairs.
    private static func lcs<T>(_ a: [T], _ b: [T], _ same: (T, T) -> Bool) -> [(Int, Int)] {
        if a.isEmpty || b.isEmpty { return [] }
        var len = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                len[i][j] = same(a[i], b[j]) ? len[i + 1][j + 1] + 1 : max(len[i + 1][j], len[i][j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0, j = 0
        while i < a.count && j < b.count {
            if same(a[i], b[j]) { pairs.append((i, j)); i += 1; j += 1 }
            else if len[i + 1][j] >= len[i][j + 1] { i += 1 }
            else { j += 1 }
        }
        return pairs
    }

    /// For each new character, the index of the old character it keeps, or -1.
    /// Words are lined up first, then letters inside each pair, so
    /// "Save changes" → "Saving…" keeps "Sav" and doesn't borrow the n and g of "changes".
    public static func match(_ prev: [String], _ next: [String]) -> [Int] {
        var keep = Array(repeating: -1, count: next.count)
        let a = words(prev), b = words(next)
        func pair(_ from: Word, _ to: Word, _ letters: [(Int, Int)]) {
            for (i, j) in letters { keep[to.start + j] = from.start + i }
        }
        // Words that didn't change at all.
        let exact = lcs(a, b) { $0.text == $1.text }
        for (i, j) in exact { pair(a[i], b[j], a[i].chars.indices.map { ($0, $0) }) }

        // Between those, each new word takes the most similar old word that is still free.
        let bounds = [(-1, -1)] + exact + [(a.count, b.count)]
        for g in 0..<(bounds.count - 1) {
            var free: [Int] = []
            var i = bounds[g].0 + 1
            while i < bounds[g + 1].0 { if !a[i].isSpace { free.append(i) }; i += 1 }
            var j = bounds[g].1 + 1
            while j < bounds[g + 1].1 {
                defer { j += 1 }
                if b[j].isSpace { continue }
                var best = -1
                var bestLetters: [(Int, Int)] = []
                var bestScore = 0.4
                for i in free {
                    let letters = lcs(a[i].chars, b[j].chars, ==)
                    let score = Double(letters.count) / Double(max(a[i].chars.count, b[j].chars.count))
                    if score > bestScore { best = i; bestLetters = letters; bestScore = score }
                }
                if best < 0 { continue }
                pair(a[best], b[j], bestLetters)
                free.removeAll { $0 == best }
            }
        }
        return keep
    }
}
