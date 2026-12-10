import SwiftUI
import CoreText
import DialKitCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// The Save changes button's icon and label, animated like DialKit web. The
// timing lives in DialKitCore/DialSaveMotion.swift; these views only draw it.

// MARK: - Icon

/// Web's Save changes icon: a page with an arrow that opens into two lines of
/// code while saving (they wipe out and type back in, on a loop), then folds
/// into a check that pops once saved. Stroke 2 on a 24-point grid, drawn at any size.
struct DialAnimatedSaveIcon: View {
    let state: DialSaveIconState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion: DialSaveIconMotion?
    @State private var changedAt = Date.distantPast
    @State private var settled = true

    var body: some View {
        TimelineView(.animation(paused: settled && state != .saving)) { context in
            let pose = (motion ?? .resting(state)).pose(at: context.date.timeIntervalSince(changedAt))
            Canvas { gc, size in
                Self.draw(pose, in: &gc, size: size)
            }
        }
        .transaction { $0.animation = nil }
        .onChange(of: state) { old, new in
            let now = Date()
            // Start from wherever the icon is now (mid-loop, mid-transition), not from rest.
            let current = (motion ?? .resting(old)).pose(at: now.timeIntervalSince(changedAt))
            motion = DialSaveIconMotion(state: new, from: current, reduceMotion: reduceMotion)
            changedAt = now
            settled = reduceMotion
        }
        .task(id: changedAt) {
            guard !settled else { return }
            try? await Task.sleep(for: .seconds(DialSaveIconMotion.settleTime))
            if !Task.isCancelled { settled = true }
        }
        .accessibilityHidden(true)
    }

    private static let page = DialSavePage().path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
    private static let stem = line(11, 17, 11, 11.5)
    private static let short = line(11, 17, 8.5, 14.5)
    private static let long = line(11, 17, 15, 12.5)

    private static func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        return path
    }

    /// A stroke drawn as far as its stroke-dashoffset allows.
    private static func trimmed(_ path: Path, offset: Double) -> Path {
        let range = DialSaveIconPose.trim(offset: offset)
        if range.to <= range.from { return Path() }
        return path.trimmedPath(from: range.from, to: range.to)
    }

    /// translate(x, y) rotate(angle) about the check's vertex, 11,17.
    private static func arm(_ x: Double, _ y: Double, _ degrees: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: 11 + x, y: 17 + y)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -11, y: -17)
    }

    static func draw(_ pose: DialSaveIconPose, in gc: inout GraphicsContext, size: CGSize) {
        let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        gc.scaleBy(x: size.width / 24, y: size.height / 24)
        // pop: scale about the centre, 12,12.
        gc.translateBy(x: 12, y: 12)
        gc.scaleBy(x: pose.popScale, y: pose.popScale)
        gc.translateBy(x: -12, y: -12)
        gc.stroke(page, with: .foreground, style: style)
        // dip, then the mark's sideways shift.
        gc.translateBy(x: pose.markX, y: pose.dipY)
        if pose.stemOpacity > 0 {
            var stemLayer = gc
            stemLayer.opacity = pose.stemOpacity
            stemLayer.stroke(trimmed(stem, offset: pose.stemOffset), with: .foreground, style: style)
        }
        gc.stroke(trimmed(short, offset: pose.shortOffset)
                    .applying(arm(pose.shortX, pose.shortY, pose.shortAngle)), with: .foreground, style: style)
        gc.stroke(trimmed(long, offset: pose.longOffset)
                    .applying(arm(pose.longX, pose.longY, pose.longAngle)), with: .foreground, style: style)
    }
}

/// The page and its folded corner (save-icon.ts PAGE and FOLD).
struct DialSavePage: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        // Page: M19 9 V18 a3 3 0 0 1 -3 3 H8 a3 3 0 0 1 -3 -3 V6 a3 3 0 0 1 3 -3 H13 L19 9 Z
        path.move(to: p(19, 9))
        path.addLine(to: p(19, 18))
        path.addArc(tangent1End: p(19, 21), tangent2End: p(16, 21), radius: 3 * s)
        path.addLine(to: p(8, 21))
        path.addArc(tangent1End: p(5, 21), tangent2End: p(5, 18), radius: 3 * s)
        path.addLine(to: p(5, 6))
        path.addArc(tangent1End: p(5, 3), tangent2End: p(8, 3), radius: 3 * s)
        path.addLine(to: p(13, 3))
        path.closeSubpath()
        // Fold: M13 3 V7 a2 2 0 0 0 2 2 H19
        path.move(to: p(13, 3))
        path.addLine(to: p(13, 7))
        path.addArc(tangent1End: p(13, 9), tangent2End: p(15, 9), radius: 2 * s)
        path.addLine(to: p(19, 9))
        return path
    }
}

// MARK: - Label

#if canImport(UIKit)
private typealias PlatformFont = UIFont
#else
private typealias PlatformFont = NSFont
#endif

/// Text that morphs instead of swapping (web's morph-text.ts): letters the old
/// and new label share stay where they are or slide, the rest fade out and in,
/// and the width eases, so "Save changes" → "Saving…" keeps "Sav" in place.
struct DialMorphLabel: View {
    let text: String
    var size: CGFloat = 13

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: Model?
    @State private var changedAt = Date.distantPast
    @State private var settled = true
    @State private var nextID = 1000

    struct Piece: Identifiable {
        let id: Int
        let char: String
        /// Where it rests (leaving pieces: where they were).
        let x: CGFloat
        /// How far from rest it starts (leaving pieces: the opposite way it ends up).
        let slide: CGFloat
        let fromOpacity: Double
        let isNew: Bool
        let leaving: Bool
    }

    struct Model {
        var text: String
        var pieces: [Piece]
        var fromWidth: CGFloat
        var toWidth: CGFloat
        var height: CGFloat
    }

    private var platformFont: PlatformFont {
        PlatformFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
    }

    var body: some View {
        let current = model ?? layout(text, ids: Array(0..<text.count))
        TimelineView(.animation(paused: settled)) { context in
            let t = context.date.timeIntervalSince(changedAt)
            let p = DialEasing.morph(t / DialMorph.duration)
            ZStack(alignment: .topLeading) {
                ForEach(current.pieces) { piece in
                    Text(piece.char)
                        .font(.system(size: size, weight: .medium).monospacedDigit())
                        .fixedSize()
                        .offset(x: Self.x(of: piece, p: p))
                        .opacity(Self.opacity(of: piece, t: t))
                }
            }
            .frame(width: current.fromWidth + (current.toWidth - current.fromWidth) * p,
                   height: current.height, alignment: .topLeading)
        }
        // The timeline drives every frame. An implicit animation in the same update
        // (the button's press spring) must not also move the letters.
        .transaction { $0.animation = nil }
        .onAppear { if model == nil { model = layout(text, ids: Array(0..<text.count)) } }
        .onChange(of: text) { old, new in morph(from: old, to: new) }
        .task(id: changedAt) {
            guard !settled else { return }
            try? await Task.sleep(for: .seconds(DialMorph.duration + 0.05))
            if !Task.isCancelled { settled = true }
        }
        .accessibilityHidden(true)
    }

    private static func x(of piece: Piece, p: Double) -> CGFloat {
        piece.leaving ? piece.x - piece.slide * p : piece.x + piece.slide * (1 - p)
    }

    private static func opacity(of piece: Piece, t: TimeInterval) -> Double {
        if piece.leaving {
            return piece.fromOpacity * (1 - min(max(t / DialMorph.fadeOut, 0), 1))
        }
        if piece.isNew {
            return min(max((t - DialMorph.fadeInDelay) / DialMorph.fadeIn, 0), 1)
        }
        if piece.fromOpacity < 1 {
            return piece.fromOpacity + (1 - piece.fromOpacity) * min(max(t / DialMorph.fadeIn, 0), 1)
        }
        return 1
    }

    /// The new text laid out at rest: each character's x and the line's width.
    private func measure(_ string: String) -> (chars: [String], xs: [CGFloat], width: CGFloat, height: CGFloat) {
        let font = platformFont
        let attributed = NSAttributedString(string: string, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        var chars: [String] = []
        var xs: [CGFloat] = []
        var offset = 0
        for character in string {
            chars.append(String(character))
            xs.append(CTLineGetOffsetForStringIndex(line, offset, nil))
            offset += character.utf16.count
        }
        return (chars, xs, ceil(width), ceil(ascent + descent + leading))
    }

    private func layout(_ string: String, ids: [Int]) -> Model {
        let m = measure(string)
        let pieces = m.chars.indices.map {
            Piece(id: ids[$0], char: m.chars[$0], x: m.xs[$0], slide: 0, fromOpacity: 1, isNew: false, leaving: false)
        }
        return Model(text: string, pieces: pieces, fromWidth: m.width, toWidth: m.width, height: m.height)
    }

    private func morph(from previous: String, to new: String) {
        let old = model ?? layout(previous, ids: Array(0..<previous.count))
        guard old.text != new else { return }
        let now = Date()
        var ids = nextID

        if reduceMotion {
            model = layout(new, ids: (0..<new.count).map { ids + $0 })
            nextID = ids + new.count
            changedAt = now
            settled = true
            return
        }

        // First: where everything is right now, mid-morph if one is still running.
        let t = now.timeIntervalSince(changedAt)
        let p = DialEasing.morph(t / DialMorph.duration)
        let shown = old.pieces.filter { !$0.leaving }
        let firstX = shown.map { Self.x(of: $0, p: p) }
        let firstOpacity = shown.map { Self.opacity(of: $0, t: t) }
        let firstWidth = old.fromWidth + (old.toWidth - old.fromWidth) * p

        // Last: the new line. Shared characters keep their piece, the rest are new.
        let m = measure(new)
        let keep = DialMorph.match(shown.map(\.char), m.chars)
        let kept = Set(keep.filter { $0 >= 0 })
        // How far each shared character sits from where it was: the offset that puts it back.
        var back = [Int: CGFloat]()   // keyed by old index
        for (j, i) in keep.enumerated() where i >= 0 { back[i] = firstX[i] - m.xs[j] }

        func nearest(_ count: Int, from: Int, _ test: (Int) -> Bool) -> Int? {
            guard count > 1 else { return nil }
            for d in 1..<count {
                for i in [from - d, from + d] where i >= 0 && i < count && test(i) { return i }
            }
            return nil
        }

        var pieces: [Piece] = []
        for (j, char) in m.chars.enumerated() {
            if keep[j] >= 0 {
                let i = keep[j]
                pieces.append(Piece(id: shown[i].id, char: char, x: m.xs[j], slide: back[i] ?? 0,
                                    fromOpacity: firstOpacity[i], isNew: false, leaving: false))
            } else {
                // A new character rides in with its nearest shared neighbour.
                let n = nearest(m.chars.count, from: j) { keep[$0] >= 0 }
                pieces.append(Piece(id: ids, char: char, x: m.xs[j], slide: n.flatMap { back[keep[$0]] } ?? 0,
                                    fromOpacity: 0, isNew: true, leaving: false))
                ids += 1
            }
        }
        // Leaving characters hold their spot, ride out with their nearest shared neighbour, and fade.
        for (i, piece) in shown.enumerated() where !kept.contains(i) {
            let n = nearest(shown.count, from: i) { kept.contains($0) }
            pieces.append(Piece(id: piece.id, char: piece.char, x: firstX[i], slide: n.flatMap { back[$0] } ?? 0,
                                fromOpacity: firstOpacity[i], isNew: false, leaving: true))
        }

        nextID = ids
        model = Model(text: new, pieces: pieces, fromWidth: firstWidth, toWidth: m.width, height: m.height)
        changedAt = now
        settled = false
    }
}
