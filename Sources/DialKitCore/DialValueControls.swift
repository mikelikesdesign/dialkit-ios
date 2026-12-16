import Foundation

public struct DialAxis: Equatable {
    public let range: ClosedRange<Double>
    public let step: Double
    public let unit: String?
    public let label: String?

    public init(_ range: ClosedRange<Double> = -1...1, step: Double? = nil, unit: String? = nil, label: String? = nil) {
        self.range = range
        let increment = step ?? (range.upperBound - range.lowerBound) / 200
        self.step = increment.isFinite && increment > 0 ? increment : 0.01
        self.unit = unit
        self.label = label
    }

    package func snap(_ value: Double) -> Double {
        dialRound(value, step: step, within: range)
    }

    func sample() -> Double { snap(.random(in: range)) }
}

public enum DialAnchors {
    public static let positions = [
        "top left", "top", "top right", "left", "center", "right", "bottom left", "bottom", "bottom right",
    ]
}

package struct DialMonitor {
    package let read: () -> Double
    package let range: ClosedRange<Double>?
    package let interval: Int
    package let decimals: Int
    package let unit: String
}

package func dialLinkedVector(_ start: [Double], index: Int, value: Double, linked: Bool) -> [Double] {
    guard start.indices.contains(index) else { return start }
    let old = start[index]
    return start.enumerated().map { i, coordinate in
        if i == index { return value }
        guard linked else { return coordinate }
        return old == 0 ? coordinate + value : coordinate * value / old
    }
}

public extension DialControl {
    static func range(
        _ path: String, keyPath: WritableKeyPath<Model, [Double]>, label: String? = nil,
        range: ClosedRange<Double> = 0...100, step: Double? = nil, unit: String? = nil
    ) -> Self {
        let increment = step ?? (range.upperBound - range.lowerBound <= 1 ? 0.01 : 1)
        let axis = DialAxis(range, step: increment, unit: unit)
        return field(
            path, keyPath, label,
            normalize: { values, _ in
                guard values.count == 2, values.allSatisfy(\.isFinite) else { return nil }
                return values.map(axis.snap).sorted()
            }, random: { _, _ in [axis.sample(), axis.sample()] }
        ) { value, _ in .range(axis, value) }
    }

    static func angle(_ path: String, keyPath: WritableKeyPath<Model, Double>, label: String? = nil, step: Double = 1)
        -> Self
    {
        let axis = DialAxis(0...360, step: step)
        return field(
            path, keyPath, label,
            normalize: { value, _ in
                guard value.isFinite else { return nil }
                let wrapped = value.truncatingRemainder(dividingBy: 360)
                return axis.snap(wrapped < 0 ? wrapped + 360 : wrapped).truncatingRemainder(dividingBy: 360)
            }, random: { _, _ in axis.sample() }
        ) { value, _ in .angle(axis.step, value) }
    }

    static func vector(
        _ path: String, keyPath: WritableKeyPath<Model, [Double]>, label: String? = nil,
        axes: [DialAxis] = [], linked: Bool? = nil
    ) -> Self {
        let unbounded = DialAxis(-1_000_000...1_000_000, step: 0.01)
        func axis(_ i: Int) -> DialAxis { axes.indices.contains(i) ? axes[i] : unbounded }
        return field(
            path, keyPath, label,
            normalize: { values, initial in
                guard (2...4).contains(values.count), values.count == initial.count, values.allSatisfy(\.isFinite) else {
                    return nil
                }
                return values.indices.map { axis($0).snap(values[$0]) }
            },
            random: { _, initial in
                let ratio = Double.random(in: 0.78...1.16)
                return initial.indices.map { i in
                    let value = initial[i]
                    if linked == true, value != 0 { return value * ratio }
                    if axes.indices.contains(i) { return axes[i].sample() }
                    return value + .random(in: -1...1) * max(1, abs(value))
                }
            }
        ) { value, initial in .vector(initial.indices.map(axis), linked, value) }
    }

    static func vector(
        _ path: String, keyPath: WritableKeyPath<Model, [Double]>, label: String? = nil,
        range: ClosedRange<Double>, step: Double = 0.01, unit: String? = nil, linked: Bool? = nil
    ) -> Self {
        vector(
            path, keyPath: keyPath, label: label, axes: Array(repeating: DialAxis(range, step: step, unit: unit), count: 4),
            linked: linked)
    }

    static func anchor(_ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil) -> Self {
        field(
            path, keyPath, label, normalize: { value, _ in DialAnchors.positions.contains(value) ? value : nil },
            random: { current, _ in DialAnchors.positions.randomElement() ?? current }
        ) { value, _ in .anchor(value) }
    }

    static func pad(
        _ path: String, keyPath: WritableKeyPath<Model, CGPoint>, label: String? = nil,
        x: DialAxis = .init(), y: DialAxis = .init()
    ) -> Self {
        field(
            path, keyPath, label,
            normalize: { point, _ in
                guard point.x.isFinite, point.y.isFinite else { return nil }
                return CGPoint(x: x.snap(point.x), y: y.snap(point.y))
            }, random: { _, _ in CGPoint(x: x.sample(), y: y.sample()) }
        ) { value, initial in .pad(x, y, initial, value) }
    }

    static func stepper(
        _ path: String, keyPath: WritableKeyPath<Model, Int>, label: String? = nil,
        range: ClosedRange<Int> = 0...10, step: Int = 1, unit: String? = nil
    ) -> Self {
        integer(path, keyPath, label, range, step, unit, seed: false)
    }

    static func seed(
        _ path: String, keyPath: WritableKeyPath<Model, Int>, label: String? = nil,
        range: ClosedRange<Int> = 0...999999
    ) -> Self {
        integer(path, keyPath, label, range, 1, nil, seed: true)
    }

    private static func integer(
        _ path: String, _ key: WritableKeyPath<Model, Int>, _ label: String?,
        _ range: ClosedRange<Int>, _ step: Int, _ unit: String?, seed: Bool
    ) -> Self {
        let axis = DialAxis(Double(range.lowerBound)...Double(range.upperBound), step: Double(max(1, step)), unit: unit)
        return field(
            path, key, label, normalize: { value, _ in Int(exactly: axis.snap(Double(value))) },
            random: { _, _ in Int.random(in: range) }
        ) { value, _ in .integer(axis, seed: seed, value) }
    }

    static func progress(
        _ path: String, keyPath: WritableKeyPath<Model, Double>, label: String? = nil,
        duration: Double = 1, loop: Bool = false
    ) -> Self {
        field(
            path, keyPath, label,
            normalize: { value, _ in
                value.isFinite ? dialRound(value, step: 0.001, within: 0...1) : nil
            }
        ) { value, _ in .progress(duration: duration.isFinite && duration > 0 ? duration : 1, loop: loop, value) }
    }

    /// Samples are local to the visible graph. The interval is in milliseconds.
    static func monitor(
        _ path: String, label: String? = nil, range: ClosedRange<Double>? = nil,
        interval: Int = 50, decimals: Int = 2, unit: String = "", read: @escaping () -> Double
    ) -> Self {
        Self(
            node: .monitor(
                path, label ?? dialFormattedLabel(path),
                .init(
                    read: read, range: range, interval: max(16, interval),
                    decimals: min(12, max(0, decimals)), unit: unit)))
    }

    static func image(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        options: [DialOption] = []
    ) -> Self {
        field(path, keyPath, label) { value, _ in .image(options, value) }
    }

    static func image(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        options: [String]
    ) -> Self {
        image(path, keyPath: keyPath, label: label, options: options.map { DialOption($0) })
    }

    static func path(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        width: Double = 270, height: Double = 134
    ) -> Self {
        let size = CGSize(
            width: width.isFinite && width > 0 ? width : 270, height: height.isFinite && height > 0 ? height : 134)
        return field(
            path, keyPath, label,
            normalize: { value, initial in
                if value.isEmpty && initial.isEmpty { return DialPath.standard(size: size).svg }
                return DialPath(value) == nil ? nil : value
            }
        ) { value, _ in .path(size, value) }
    }
}
