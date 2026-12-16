import Foundation

package struct DialResolvedControl: Identifiable {
    package let path: String
    package let label: String
    package let kind: DialResolvedControlKind

    package init(path: String, label: String, kind: DialResolvedControlKind) {
        self.path = path
        self.label = label
        self.kind = kind
    }

    package var id: String {
        switch kind {
        case let .group(group):
            return "\(path)|group|\(group.collapsed)"
        default:
            return path
        }
    }
}

package indirect enum DialResolvedControlKind {
    case range(DialAxis, DialBinding<[Double]>)
    case angle(Double, DialBinding<Double>)
    case vector([DialAxis], Bool?, DialBinding<[Double]>)
    case anchor(DialBinding<String>)
    case integer(DialAxis, seed: Bool, DialBinding<Int>)
    case progress(duration: Double, loop: Bool, DialBinding<Double>)
    case pad(DialAxis, DialAxis, CGPoint, DialBinding<CGPoint>)
    case path(CGSize, DialBinding<String>)
    case image([DialOption], DialBinding<String>)
    case monitor(DialMonitor)
    case slider(DialResolvedSlider)
    case toggle(DialResolvedToggle)
    case text(DialResolvedText)
    case color(DialResolvedColor)
    case select(DialResolvedSelect)
    case spring(DialResolvedSpring)
    case transition(DialResolvedTransition)
    case group(DialResolvedGroup)
    case action(DialResolvedAction)
}

package struct DialResolvedSlider {
    package let range: ClosedRange<Double>
    package let step: Double
    package let unit: String?
    package let original: Double?
    package let get: () -> Double
    package let set: (Double) -> Void

    package init(
        range: ClosedRange<Double>, step: Double, unit: String?, original: Double? = nil, get: @escaping () -> Double,
        set: @escaping (Double) -> Void
    ) {
        self.range = range
        self.step = step
        self.unit = unit
        self.original = original
        self.get = get
        self.set = set
    }
}

package struct DialResolvedToggle {
    package let get: () -> Bool
    package let set: (Bool) -> Void

    package init(get: @escaping () -> Bool, set: @escaping (Bool) -> Void) {
        self.get = get
        self.set = set
    }
}

package struct DialResolvedText {
    package let placeholder: String?
    package let get: () -> String
    package let set: (String) -> Void

    package init(placeholder: String?, get: @escaping () -> String, set: @escaping (String) -> Void) {
        self.placeholder = placeholder
        self.get = get
        self.set = set
    }
}

package struct DialResolvedColor {
    package var allowGradient = true
    package let get: () -> String
    package let set: (String) -> Void

    package init(get: @escaping () -> String, set: @escaping (String) -> Void) {
        self.get = get
        self.set = set
    }
}

package struct DialResolvedSelect {
    package let options: [DialOption]
    package let get: () -> String
    package let set: (String) -> Void

    package init(options: [DialOption], get: @escaping () -> String, set: @escaping (String) -> Void) {
        self.options = options
        self.get = get
        self.set = set
    }
}

package struct DialResolvedSpring {
    package let get: () -> DialSpring
    package let set: (DialSpring) -> Void

    package init(get: @escaping () -> DialSpring, set: @escaping (DialSpring) -> Void) {
        self.get = get
        self.set = set
    }
}

package struct DialResolvedTransition {
    package let get: () -> DialTransition
    package let set: (DialTransition) -> Void

    package init(get: @escaping () -> DialTransition, set: @escaping (DialTransition) -> Void) {
        self.get = get
        self.set = set
    }
}

package struct DialResolvedGroup {
    package let collapsed: Bool
    package let children: [DialResolvedControl]

    package init(collapsed: Bool, children: [DialResolvedControl]) {
        self.collapsed = collapsed
        self.children = children
    }
}

package struct DialResolvedAction {
    package let trigger: () -> Void

    package init(trigger: @escaping () -> Void) {
        self.trigger = trigger
    }
}

package struct DialBinding<Value> {
    package let get: () -> Value
    package let set: (Value) -> Void
}

// Keep the key path and validation together. The UI, controller, reconfiguration
// and batch tools all use the same typed field.
struct DialField<Model> {
    let path: String
    let label: String
    let matches: (Model) -> (Model) -> Bool
    let normalize: (inout Model, Model, Model?) -> Void
    let assign: (inout Model, Any, Model) -> Bool
    let reset: (inout Model, Model, Set<String>) -> Void
    let randomize: ((inout Model, Model) -> Void)?
    let resolve:
        (@escaping () -> Model, @escaping (@escaping (inout Model) -> Bool) -> Void, Model) -> DialResolvedControlKind
}

indirect enum DialControlNode<Model> {
    case field(DialField<Model>)
    case group(String, String, Bool, [DialControlNode<Model>])
    case action(String, String)
    case monitor(String, String, DialMonitor)

    func fields(prefix: String = "") -> [(String, DialField<Model>)] {
        switch self {
        case let .field(field): return [(dialResolvedPath(prefix: prefix, path: field.path), field)]
        case let .group(path, _, _, children):
            return children.flatMap { $0.fields(prefix: dialResolvedPath(prefix: prefix, path: path)) }
        default: return []
        }
    }

    func valueMatcher(for model: Model) -> (Model) -> Bool {
        let tests = fields().map { $0.1.matches(model) }
        return { current in tests.allSatisfy { $0(current) } }
    }

    func normalize(current: inout Model, fallback: Model, previous: Model? = nil) {
        for (_, field) in fields() { field.normalize(&current, fallback, previous) }
    }

    func resolve(state: DialPanelState<Model>, prefix: String = "") -> DialResolvedControl
    where Model: Codable & Equatable {
        func full(_ path: String) -> String { dialResolvedPath(prefix: prefix, path: path) }
        switch self {
        case let .field(field):
            let path = full(field.path)
            let kind = field.resolve(
                { state.values },
                { edit in
                    state.edit(path: path, edit)
                }, state.controlDefaults)
            return .init(path: path, label: field.label, kind: kind)
        case let .group(path, label, collapsed, children):
            let items = children.map { $0.resolve(state: state, prefix: full(path)) }
            return .init(path: full(path), label: label, kind: .group(.init(collapsed: collapsed, children: items)))
        case let .action(path, label):
            return .init(path: full(path), label: label, kind: .action(.init { state.triggerAction(path: full(path)) }))
        case let .monitor(path, label, spec):
            return .init(path: full(path), label: label, kind: .monitor(spec))
        }
    }
}

public struct DialControl<Model> {
    let node: DialControlNode<Model>

    static func field<Value: Equatable>(
        _ path: String, _ key: WritableKeyPath<Model, Value>, _ label: String?,
        normalize: @escaping (Value, Value) -> Value? = { value, _ in value },
        random: ((Value, Value) -> Value)? = nil,
        resolve: @escaping (DialBinding<Value>, Value) -> DialResolvedControlKind
    ) -> Self {
        func write(_ model: inout Model, _ value: Value, _ fallback: Value) -> Bool {
            guard let valid = normalize(value, fallback), valid != model[keyPath: key] else { return false }
            model[keyPath: key] = valid
            return true
        }
        return Self(
            node: .field(
                DialField(
                    path: path, label: label ?? dialFormattedLabel(path),
                    matches: { model in
                        let captured = model[keyPath: key]
                        return { $0[keyPath: key] == captured }
                    },
                    normalize: { model, fallback, previous in
                        let current = model[keyPath: key], initial = fallback[keyPath: key]
                        let candidate = previous.map { $0[keyPath: key] == current } == true ? initial : current
                        model[keyPath: key] = normalize(candidate, initial) ?? initial
                    },
                    assign: { model, raw, defaults in
                        let value: Value?
                        if let int = raw as? Int, Value.self == Double.self {
                            value = Double(int) as? Value
                        } else if let numbers = raw as? [Int], Value.self == [Double].self {
                            value = numbers.map(Double.init) as? Value
                        } else {
                            value = raw as? Value
                        }
                        guard let value else { return false }
                        return write(&model, value, defaults[keyPath: key])
                    },
                    reset: { model, defaults, locks in
                        guard !locks.isEmpty else {
                            model[keyPath: key] = defaults[keyPath: key]
                            return
                        }
                        let current = model[keyPath: key], initial = defaults[keyPath: key]
                        if let old = current as? DialTransition, let fresh = initial as? DialTransition,
                            let result = old.resetting(to: fresh, locks: locks) as? Value
                        {
                            model[keyPath: key] = result
                        }
                        if let old = current as? DialSpring, let fresh = initial as? DialSpring,
                            case let .spring(result) = DialTransition.spring(old).resetting(
                                to: .spring(fresh), locks: locks),
                            let value = result as? Value
                        {
                            model[keyPath: key] = value
                        }
                    },
                    randomize: random.map { generate in
                        { model, defaults in
                            let initial = defaults[keyPath: key]
                            let value = generate(model[keyPath: key], initial)
                            _ = write(&model, value, initial)
                        }
                    },
                    resolve: { read, edit, defaults in
                        let initial = defaults[keyPath: key]
                        return resolve(
                            .init(
                                get: { read()[keyPath: key] },
                                set: { value in
                                    edit { write(&$0, value, initial) }
                                }), initial)
                    }
                )))
    }

    /// Infer bounds from the declared value, keeping them stable as it changes.
    public static func slider<Value: DialNumericValue>(
        _ path: String, keyPath: WritableKeyPath<Model, Value>, label: String? = nil, unit: String? = nil
    ) -> Self {
        func axis(_ initial: Value) -> DialAxis {
            let value = initial.dialDoubleValue
            if !value.isFinite || !(value * 3).isFinite { return DialAxis(0...1) }
            if value < 0 { return DialAxis((3 * value)...(-3 * value), step: 1) }
            let step = value <= 1 ? 0.01 : value <= 10 ? 0.1 : value <= 100 ? 1.0 : 10.0
            return DialAxis(0...(value <= 1 ? 1 : value * 3), step: Value.self == Int.self ? max(1, step) : step)
        }
        return field(
            path, keyPath, label,
            normalize: { value, initial in
                guard value.dialDoubleValue.isFinite else { return nil }
                if value == initial { return value }
                return Value(dialDoubleValue: axis(initial).snap(value.dialDoubleValue))
            }, random: { _, initial in Value(dialDoubleValue: axis(initial).sample()) }
        ) { binding, initial in
            let limits = axis(initial)
            return .slider(
                .init(
                    range: limits.range, step: limits.step, unit: unit, original: initial.dialDoubleValue,
                    get: { binding.get().dialDoubleValue },
                    set: { if $0.isFinite { binding.set(Value(dialDoubleValue: limits.snap($0))) } }))
        }
    }

    public static func slider<Value: DialNumericValue>(
        _ path: String, keyPath: WritableKeyPath<Model, Value>, label: String? = nil,
        range: ClosedRange<Value>, step: Value? = nil, unit: String? = nil
    ) -> Self {
        let limits = range.lowerBound.dialDoubleValue...range.upperBound.dialDoubleValue
        let axis = DialAxis(limits, step: step?.dialDoubleValue ?? dialInferredStep(for: limits), unit: unit)
        return field(
            path, keyPath, label,
            normalize: { value, _ in
                guard value.dialDoubleValue.isFinite else { return nil }
                return Value(dialDoubleValue: axis.snap(value.dialDoubleValue))
            }, random: { _, _ in Value(dialDoubleValue: axis.sample()) }
        ) { binding, initial in
            .slider(
                .init(
                    range: limits, step: axis.step, unit: unit, original: initial.dialDoubleValue,
                    get: { binding.get().dialDoubleValue },
                    set: { if $0.isFinite { binding.set(Value(dialDoubleValue: axis.snap($0))) } }))
        }
    }

    public static func toggle(_ path: String, keyPath: WritableKeyPath<Model, Bool>, label: String? = nil) -> Self {
        field(path, keyPath, label, random: { _, _ in Bool.random() }) { value, _ in
            .toggle(.init(get: value.get, set: value.set))
        }
    }

    public static func text(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        placeholder: String? = nil
    ) -> Self {
        field(path, keyPath, label) { value, _ in .text(.init(placeholder: placeholder, get: value.get, set: value.set)) }
    }

    public static func color(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        allowGradient: Bool = true
    ) -> Self {
        field(
            path, keyPath, label,
            normalize: { value, _ in
                guard let fill = DialFill(value), allowGradient || fill.mode == .solid else { return nil }
                return value
            },
            random: { current, _ in
                DialFill(current)?.randomized() ?? "#7AD8EC"
            }
        ) { value, _ in
            var color = DialResolvedColor(get: value.get, set: value.set)
            color.allowGradient = allowGradient
            return .color(color)
        }
    }

    public static func select(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        options: [DialOption]
    ) -> Self {
        field(
            path, keyPath, label,
            normalize: { value, _ in
                options.contains { $0.value == value } ? value : nil
            }, random: { current, _ in options.randomElement()?.value ?? current }
        ) { value, _ in
            .select(.init(options: options, get: value.get, set: value.set))
        }
    }

    public static func select(
        _ path: String, keyPath: WritableKeyPath<Model, String>, label: String? = nil,
        options: [String]
    ) -> Self {
        select(path, keyPath: keyPath, label: label, options: options.map { DialOption($0) })
    }

    public static func spring(_ path: String, keyPath: WritableKeyPath<Model, DialSpring>, label: String? = nil) -> Self {
        field(path, keyPath, label) { value, _ in .spring(.init(get: value.get, set: value.set)) }
    }

    public static func transition(_ path: String, keyPath: WritableKeyPath<Model, DialTransition>, label: String? = nil)
        -> Self
    {
        field(path, keyPath, label) { value, _ in .transition(.init(get: value.get, set: value.set)) }
    }

    public static func group(_ path: String, label: String? = nil, collapsed: Bool = false, children: [Self]) -> Self {
        Self(node: .group(path, label ?? dialFormattedLabel(path), collapsed, children.map(\.node)))
    }

    public static func action(_ path: String, label: String? = nil) -> Self {
        Self(node: .action(path, label ?? dialFormattedLabel(path)))
    }
}
