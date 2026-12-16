import SwiftUI
import DialKitCore

extension DialBinding {
    var binding: Binding<Value> { Binding(get: get, set: set) }
}

private enum DialMeasurementKey: EnvironmentKey { static let defaultValue = false }
private enum DialExpandedKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    var dialMeasuring: Bool {
        get { self[DialMeasurementKey.self] }
        set { self[DialMeasurementKey.self] = newValue }
    }
    var dialFolderExpanded: Bool {
        get { self[DialExpandedKey.self] }
        set { self[DialExpandedKey.self] = newValue }
    }
}

struct DialToolsMenu: View {
    @ObservedObject var panel: AnyDialPanelBox
    var folder: String? = nil
    var body: some View {
        Menu {
            Button {
                panel.randomize(folder)
            } label: {
                Label("Randomize", systemImage: "dice")
            }
            Button {
                panel.reset(folder)
            } label: {
                Label("Reset to defaults", systemImage: "arrow.counterclockwise")
            }
            .disabled(!panel.canReset(folder))
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DialTheme.textLabel)
                .frame(width: folder == nil ? 44 : 34, height: folder == nil ? 44 : 30)
                .background(DialRowBackground(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Tools for \(folder ?? panel.name)")
    }
}

struct DialLockModifier: ViewModifier {
    @ObservedObject var panel: AnyDialPanelBox
    let control: DialResolvedControl

    @ViewBuilder func body(content: Content) -> some View {
        switch control.kind {
        case .group, .monitor, .action: content
        #if os(iOS)
        // The angle label owns its lock menu so a held knob can keep turning.
        case .angle where !panel.locked(control.path): content
        #endif
        default: content.modifier(DialFieldLock(panel: panel, path: control.path, title: control.label))
        }
    }
}

struct DialFieldLock: ViewModifier {
    @ObservedObject var panel: AnyDialPanelBox
    let path: String
    let title: String

    func body(content: Content) -> some View {
        let locked = panel.locked(path)
        HStack(spacing: 6) {
            content.disabled(locked).allowsHitTesting(!locked).opacity(locked ? 0.52 : 1)
            if locked {
                Button {
                    panel.toggleLock(path)
                } label: {
                    Image(systemName: "lock.fill").font(.system(size: 13)).frame(width: 36, height: 36)
                        .background(DialRowBackground(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityLabel("Unlock \(title)")
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                panel.toggleLock(path)
            } label: {
                Label((locked ? "Unlock " : "Lock ") + title, systemImage: locked ? "lock.open" : "lock")
            }
        }
        .accessibilityAction(named: locked ? "Unlock" : "Lock") { panel.toggleLock(path) }
    }
}

struct DialSpeedButton: View {
    @ObservedObject private var playback = DialPlayback.shared
    var body: some View {
        Button {
            playback.cycle()
        } label: {
            Text(playback.label).font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(playback.speed == 1 ? DialTheme.textLabel : DialTheme.textRoot)
                .frame(width: 48, height: 44).background(DialRowBackground(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityLabel("Playback speed").accessibilityValue(playback.label)
    }
}

extension View {
    func dialRow() -> some View {
        self.font(.system(size: 13, weight: .medium))
            .foregroundStyle(DialTheme.textLabel)
            .buttonStyle(.plain)
            .padding(.horizontal, 11).frame(minHeight: 36)
            .background(DialRowBackground(cornerRadius: 8))
    }
}

private struct DialNumber: View {
    let label: String
    let value: Double
    let step: Double
    var unit = ""
    let set: (Double) -> Void
    @State private var typing = false
    @State private var draft = ""
    @State private var start: Double?

    var body: some View {
        Text(dialFormattedNumber(value, step: step) + unit)
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            .frame(minWidth: 26, minHeight: 32)
            .contentShape(Rectangle())
            .onTapGesture {
                draft = dialFormattedNumber(value, step: step); typing = true
            }
            .gesture(
                DragGesture(minimumDistance: 8).onChanged { drag in
                    let initial = start ?? value
                    start = initial
                    set(initial + (drag.translation.width / 3).rounded() * step)
                }.onEnded { _ in start = nil }
            )
            .alert(label, isPresented: $typing) {
                TextField(label, text: $draft)
                Button("Set") { if let v = Double(draft), v.isFinite { set(v) } }
                Button("Cancel", role: .cancel) {}
            }
            .accessibilityLabel(label)
            .accessibilityValue(dialFormattedNumber(value, step: step) + unit)
            .accessibilityAdjustableAction { set(value + ($0 == .increment ? step : -step)) }
    }
}

struct DialRangeRow: View {
    let title: String
    let axis: DialAxis
    @Binding var values: [Double]
    @State private var start: [Double]?

    var body: some View {
        if values.count == 2 {
            VStack(spacing: 0) {
                HStack {
                    Text(title)
                    Spacer()
                    ForEach(0..<2, id: \.self) { i in
                        if i == 1 { Text("–").opacity(0.6) }
                        DialNumber(
                            label: title + (i == 0 ? " start" : " end"), value: values[i], step: axis.step,
                            unit: axis.unit ?? ""
                        ) {
                            values[i] = $0
                        }
                    }
                }
                GeometryReader { proxy in
                    let width = max(1, proxy.size.width)
                    let low = axis.range.lowerBound
                    let span = max(0.000001, axis.range.upperBound - low)
                    let left = (values[0] - low) / span * width
                    let right = (values[1] - low) / span * width
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.12)).frame(height: 4)
                        Capsule().frame(width: max(0, right - left), height: 4).offset(x: left)
                        ForEach(0..<2, id: \.self) { i in
                            Capsule().frame(width: 6, height: 18).offset(x: (i == 0 ? left : right) - 3)
                        }
                    }
                    .frame(height: 26).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { drag in
                            let original = start ?? values
                            start = original
                            let p = low + drag.startLocation.x / width * span
                            let v = low + drag.location.x / width * span
                            if min(p - original[0], original[1] - p) * width / span > 12 {
                                let shift = min(axis.range.upperBound - original[1], max(low - original[0], v - p))
                                values = original.map { $0 + shift }
                            } else if p < (original[0] + original[1]) / 2 {
                                values = [min(v, original[1]), original[1]]
                            } else {
                                values = [original[0], max(v, original[0])]
                            }
                        }.onEnded { _ in start = nil })
                }.frame(height: 30)
            }.dialRow()
        }
    }
}

struct DialAngleRow: View {
    let title: String
    let step: Double
    @Binding var degrees: Double
    var lock: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            #if os(iOS)
            if let lock {
                Text(title)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button(action: lock) { Label("Lock " + title, systemImage: "lock") }
                    }
                    .accessibilityAction(named: "Lock", lock)
            } else {
                Text(title)
                Spacer()
            }
            #else
            Text(title)
            Spacer()
            #endif
            DialNumber(label: title, value: degrees, step: step, unit: "°") { degrees = $0 }
            Circle().strokeBorder(.primary.opacity(0.32), lineWidth: 1.5)
                .overlay { Capsule().frame(width: 2.5, height: 10).offset(y: -8).rotationEffect(.degrees(degrees)) }
                .frame(width: 30, height: 30).frame(width: 44, height: 44)
                .contentShape(Rectangle())
                #if os(iOS)
                .overlay { DialAngleTouchSurface(title: title, step: step, degrees: $degrees) }
                #else
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        let angle = atan2(drag.location.x - 22, 22 - drag.location.y) * 180 / .pi
                        degrees = angle < 0 ? angle + 360 : angle
                    })
                #endif
                .accessibilityHidden(true) // DialNumber already exposes an adjustable value.
        }.dialRow()
    }
}

struct DialVectorRow: View {
    let title: String
    let axes: [DialAxis]
    let initialLink: Bool?
    @Binding var values: [Double]
    @State private var link: Bool?

    var body: some View {
        let linked = link ?? initialLink ?? false
        VStack(spacing: 0) {
            HStack {
                Text(title)
                Spacer()
                if initialLink != nil {
                    Button {
                        link = !linked
                    } label: {
                        Image(systemName: linked ? "link" : "link.badge.plus").opacity(linked ? 1 : 0.5)
                            .frame(width: 32, height: 32)
                    }.accessibilityLabel(linked ? "Unlink axes" : "Link axes")
                }
            }.frame(minHeight: 30)
            HStack(spacing: 5) {
                ForEach(0..<min(4, axes.count, values.count), id: \.self) { i in
                    let axis = axes[i]
                    let name = axis.label ?? ["X", "Y", "Z", "W"][i]
                    HStack(spacing: 4) {
                        Text(name).foregroundStyle(.secondary)
                        DialNumber(label: "\(title) \(name)", value: values[i], step: axis.step, unit: axis.unit ?? "") {
                            number in
                            values = dialLinkedVector(values, index: i, value: axis.snap(number), linked: linked)
                        }
                    }
                    .frame(maxWidth: .infinity).background(DialRowBackground(cornerRadius: 6))
                }
            }.padding(.bottom, 8)
        }.dialRow()
    }
}

struct DialIntegerRow: View {
    let title: String
    let axis: DialAxis
    let seed: Bool
    @Binding var value: Int
    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer()
            if !seed { stepButton(-1) }
            DialNumber(label: title, value: Double(value), step: axis.step, unit: axis.unit ?? "") {
                if let next = Int(exactly: axis.snap($0)) { value = next }
            }
            if seed {
                Button {
                    guard let low = Int(exactly: axis.range.lowerBound), let high = Int(exactly: axis.range.upperBound),
                        low < high
                    else { return }
                    let roll = Int.random(in: low..<high)
                    value = roll >= value ? roll + 1 : roll
                } label: {
                    Image(systemName: "dice").frame(width: 32, height: 36)
                }
                .accessibilityLabel("Roll \(title)")
            } else {
                stepButton(1)
            }
        }.dialRow()
    }

    private func stepButton(_ direction: Double) -> some View {
        Button {
            if let next = Int(exactly: axis.snap(Double(value) + axis.step * direction)) { value = next }
        } label: {
            Image(systemName: direction < 0 ? "minus" : "plus").frame(width: 32, height: 36)
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel((direction < 0 ? "Decrease " : "Increase ") + title)
    }
}

struct DialAnchorRow: View {
    let title: String
    @Binding var value: String
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.capitalized).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<3, id: \.self) { y in
                    GridRow {
                        ForEach(0..<3, id: \.self) { x in
                            let name = DialAnchors.positions[y * 3 + x]
                            Circle().frame(width: name == value ? 10 : 5)
                                .opacity(name == value ? 1 : 0.35).frame(width: 22, height: 22)
                                .accessibilityLabel(name).accessibilityAction { value = name }
                        }
                    }
                }
            }.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        let x = min(2, max(0, Int(drag.location.x / 22)))
                        let y = min(2, max(0, Int(drag.location.y / 22)))
                        value = DialAnchors.positions[y * 3 + x]
                    })
        }.padding(.vertical, 4).dialRow()
    }
}

struct DialPadRow: View {
    let title: String
    let x, y: DialAxis
    let initial: CGPoint
    @Binding var value: CGPoint
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(x.label ?? "X").foregroundStyle(.secondary)
                DialNumber(label: x.label ?? "X", value: value.x, step: x.step) { value.x = $0 }
                Text(y.label ?? "Y").foregroundStyle(.secondary)
                DialNumber(label: y.label ?? "Y", value: value.y, step: y.step) { value.y = $0 }
            }
            GeometryReader { proxy in
                let w = max(proxy.size.width, 1), h = max(proxy.size.height, 1)
                let dx = max(0.000001, x.range.upperBound - x.range.lowerBound)
                let dy = max(0.000001, y.range.upperBound - y.range.lowerBound)
                ZStack {
                    Canvas { context, _ in
                        var grid = Path()
                        for i in 0...8 {
                            let u = Double(i) / 8
                            grid.move(to: .init(x: u * w, y: 0)); grid.addLine(to: .init(x: u * w, y: h))
                            grid.move(to: .init(x: 0, y: u * h)); grid.addLine(to: .init(x: w, y: u * h))
                        }
                        context.stroke(grid, with: .color(.primary.opacity(0.16)))
                    }
                    Circle().frame(width: 13, height: 13)
                        .position(x: (value.x - x.range.lowerBound) / dx * w, y: (y.range.upperBound - value.y) / dy * h)
                }.contentShape(Rectangle())
                    .onTapGesture(count: 2) { value = initial }
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { drag in
                            let u = drag.location.x / w, v = drag.location.y / h
                            let a = (u * 8).rounded() / 8, b = (v * 8).rounded() / 8
                            let near = hypot((a - u) * w, (b - v) * h) < 5
                            value = CGPoint(
                                x: x.range.lowerBound + dx * (near ? a : u), y: y.range.upperBound - dy * (near ? b : v))
                        })
            }.frame(height: 130).padding(.bottom, 12)
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home]) { press in
                    let n = press.modifiers.contains(.shift) ? 10.0 : 1.0
                    switch press.key {
                    case .home: value = initial
                    case .leftArrow: value.x -= x.step * n
                    case .rightArrow: value.x += x.step * n
                    case .downArrow: value.y -= y.step * n
                    default: value.y += y.step * n
                    }
                    return .handled
                }
        }.dialRow()
    }
}

struct DialProgressRow: View {
    let title: String
    let duration: Double
    let loop: Bool
    @Binding var value: Double
    @State private var playing = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 6) {
            DialSliderRow(
                title: title,
                slider: .init(
                    range: 0...100, step: 0.1, unit: "%",
                    get: { value * 100 },
                    set: {
                        playing = false; value = $0 / 100
                    }))
            Button {
                if !playing && value >= 1 { value = 0 }
                playing.toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13))
                    .frame(width: 36, height: 36).background(DialRowBackground(cornerRadius: 8))
            }.buttonStyle(.plain).accessibilityLabel((playing ? "Pause " : "Play ") + title)
        }
        .onChange(of: enabled) { if !enabled { playing = false } }
        .task(id: playing) {
            guard playing else { return }
            var position = value
            var time = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                position += (now - time) * DialPlayback.shared.speed / duration
                time = now
                if loop { position.formTruncatingRemainder(dividingBy: 1) }
                value = min(1, position)
                if position >= 1 { playing = false; break }
            }
        }
    }
}

struct DialMonitorRow: View {
    let title: String
    let spec: DialMonitor
    @State private var samples = [Double]()
    @State private var inViewport = false
    @Environment(\.dialMeasuring) private var measuring
    @Environment(\.dialFolderExpanded) private var expanded
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let visible = !measuring && expanded && inViewport && phase == .active
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.*f", spec.decimals, samples.last ?? 0) + spec.unit).monospacedDigit()
            }
            Canvas { context, size in
                let low = spec.range?.lowerBound ?? samples.min() ?? 0
                let high = spec.range?.upperBound ?? samples.max() ?? 1
                var path = Path()
                for (i, v) in samples.enumerated() {
                    let fraction = high == low ? 0.5 : min(1, max(0, (v - low) / (high - low)))
                    let p = CGPoint(x: Double(60 - samples.count + i) / 59 * size.width, y: (1 - fraction) * size.height)
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                context.stroke(path, with: .color(.primary.opacity(0.8)), lineWidth: 1.5)
            }.frame(height: 45)
        }.padding(.vertical, 10).dialRow()
            .background {
                GeometryReader { proxy in
                    let frame = CGRect(origin: .zero, size: proxy.size)
                    let intersects = proxy.bounds(of: .scrollView)?.intersects(frame) ?? true
                    Color.clear.onChange(of: intersects, initial: true) { _, inside in inViewport = inside }
                }
            }
            .task(id: visible) {
                guard visible else { return }
                while !Task.isCancelled {
                    let next = spec.read()
                    if next.isFinite { samples = Array(samples.suffix(59)) + [next] }
                    do { try await Task.sleep(for: .milliseconds(spec.interval)) } catch { return }
                }
            }
    }
}
