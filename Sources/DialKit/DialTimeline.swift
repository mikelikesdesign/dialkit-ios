import DialKitCore
import SwiftUI

/// A standalone dock. Its state owns playback, so hiding this view does not stop the animation.
public struct DialTimeline: View {
    @ObservedObject var state: DialTimelineState
    private let theme: DialAppearance
    private let productionEnabled: Bool
    @State private var expanded: Bool
    @State private var editing: String?
    @State private var versions = false
    @State private var resume: Bool?
    @State private var zoom = 1.0
    @State private var height = 110.0
    @State private var startHeight: Double?
    @State private var collapsed = Set<String>()

    public init(
        _ state: DialTimelineState, defaultOpen: Bool = true, theme: DialAppearance = .dark,
        productionEnabled: Bool = false
    ) {
        self.state = state
        self.theme = theme
        self.productionEnabled = productionEnabled
        _expanded = State(initialValue: defaultOpen)
    }

    public var body: some View {
        if _isDebugAssertConfiguration() || productionEnabled {
            VStack(spacing: 6) {
                if expanded {
                    Capsule().fill(.secondary.opacity(0.5)).frame(width: 40, height: 4).frame(maxWidth: .infinity)
                        .frame(height: 14).contentShape(Rectangle())
                        .gesture(
                            DragGesture(coordinateSpace: .global).onChanged { drag in
                                let start = startHeight ?? height
                                startHeight = start
                                height = min(500, max(80, start - drag.translation.height))
                            }.onEnded { _ in startHeight = nil })
                }
                transport
                if expanded {
                    HStack {
                        DialCopyAndSaveButtons(panel: state.panel.panelBox, client: DialSaveClient.shared)
                        Button {
                            versions = true
                        } label: {
                            Image(systemName: "square.grid.2x2").frame(width: 40, height: 40)
                        }
                        .accessibilityLabel("All versions")
                    }
                    GeometryReader { proxy in
                        ScrollView([.vertical, .horizontal]) {
                            tracks.frame(width: max(1, proxy.size.width * zoom))
                        }
                    }.frame(height: height)
                } else {
                    ruler
                }
            }
            .font(.system(size: 13, weight: .medium))
            .buttonStyle(.plain)
            .padding(12)
            .background(DialTheme.panelBackground, in: .rect(cornerRadius: 18))
            .dialSheet(isPresented: $versions) { DialVersionHistory(panel: state.panel.panelBox) }
            .dialSheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let key = editing, let clip = state.clips[key] {
                    ClipEditor(
                        name: key, panel: state.panel.panelBox,
                        clip: Binding(
                            get: { state.clips[key] ?? clip }, set: { state.clips[key] = $0 }))
                }
            }
            .transformEnvironment(\.colorScheme) { $0 = theme.scheme($0) }
        }
    }

    private var transport: some View {
        HStack(spacing: 4) {
            Button {
                state.isPlaying ? state.pause() : state.play()
            } label: {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").frame(width: 32, height: 38)
            }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
            Button {
                state.replay()
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 32, height: 38)
            }
            .accessibilityLabel("Replay")
            Text(String(format: "%.2fs", state.time)).monospacedDigit()
            Spacer()
            if expanded {
                Button {
                    _ = state.panel.newVersion()
                } label: {
                    Image(systemName: "plus.square.on.square").frame(width: 32, height: 38)
                }.accessibilityLabel("New version")
                Button {
                    zoom = zoom == 8 ? 1 : zoom * 2
                } label: {
                    Text("\(Int(zoom))×").frame(width: 34, height: 38)
                }.accessibilityLabel("Timeline zoom")
            }
            DialSpeedButton()
            Button {
                expanded.toggle()
            } label: {
                Image(systemName: expanded ? "chevron.down" : "chevron.up").frame(width: 32, height: 38)
            }.accessibilityLabel(expanded ? "Collapse timeline" : "Expand timeline")
        }
    }

    private var ruler: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.3)).frame(height: 4)
                Capsule().fill(.primary).frame(width: width * min(1, state.time / state.duration), height: 4)
                Circle().frame(width: 12).offset(x: (width - 12) * min(1, state.time / state.duration))
            }.frame(height: 28).contentShape(Rectangle())
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .home, .end]) { press in
                    let dt = press.modifiers.contains(.shift) ? 0.1 : 0.001
                    switch press.key {
                    case .home: state.seek(0)
                    case .end: state.seek(state.duration)
                    case .leftArrow: state.seek(state.time - dt)
                    default: state.seek(state.time + dt)
                    }
                    return .handled
                }
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        if resume == nil { resume = state.isPlaying; state.pause() }
                        state.seek(drag.location.x / width * state.duration)
                    }.onEnded { _ in
                        if resume == true { state.play() }; resume = nil
                    })
        }.frame(height: 28)
    }

    private var tracks: some View {
        let groups = Dictionary(grouping: state.clips.keys) { key in
            key.split(separator: ".").count > 1 ? String(key.prefix { $0 != "." }) : ""
        }
        return VStack(alignment: .leading, spacing: 6) {
            ruler
            ForEach(groups.keys.sorted(), id: \.self) { group in
                if !group.isEmpty {
                    Button {
                        if !collapsed.insert(group).inserted { collapsed.remove(group) }
                    } label: {
                        Label(group, systemImage: collapsed.contains(group) ? "chevron.right" : "chevron.down")
                    }
                }
                if !collapsed.contains(group) {
                    ForEach((groups[group] ?? []).sorted(), id: \.self) { key in
                        if let clip = state.clips[key] {
                            ClipBar(
                                name: key, duration: state.duration, clip: clip,
                                update: { state.clips[key] = $0 }, edit: { editing = key })
                            ForEach(clip.props.keys.sorted(), id: \.self) { property in
                                if let track = clip.props[property] {
                                    ClipBar(
                                        name: "↳ " + property, duration: state.duration,
                                        clip: DialClip(at: clip.at + track.delay, steps: track.steps),
                                        update: { edited in
                                            var next = clip
                                            next.props[property]?.delay = max(0, edited.at - clip.at)
                                            next.props[property]?.steps = edited.steps
                                            state.clips[key] = next
                                        }, edit: { editing = key })
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            GeometryReader { proxy in
                Rectangle().fill(.primary.opacity(0.7)).frame(width: 1)
                    .offset(x: proxy.size.width * min(1, state.time / state.duration))
            }.allowsHitTesting(false)
        }
    }
}

private struct ClipBar: View {
    let name: String
    let duration: Double
    let clip: DialClip
    let update: (DialClip) -> Void
    let edit: () -> Void
    @State private var start: DialClip?
    @State private var scale: Double?

    var body: some View {
        GeometryReader { proxy in
            let pixels = max(1, proxy.size.width) / duration
            let width = max(32, clip.length * pixels)
            HStack(spacing: 3) {
                Capsule().frame(width: 2, height: 14)
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                Capsule().frame(width: 2, height: 14)
            }
            .padding(.horizontal, 7).frame(width: width, height: 36)
            .background(.primary.opacity(0.14), in: .rect(cornerRadius: 7))
            .overlay(alignment: .leading) {
                ForEach(clip.steps.indices.dropLast(), id: \.self) { i in
                    let elapsed = clip.steps[...i].reduce(0) { $0 + $1.duration }
                    Rectangle().fill(.primary.opacity(0.75)).frame(width: 2, height: 26)
                        .frame(width: 18, height: 34).contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 2).onChanged { drag in
                                let old = start ?? clip
                                start = old
                                scale = scale ?? pixels
                                var next = old
                                next.steps[i].duration = max(
                                    0.01, old.steps[i].duration + drag.translation.width / (scale ?? pixels))
                                update(next)
                            }.onEnded { _ in
                                start = nil; scale = nil
                            }
                        )
                        .offset(x: elapsed * pixels - 9)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: edit)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(name)).onChanged { drag in
                    let old = start ?? clip, factor = scale ?? pixels
                    start = old
                    scale = factor
                    var next = old
                    let x = drag.startLocation.x - old.at * factor
                    let delta = drag.translation.width / factor
                    if x < 12 {
                        next.at = max(0, min(old.at + old.length - 0.01, old.at + delta))
                        next.resize(to: old.at + old.length - next.at)
                    } else if x > old.length * factor - 12 {
                        next.resize(to: old.length + delta)
                    } else {
                        next.at = max(0, old.at + delta)
                    }
                    update(next)
                }.onEnded { _ in
                    start = nil; scale = nil
                }
            )
            .offset(x: clip.at * pixels)
        }.coordinateSpace(name: name).frame(height: 36)
    }
}

private struct ClipEditor: View {
    let name: String
    let panel: AnyDialPanelBox
    @Binding var clip: DialClip
    @Environment(\.dismiss) private var dismiss
    @State private var curveOpen = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    number("Start", $clip.at, minimum: 0)
                    if clip.steps.isEmpty && clip.props.isEmpty {
                        number("Duration", Binding(get: { clip.duration }, set: { clip.resize(to: $0) }), minimum: 0.01)
                        endpoints("From", $clip.from)
                        endpoints("To", $clip.to)
                    } else if !clip.steps.isEmpty {
                        endpoints("From", $clip.from)
                        sequence($clip.steps)
                    } else {
                        ForEach(clip.props.keys.sorted(), id: \.self) { key in
                            if let current = clip.props[key] {
                                let track = Binding(get: { clip.props[key] ?? current }, set: { clip.props[key] = $0 })
                                Text(key).font(.headline)
                                number("Delay", track.delay, minimum: 0)
                                number("From", track.from)
                                sequence(track.steps)
                            }
                        }
                    }
                    Toggle("Loop", isOn: $clip.loop).dialRow()
                    DialTransitionControl(
                        title: "Transition",
                        control: .init(get: { clip.transition }, set: { transition in
                            if clip.steps.isEmpty && clip.props.isEmpty && transition.timelineDuration != clip.transition.timelineDuration {
                                clip.duration = transition.timelineDuration
                            }
                            clip.transition = transition
                        }),
                        panel: panel, path: name, isExpanded: $curveOpen,
                        dividerVisibility: .init(showsTopDivider: false, showsBottomDivider: false),
                        bezierFocusID: nil, onTextEntryFocusChange: nil)
                }.padding()
            }.navigationTitle(name)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
            .frame(width: 420, height: 540)
        #endif
    }

    private func number(_ title: String, _ value: Binding<Double>, minimum: Double = -1_000_000) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: value, format: .number).multilineTextAlignment(.trailing)
                .onChange(of: value.wrappedValue) { if value.wrappedValue < minimum { value.wrappedValue = minimum } }
        }.dialRow()
    }

    private func endpoints(_ title: String, _ values: Binding<[String: Double]>) -> some View {
        ForEach(values.wrappedValue.keys.sorted(), id: \.self) { key in
            number(
                "\(title) · \(key)", Binding(get: { values.wrappedValue[key] ?? 0 }, set: { values.wrappedValue[key] = $0 })
            )
        }
    }

    private func sequence(_ steps: Binding<[DialStep]>) -> some View {
        ForEach(steps.wrappedValue.indices, id: \.self) { index in
            number("Step duration", steps[index].duration, minimum: 0.01)
            endpoints("To", steps[index].to)
            StepCurve(index: index, step: steps[index], inherited: clip.transition, panel: panel, path: name)
        }
    }
}

private struct StepCurve: View {
    let index: Int
    @Binding var step: DialStep
    let inherited: DialTransition
    let panel: AnyDialPanelBox
    let path: String
    @State private var expanded = false

    var body: some View {
        DialTransitionControl(
            title: "Step \(index + 1) transition",
            control: .init(get: { step.transition ?? inherited }, set: { step.transition = $0 }),
            panel: panel, path: "\(path).steps.\(index)", isExpanded: $expanded,
            dividerVisibility: .init(showsTopDivider: false, showsBottomDivider: false),
            bezierFocusID: nil, onTextEntryFocusChange: nil)
    }
}
