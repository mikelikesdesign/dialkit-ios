import CoreGraphics
import Foundation

/// One absolute move followed by cubic Bézier segments, in the editor's view box.
public struct DialPath: Equatable {
    // Indices divisible by three are anchors. The two points in between are tangents.
    public package(set) var points: [CGPoint]

    public init?(_ svg: String) {
        let scanner = Scanner(string: svg)
        scanner.locale = Locale(identifier: "en_US_POSIX")
        func pair(comma: Bool = true) -> CGPoint? {
            if comma { _ = scanner.scanString(",") }
            guard let x = scanner.scanDouble(), x.isFinite else { return nil }
            _ = scanner.scanString(",")
            guard let y = scanner.scanDouble(), y.isFinite else { return nil }
            return CGPoint(x: x, y: y)
        }
        scanner.caseSensitive = true
        guard scanner.scanString("M") != nil, let start = pair(comma: false) else { return nil }
        points = [start]
        while !scanner.isAtEnd {
            let explicit = scanner.scanString("C") != nil
            guard explicit || points.count > 1, let a = pair(comma: !explicit), let b = pair(), let end = pair() else {
                return nil
            }
            points += [a, b, end]
        }
        guard points.count > 1 else { return nil }
    }

    private init(points: [CGPoint]) { self.points = points }

    public static func standard(size: CGSize = CGSize(width: 270, height: 134)) -> Self {
        func point(_ x: Double, _ y: Double) -> CGPoint { .init(x: x * size.width, y: y * size.height) }
        return Self(points: [point(0.06, 0.78), point(0.41, 0.78), point(0.59, 0.22), point(0.94, 0.22)])
    }

    public var svg: String {
        points.enumerated().map { i, p in
            let command = i == 0 ? "M " : i % 3 == 1 ? "C " : ""
            return command + String(format: "%.3f %.3f", p.x, p.y)
        }.joined(separator: " ")
    }

    public func point(at progress: Double) -> CGPoint {
        let count = points.count / 3
        let scaled = (progress.isFinite ? min(1, max(0, progress)) : 0) * Double(count)
        let segment = min(count - 1, Int(scaled))
        return split(segment * 3, scaled - Double(segment))[2]
    }

    private func split(_ i: Int, _ t: Double) -> [CGPoint] {
        func mix(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
            CGPoint(x: (1 - t) * p.x + t * q.x, y: (1 - t) * p.y + t * q.y)
        }
        let a = mix(points[i], points[i + 1]), b = mix(points[i + 1], points[i + 2]), c = mix(points[i + 2], points[i + 3])
        let d = mix(a, b), e = mix(b, c)
        return [a, d, mix(d, e), e, c]
    }

    package mutating func insert(at progress: Double) {
        let scaled = min(0.999999, max(0, progress)) * Double(points.count / 3)
        let i = Int(scaled) * 3
        points.replaceSubrange(i + 1...i + 2, with: split(i, scaled - floor(scaled)))
    }

    package mutating func remove(_ i: Int) {
        guard points.count > 4, points.indices.contains(i), i % 3 == 0 else { return }
        let start = min(max(0, i - 1), points.count - 3)
        points.removeSubrange(start...start + 2)
    }

    package mutating func move(_ i: Int, to point: CGPoint, linked: Bool) {
        guard points.indices.contains(i) else { return }
        let old = points[i]
        points[i] = point
        if i % 3 == 0 {
            for j in [i - 1, i + 1] where points.indices.contains(j) {
                points[j].x += point.x - old.x
                points[j].y += point.y - old.y
            }
        } else if linked {
            let anchor = i % 3 == 1 ? i - 1 : i + 1
            let other = 2 * anchor - i
            guard points.indices.contains(other) else { return }
            let p = points[anchor], q = points[other]
            let length = hypot(p.x - q.x, p.y - q.y) / max(0.001, hypot(p.x - point.x, p.y - point.y))
            points[other] = CGPoint(x: p.x + (p.x - point.x) * length, y: p.y + (p.y - point.y) * length)
        }
    }

    // Interpolate a decimated stroke using Catmull-Rom tangents.
    package static func stroke(_ samples: [CGPoint]) -> Self? {
        guard let first = samples.first, samples.count >= 2 else { return nil }
        var result = [first]
        for i in 1..<samples.count {
            let a = samples[max(i - 2, 0)], b = samples[i - 1], c = samples[i], d = samples[min(i + 1, samples.count - 1)]
            result.append(.init(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6))
            result.append(.init(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
            result.append(c)
        }
        return Self(points: result)
    }
}
