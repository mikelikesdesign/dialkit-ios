import DialKitCore
import SwiftUI

public extension DialFill {
    /// Render the CSS value in a SwiftUI frame or as a shape's fill.
    func style(in size: CGSize) -> AnyShapeStyle {
        let gradient = Gradient(
            stops: stops.map { .init(color: dialColor(from: $0.color) ?? .clear, location: $0.position) })
        let origin = UnitPoint(x: center.x, y: center.y)
        let w = max(1, size.width), h = max(1, size.height)
        switch mode {
        case .solid: return AnyShapeStyle(dialColor(from: stops[0].color) ?? .clear)
        case .linear:
            let radians = angle * .pi / 180
            let x = sin(radians), y = -cos(radians)
            let extent = (abs(x) * w + abs(y) * h) / 2
            return AnyShapeStyle(
                LinearGradient(
                    gradient: gradient,
                    startPoint: .init(x: 0.5 - x * extent / w, y: 0.5 - y * extent / h),
                    endPoint: .init(x: 0.5 + x * extent / w, y: 0.5 + y * extent / h)))
        case .radial:
            let x = max(center.x, 1 - center.x), y = max(center.y, 1 - center.y)
            if ellipse {
                return AnyShapeStyle(EllipticalGradient(gradient: gradient, center: origin, endRadiusFraction: hypot(x, y)))
            }
            return AnyShapeStyle(
                RadialGradient(gradient: gradient, center: origin, startRadius: 0, endRadius: hypot(w * x, h * y)))
        case .angular:
            return AnyShapeStyle(AngularGradient(gradient: gradient, center: origin, angle: .degrees(angle - 90)))
        }
    }
}

public struct DialFillPreview: View {
    private let css: String
    public init(css: String) { self.css = css }
    public var body: some View {
        GeometryReader { proxy in
            if let fill = DialFill(css) { Rectangle().fill(fill.style(in: proxy.size)) }
        }
    }
}

private enum Output: String, CaseIterable {
    case hex = "Hex", oklch = "OKLCH", p3 = "Display P3"

    func encode(_ color: Color) -> String? {
        if self == .hex { return dialHexString(from: color) }
        let resolved = color.resolve(in: EnvironmentValues())
        if self == .p3 {
            guard let space = CGColorSpace(name: CGColorSpace.displayP3),
                let channels = resolved.cgColor.converted(to: space, intent: .defaultIntent, options: nil)?.components,
                channels.count == 4
            else { return nil }
            return String(
                format: "color(display-p3 %.4f %.4f %.4f / %.3f)", channels[0], channels[1], channels[2], channels[3])
        }
        let r = Double(resolved.linearRed), g = Double(resolved.linearGreen), b = Double(resolved.linearBlue)
        let x = cbrt(0.41222147 * r + 0.53633254 * g + 0.05144599 * b)
        let y = cbrt(0.21190350 * r + 0.68069955 * g + 0.10739696 * b)
        let z = cbrt(0.08830246 * r + 0.28171884 * g + 0.62997870 * b)
        let lightness = 0.21045426 * x + 0.79361779 * y - 0.00407205 * z
        let a = 1.9779985 * x - 2.42859221 * y + 0.45059371 * z
        let c = 0.02590404 * x + 0.78277177 * y - 0.80867577 * z
        return String(
            format: "oklch(%.4f %.4f %.2f / %.3f)", lightness, hypot(a, c), atan2(c, a) * 180 / .pi,
            Double(resolved.opacity))
    }
}

struct DialFillEditor: View {
    let title: String
    @Binding var value: String
    let allowGradient: Bool
    @State private var fill: DialFill
    @State private var selected = 0
    @State private var draft: String
    @State private var output: Output = .hex
    @Environment(\.dismiss) private var dismiss

    init(title: String, value: Binding<String>, allowGradient: Bool) {
        self.title = title
        self._value = value
        self.allowGradient = allowGradient
        self._draft = State(initialValue: value.wrappedValue)
        self._fill = State(initialValue: DialFill(value.wrappedValue) ?? DialFill("#FFFFFF")!)
    }

    private var color: Binding<Color> {
        Binding(
            get: { dialColor(from: fill.stops[selected].color) ?? .clear },
            set: { newValue in
                if let css = output.encode(newValue) { fill.stops[selected].color = css }
            })
    }

    private var css: String { fill.mode == .solid ? fill.stops[selected].color : fill.css }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    DialFillPreview(css: css).frame(height: 90).clipShape(.rect(cornerRadius: 12))
                    if allowGradient {
                        Picker("Fill", selection: $fill.mode) {
                            ForEach(DialFill.Mode.allCases, id: \.self) { mode in
                                Text(mode.rawValue.capitalized).tag(mode)
                            }
                        }.pickerStyle(.segmented)
                            .onChange(of: fill.mode) {
                                if fill.mode != .solid && fill.stops.count == 1 {
                                    fill.stops.append(.init("transparent", 1))
                                }
                            }
                    }
                    if fill.mode != .solid {
                        ramp
                        HStack {
                            Text("Stop \(selected+1)")
                            Spacer()
                            Text("\(Int((fill.stops[selected].position * 100).rounded()))%").monospacedDigit()
                            Button {
                                insert(0.5)
                            } label: {
                                Image(systemName: "plus").frame(width: 36, height: 34)
                            }
                            .accessibilityLabel("Add stop")
                            Button {
                                let i = selected
                                selected = max(0, selected - 1)
                                fill.stops.remove(at: i)
                            } label: {
                                Image(systemName: "trash").frame(width: 36, height: 34)
                            }
                            .disabled(fill.stops.count <= 2).accessibilityLabel("Delete stop")
                        }
                        if fill.mode != .radial {
                            DialAngleRow(title: "Angle", step: 1, degrees: $fill.angle)
                        }
                        if fill.mode != .linear {
                            centerSlider("X", coordinate: $fill.center.x)
                            centerSlider("Y", coordinate: $fill.center.y)
                        }
                    }
                    ColorPicker("Color and opacity", selection: color, supportsOpacity: true)
                    Picker("Output", selection: $output) {
                        ForEach(Output.allCases, id: \.self) { type in Text(type.rawValue).tag(type) }
                    }.pickerStyle(.segmented)
                        .onChange(of: output) { color.wrappedValue = color.wrappedValue }
                    TextField("Color or gradient", text: $draft, axis: .vertical)
                        .font(.system(.footnote, design: .monospaced)).lineLimit(1...5)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                        .onChange(of: draft) {
                            guard draft != css, let parsed = DialFill(draft), allowGradient || parsed.mode == .solid else {
                                return
                            }
                            selected = 0
                            fill = parsed
                        }
                }.padding(20)
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: css) { _, new in
            value = new; draft = new
        }
        .presentationDetents([fill.mode == .solid ? .medium : .height(570), .large])
        .presentationBackground(DialTheme.panelBackground)
        .presentationDragIndicator(.visible)
        #if os(macOS)
            .frame(width: 400, height: 560)
        #endif
    }

    private func centerSlider(_ label: String, coordinate: Binding<CGFloat>) -> some View {
        DialSliderRow(
            title: "Center \(label)",
            slider: .init(
                range: 0...100, step: 1, unit: "%",
                get: { coordinate.wrappedValue * 100 }, set: { coordinate.wrappedValue = $0 / 100 }))
    }

    private func insert(_ position: Double) {
        let p = min(1, max(0, position))
        let i = fill.stops.firstIndex { $0.position > p } ?? fill.stops.count
        fill.stops.insert(.init(fill.stops[selected].color, p), at: i)
        selected = i
    }

    private var ramp: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let gradient = Gradient(
                stops: fill.stops.map { .init(color: dialColor(from: $0.color) ?? .clear, location: $0.position) })
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 24).onTapGesture { point in insert(point.x / width) }
                ForEach(fill.stops.indices, id: \.self) { i in
                    let stop = fill.stops[i]
                    Circle().fill(dialColor(from: stop.color) ?? .clear)
                        .overlay(Circle().stroke(.white, lineWidth: selected == i ? 3 : 1))
                        .shadow(radius: 3).frame(width: 22, height: 22).frame(width: 32, height: 40)
                        .contentShape(Rectangle()).offset(x: width * stop.position - 16)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("ramp")).onChanged { drag in
                                selected = i
                                let lo = i == 0 ? 0 : fill.stops[i - 1].position
                                let hi = i == fill.stops.count - 1 ? 1 : fill.stops[i + 1].position
                                if abs(drag.translation.width) > 1 {
                                    fill.stops[i].position = min(hi, max(lo, drag.location.x / width))
                                }
                            })
                }
            }.coordinateSpace(name: "ramp")
        }.frame(height: 40).padding(.horizontal, 10)
    }
}
