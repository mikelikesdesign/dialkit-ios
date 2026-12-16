import DialKit
import SwiftUI

@main
struct DialKitDemo: App {
    var body: some Scene {
        WindowGroup {
            PosterStudio()
        }
    }
}

private struct Poster: Codable, Equatable {
    var rings = 32
    var twist = 135.0
    var lineWidth = 1.8
    var ink = "linear-gradient(115deg, #FFB25F, #FF4733 54%, #CB74FF)"
    var sweep = [0.0, 100.0]
    var phase = 0.0
    var scale = [1.0, 1.0]
    var center = CGPoint.zero
    var seed = 42
    var trail = "M 16 102 C 100 102 157 30 254 30"
    var origin = "center"
    var darkPaper = true
    var title = "Phase"
}

private struct PosterStudio: View {
    @State private var editing = true
    @State private var showTimeline = false
    @StateObject private var motion = DialTimelineState(name: "Poster motion", clips: [
        "Spin": DialClip(at: 0, duration: 2.5, from: ["degrees": 0], to: ["degrees": 180],
                         transition: .easing(duration: 2.5, bezier: .standard))
    ], autoplay: false)
    @StateObject private var dial = DialPanelState(
        name: "Poster",
        initial: Poster(),
        controls: [
            .color("ink", keyPath: \.ink),
            .stepper("rings", keyPath: \.rings, range: 4...60),
            .angle("twist", keyPath: \.twist),
            .slider("lineWidth", keyPath: \.lineWidth, range: 0.5...5.0, step: 0.1, unit: "pt"),
            .progress("phase", keyPath: \.phase, duration: 4, loop: true),
            .range("sweep", keyPath: \.sweep, unit: "%"),
            .group("layout", collapsed: true, children: [
                .vector("scale", keyPath: \.scale, range: 0.25...1.25, linked: true),
                .anchor("origin", keyPath: \.origin),
                .pad("center", keyPath: \.center),
                .seed("seed", keyPath: \.seed),
                .path("trail", keyPath: \.trail)
            ]),
            .toggle("darkPaper", keyPath: \.darkPaper),
            .text("title", keyPath: \.title)
        ],
        persistKey: "dialkit-demo.poster.v3"
    )

    var body: some View {
        ZStack {
            Color(white: 0.92).ignoresSafeArea()

            GeometryReader { proxy in
                let compact = editing || showTimeline
                let width = min(proxy.size.width - 48, proxy.size.height * (compact ? 0.39 : 0.8))
                let centerY = proxy.size.height * (editing ? 0.24 : showTimeline ? 0.31 : 0.5)
                PosterArtwork(poster: dial.values, rotation: motion["Spin"]?.current["degrees"] ?? 0)
                    .frame(width: width, height: width)
                    .shadow(color: .black.opacity(0.17), radius: 14, y: 9)
                    .position(x: proxy.size.width / 2, y: centerY)
                    .animation(.snappy, value: compact)
            }

            if !editing {
                VStack {
                    Button(showTimeline ? "Close timeline" : "Timeline") { showTimeline.toggle() }
                        .buttonStyle(.bordered).tint(.black)
                    Spacer()
                    if showTimeline { DialTimeline(motion).padding(10) }
                }
            }

            DialRoot(storageID: "poster-studio", showsFAB: !showTimeline, isPresented: $editing)
                .dialVersionPreview(for: dial) { poster in
                    PosterArtwork(poster: poster)
                        .frame(width: 320, height: 320)
                }
        }
        .preferredColorScheme(.light)
    }
}

private struct PosterArtwork: View {
    let poster: Poster
    var rotation = 0.0

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(poster.title)
                        .font(.system(size: side * 0.16, weight: .bold))
                        .tracking(-side * 0.009)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                    Spacer()
                    Image(systemName: "asterisk")
                        .rotationEffect(.degrees(poster.phase * 360 + rotation))
                        .font(.system(size: side * 0.085, weight: .heavy))
                }

                Canvas { context, size in
                    let radius = min(size.width * 0.43, size.height * 0.44)
                    let ring = Path(ellipseIn: CGRect(
                        x: -radius, y: -radius * 0.39, width: 2 * radius, height: radius * 0.78
                    ))
                    let ink = GraphicsContext.Shading.style(DialFill(poster.ink)?.style(in: size) ?? AnyShapeStyle(Color.orange))
                    let trail = DialPath(poster.trail)?.point(at: poster.phase) ?? .zero
                    let offset = DialPath(poster.trail)?.point(at: 0) ?? .zero
                    context.translateBy(x: size.width * (poster.center.x*0.16 + (trail.x-offset.x)/2000),
                                        y: size.height * (-poster.center.y*0.16 + (trail.y-offset.y)/600))
                    for index in 0..<poster.rings {
                        let t = Double(index) / Double(poster.rings - 1) - 0.5
                        guard (poster.sweep[0]...poster.sweep[1]).contains((t+0.5)*100) else { continue }
                        var layer = context
                        layer.translateBy(x: size.width * (0.5 + 0.32 * t), y: size.height / 2)
                        layer.rotate(by: .degrees(-22 + t * poster.twist + poster.phase * 360 + rotation + Double(poster.seed % 90 - 42)))
                        layer.stroke(ring, with: ink, lineWidth: poster.lineWidth)
                    }
                }

                .scaleEffect(x: poster.scale[0], y: poster.scale[1], anchor: poster.anchor)

                HStack {
                    Text("FORM STUDIES")
                    Spacer()
                    Text("\(poster.rings) RINGS  /  \(Int(poster.twist))°")
                }
                .font(.system(size: side * 0.032, weight: .medium, design: .monospaced))
                .tracking(side * 0.002)
            }
            .padding(.horizontal, side * 0.06)
            .padding(.top, side * 0.027)
            .padding(.bottom, side * 0.055)
            .foregroundStyle(poster.darkPaper ? .white : .black)
            .background(Color(white: poster.darkPaper ? 0.07 : 0.99))
        }
    }
}

private extension Poster {
    var anchor: UnitPoint {
        let index = DialAnchors.positions.firstIndex(of: origin) ?? 4
        return UnitPoint(x: Double(index % 3)/2, y: Double(index / 3)/2)
    }
}
