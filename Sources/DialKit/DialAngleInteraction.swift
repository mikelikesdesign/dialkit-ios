import DialKitCore
import SwiftUI

/// The thumb grabs the wheel at its current bearing. Keep fractional movement
/// between samples, even when the control only accepts whole steps.
struct DialAngleTurn {
    private let axis: DialAxis
    private var previous: CGPoint?
    private var angle: Double

    init(degrees: Double, step: Double, offset: CGPoint) {
        axis = DialAxis(0...360, step: step)
        angle = degrees
        previous = Self.usable(offset)
    }

    mutating func move(to offset: CGPoint) -> Double? {
        let next = Self.usable(offset)
        defer { previous = next }
        guard let a = previous, let b = next else { return nil }
        let delta = atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
        // A fast swipe through the hub can skip the dead zone in one frame.
        guard abs(delta) <= .pi / 2 else { return nil }
        angle = (angle + delta * 180 / .pi).truncatingRemainder(dividingBy: 360)
        if angle < 0 { angle += 360 }
        return axis.snap(angle).truncatingRemainder(dividingBy: 360)
    }

    private static func usable(_ offset: CGPoint) -> CGPoint? {
        hypot(offset.x, offset.y) >= 32 ? offset : nil
    }
}

#if os(iOS)
import UIKit

struct DialAngleTouchSurface: UIViewRepresentable {
    let title: String
    let step: Double
    @Binding var degrees: Double
    @Environment(\.colorScheme) var scheme

    func makeUIView(context: Context) -> TouchView { TouchView() }

    func updateUIView(_ view: TouchView, context: Context) {
        view.input = self
        view.isUserInteractionEnabled = context.environment.isEnabled
    }

    final class TouchView: UIView {
        var input: DialAngleTouchSurface?
        private var turn: DialAngleTurn?
        private var overlay: DialAngleOverlay?
        private let feedback = UISelectionFeedbackGenerator()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addGestureRecognizer(TurnGesture(target: self, action: #selector(track)))
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { finish() }
        }

        @objc private func track(_ press: TurnGesture) {
            guard let window, let input else { return finish() }
            switch press.state {
            case .began:
                let overlay = DialAngleOverlay(frame: DialAngleOverlay.frame(in: window.safeAreaLayoutGuide.layoutFrame))
                self.overlay = overlay
                overlay.show(in: window, input: input)
                turn = DialAngleTurn(degrees: input.degrees, step: input.step, offset: overlay.offset(of: press))
                feedback.selectionChanged()
                feedback.prepare()
            case .changed:
                guard let overlay, let value = turn?.move(to: overlay.offset(of: press)),
                      value != input.degrees else { return }
                if (value / 15).rounded(.down) != (input.degrees / 15).rounded(.down) {
                    feedback.selectionChanged()
                    feedback.prepare()
                }
                input.degrees = value
                overlay.setFace(input, degrees: value)
            case .ended, .cancelled, .failed:
                finish()
            default: break
            }
        }

        private func finish() {
            turn = nil
            overlay?.hide()
            overlay = nil
        }
    }
}

// Claim the knob on contact before an enclosing scroll view or lock menu
// interprets the press. Drags anywhere else in the row still scroll.
private final class TurnGesture: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, touches.count == 1 else {
            state = state == .possible ? .failed : .cancelled
            return
        }
        state = .began
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { state = .changed }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .ended }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
}

// Float just the dial above the drawer. The knob keeps the original touch.
final class DialAngleOverlay: UIView {
    private var face: (UIView & UIContentView)?

    static func frame(in safeArea: CGRect) -> CGRect {
        let size = min(220, safeArea.width * 0.6, safeArea.height * 0.7)
        let bottom = min(56, safeArea.height * 0.12)
        return CGRect(x: safeArea.midX - size / 2, y: safeArea.maxY - bottom - size, width: size, height: size)
    }

    func offset(of gesture: UIGestureRecognizer) -> CGPoint {
        let point = gesture.location(in: superview)
        return CGPoint(x: point.x - center.x, y: point.y - center.y)
    }

    func show(in window: UIWindow, input: DialAngleTouchSurface) {
        autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin]
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        window.addSubview(self)
        setFace(input, degrees: input.degrees)
        face?.alpha = 0
        if !UIAccessibility.isReduceMotionEnabled {
            face?.transform = CGAffineTransform(scaleX: 0.82, y: 0.82)
        }
        UIView.animate(withDuration: 0.17, delay: 0, options: .curveEaseOut) {
            self.face?.alpha = 1
        }
        UIView.animate(springDuration: 0.27, bounce: 0.18) { self.face?.transform = .identity }
    }

    func setFace(_ input: DialAngleTouchSurface, degrees: Double) {
        let config = UIHostingConfiguration {
            AngleFace(title: input.title, value: dialFormattedNumber(degrees, step: input.step), degrees: degrees)
                .environment(\.colorScheme, input.scheme)
        }.margins(.all, 0)
        if let face {
            face.configuration = config
        } else {
            let view = config.makeContentView()
            view.frame = bounds
            addSubview(view)
            face = view
        }
    }

    func hide() {
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.face?.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled {
                self.face?.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            }
        } completion: { _ in self.removeFromSuperview() }
    }
}

private struct AngleFace: View {
    let title: String
    let value: String
    let degrees: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let dark = scheme == .dark
            let accent = dark ? Color(red: 1, green: 0.48, blue: 0.22) : Color(red: 0.91, green: 0.28, blue: 0.04)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: dark ? [Color(white: 0.20), Color(white: 0.095)] : [.white, Color(white: 0.93)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.white.opacity(dark ? 0.19 : 0.85), lineWidth: 1))
                    .shadow(color: .black.opacity(0.42), radius: 14, y: 7)
                Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 2).padding(8)
                Circle().trim(from: 0, to: progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(9)
                Canvas { context, bounds in
                    let r = bounds.width / 2
                    context.translateBy(x: r, y: r)
                    for index in 0..<72 {
                        let major = index.isMultiple(of: 3)
                        let length: CGFloat = major ? 9 : 4
                        let tick = Path(roundedRect: CGRect(x: -0.75, y: 15 - r, width: major ? 1.5 : 1, height: length),
                                        cornerRadius: 1)
                        context.fill(tick, with: .color(.primary.opacity(major ? 0.75 : 0.3)))
                        context.rotate(by: .degrees(5))
                    }
                }
                ForEach(0..<4) { i in
                    let a = Double(i) * .pi / 2
                    Text("\(i * 90)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .offset(x: sin(a) * (size / 2 - 36), y: -cos(a) * (size / 2 - 36))
                }
                Capsule().fill(accent)
                    .frame(width: 4, height: 22)
                    .shadow(color: accent.opacity(0.55), radius: 5)
                    .offset(y: 16 - size / 2).rotationEffect(.degrees(degrees))
                Text(title).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary).offset(y: -size * 0.12)
                    .frame(width: size * 0.45).lineLimit(1)
                Text(value + "°")
                    .font(.system(size: size * 0.18, weight: .medium, design: .rounded).monospacedDigit())
                    .tracking(-1.5).lineLimit(1).minimumScaleFactor(0.45)
                    .frame(width: size * 0.48).offset(y: size * 0.028)
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .ignoresSafeArea()
    }

    // CSS gradients can start at a negative angle or more than one turn.
    private var progress: Double {
        let remainder = degrees.truncatingRemainder(dividingBy: 360)
        return (remainder < 0 ? remainder + 360 : remainder) / 360
    }
}
#endif
