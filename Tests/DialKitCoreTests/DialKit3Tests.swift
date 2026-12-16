import Combine
import XCTest
@testable import DialKitCore

@MainActor
final class DialKit3Tests: XCTestCase {
    struct Model: Codable, Equatable {
        var band = [80.0, 20.0]
        var vector = [1.0, 2.0, 3.0]
        var angle = -15.0
        var count = 2
        var seed = 9
        var anchor = "center"
        var pad = CGPoint.zero
        var path = ""
        var progress = 0.25
        var text = "Card"
        var image = ""
        var fill = "#09FA"
        var transition = DialTransition.spring(.time(duration: 0.3, bounce: 0.2))
    }

    private var controls: [DialControl<Model>] {
        [
            .group(
                "layout",
                children: [
                    .range("band", keyPath: \.band, step: 5),
                    .vector("vector", keyPath: \.vector, axes: [.init(-2...2, step: 0.5)], linked: true),
                    .angle("angle", keyPath: \.angle, step: 5),
                    .stepper("count", keyPath: \.count, range: 0...8, step: 2),
                    .anchor("anchor", keyPath: \.anchor),
                    .pad("pad", keyPath: \.pad),
                ]),
            .seed("seed", keyPath: \.seed, range: 1...10),
            .path("path", keyPath: \.path),
            .progress("progress", keyPath: \.progress),
            .monitor("clock") {
                XCTFail("A monitor must not sample outside the view"); return 0
            },
            .text("text", keyPath: \.text),
            .image("image", keyPath: \.image),
            .color("fill", keyPath: \.fill),
            .transition("transition", keyPath: \.transition),
        ]
    }

    private func make() -> DialPanelState<Model> { .init(name: "Card", initial: .init(), controls: controls) }

    func testControllerNormalizesNestedBatchAndIgnoresInvalidValues() {
        let panel = make()
        XCTAssertEqual(panel.values.angle, 345)
        XCTAssertEqual(panel.values.band, [20, 80])
        var events = 0
        let observer = panel.$values.dropFirst().sink { _ in events += 1 }
        panel.setValues([
            "layout": [
                "angle": 358.0, "band": [66.0, -8.0], "count": 12,
                "vector": [2.1, -0.333, 0.0], "pad": CGPoint(x: 2, y: -0.342),
            ],
            "seed": -12, "progress": 1.4,
        ])
        XCTAssertEqual(events, 1)
        XCTAssertEqual(panel.values.angle, 0)
        XCTAssertEqual(panel.values.band, [0, 65])
        XCTAssertEqual(panel.values.vector, [2, -0.33, 0])
        XCTAssertEqual(panel.values.count, 8)
        XCTAssertEqual(panel.values.seed, 1)
        XCTAssertEqual(panel.values.pad, CGPoint(x: 1, y: -0.34))
        XCTAssertEqual(panel.values.progress, 1)
        panel.setValues([
            "layout.angle": Double.nan, "layout.anchor": "middle", "layout.vector": [0.0, 0.0],
            "layout.band": [Double.infinity, 1.0], "path": "M1 1 Z", "seed": false, "clock": 1,
        ])
        XCTAssertEqual(events, 1)
        XCTAssertFalse(panel.copyInstructionText().contains("clock"))
        XCTAssertFalse(panel.sourceEdits().contains { $0.key == "clock" })
        observer.cancel()
    }

    func testInferredSliderKeepsItsOriginalBoundsAndAcceptsIntegerLiterals() throws {
        var model = Model()
        model.angle = 4.5
        let panel = DialPanelState(name: "Inferred", initial: model, controls: [.slider("angle", keyPath: \.angle)])
        panel.setValue("angle", 8)
        XCTAssertEqual(panel.values.angle, 8)
        panel.setValue("angle", 100)
        XCTAssertEqual(panel.values.angle, 13.5)
        guard case let .slider(slider) = panel.resolvedControls()[0].kind else { return XCTFail() }
        XCTAssertEqual(slider.range, 0...13.5)
        XCTAssertEqual(slider.step, 0.1)
    }

    func testUploadedImagesAreSeparatedFromOtherSourceEdits() {
        let state = make()
        state.setValue("image", "data:image/png;base64,AAAA")
        state.setValue("text", "other")
        XCTAssertEqual(state.sourceEdits().filter(\.containsImageData).map(\.key), ["image"])
        XCTAssertEqual(state.sourceEdits().filter { !$0.containsImageData }.map(\.key), ["text"])
    }

    func testLinkedVectorProportionAndZeroFallback() {
        XCTAssertEqual(dialLinkedVector([2, 4, 8], index: 0, value: 3, linked: true), [3, 6, 12])
        XCTAssertEqual(dialLinkedVector([2, 0, -3, 4], index: 1, value: 3, linked: true), [5, 3, 0, 7])
        XCTAssertEqual(dialLinkedVector([2, 3], index: 0, value: 4, linked: false), [4, 3])
    }

    func testLockedControlsBlockGesturesAndToolsButAllowExplicitWrites() throws {
        let panel = make()
        panel.newVersion()
        let id = try XCTUnwrap(panel.activePresetID)
        panel.setLocked(true, for: "layout.angle")
        guard case .group(let group) = panel.resolvedControls()[0].kind,
            case .angle(_, let dial) = group.children[2].kind
        else { return XCTFail() }
        dial.set(50)
        XCTAssertEqual(panel.values.angle, 345)
        panel.setValues(["layout.angle": 52.0, "layout.count": 6, "progress": 0.77, "image": "photo", "text": "Hi"])
        panel.reset(in: "layout")
        XCTAssertEqual(panel.values.angle, 50)
        XCTAssertEqual(panel.values.count, 2)
        let path = panel.values.path
        for _ in 0..<8 {
            panel.randomize()
            XCTAssertEqual(panel.values.angle, 50)
            XCTAssertEqual(panel.values.progress, 0.77)
            XCTAssertEqual(panel.values.text, "Hi")
            XCTAssertEqual(panel.values.image, "photo")
            XCTAssertEqual(panel.values.path, path)
            XCTAssertTrue((1...10).contains(panel.values.seed))
            XCTAssertEqual(panel.values.count % 2, 0)
        }
        XCTAssertEqual(panel.activePresetID, id)
        panel.setLocked(true, for: "transition.bounce")
        panel.values.transition = .spring(.time(duration: 0.75, bounce: 0.65))
        panel.reset()
        XCTAssertEqual(panel.values.transition, .spring(.time(duration: 0.3, bounce: 0.65)))
        panel.resetValues()
        XCTAssertNil(panel.activePresetID)
        XCTAssertEqual(panel.values.angle, 345)
    }

    func testNewVersionMovesDraftAndRestoresPriorThumbnail() throws {
        let panel = make()
        panel.setThumbnail(Data([1]), for: nil)
        panel.setValue("text", "draft")
        panel.setThumbnail(Data([2]), for: nil)
        XCTAssertTrue(panel.hasEdits)
        XCTAssertTrue(panel.newVersion(named: "Card"))
        let v2 = try XCTUnwrap(panel.activePresetID)
        XCTAssertEqual(panel.thumbnail(for: nil), Data([1]))
        XCTAssertEqual(panel.thumbnail(for: v2), Data([2]))
        XCTAssertFalse(panel.hasEdits)
        panel.setValue("text", "revised")
        panel.clearActivePreset()
        XCTAssertEqual(panel.values.text, "Card")
        panel.loadPreset(id: v2)
        XCTAssertEqual(panel.values.text, "revised")
        panel.newVersion(named: "Card")
        let v3 = try XCTUnwrap(panel.activePresetID)
        XCTAssertEqual(panel.presets.map(\.name), ["Card", "Card 2"])
        panel.renameVersion(id: nil, name: "Card")
        XCTAssertEqual(panel.baseVersionName, "Card 3")
        panel.deletePreset(id: v3)
        XCTAssertEqual(panel.activePresetID, v2)
    }

    func testReconcileDefaultsOnConfigureAndArchiveReload() throws {
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let storage = DialVersionStorage<Model>(key, defaults: defaults, supportDirectory: nil)
        let a = DialPanelState(name: "A", initial: Model(), controls: controls, versionStorage: storage)
        a.newVersion()
        a.setValue("text", "tuned")
        var changed = Model()
        changed.text = "new"
        changed.count = 6
        a.configure(initial: changed, controls: controls)
        XCTAssertEqual(a.values.text, "tuned")
        XCTAssertEqual(a.values.count, 6)
        changed.count = 8
        let b = DialPanelState(name: "A", initial: changed, controls: controls, versionStorage: storage)
        XCTAssertEqual(b.values.count, 8)
        XCTAssertEqual(b.values.text, "tuned")
        b.clearActivePreset()
        XCTAssertEqual(b.values.text, "new")
        XCTAssertTrue(b.sourceEdits().isEmpty)
    }

    func testFillsAndSolidOnlyValidation() throws {
        let gradient = try XCTUnwrap(DialFill("linear-gradient(to right, #F00, rgb(0, 30, 255), #1234 80%, transparent)"))
        XCTAssertEqual(gradient.angle, 90)
        XCTAssertEqual(gradient.stops.map(\.position), [0, 0.4, 0.8, 1])
        XCTAssertEqual(DialFill(gradient.css), gradient)
        let radial = try XCTUnwrap(
            DialFill("radial-gradient(ellipse at top left, hsl(60 100% 50%), oklch(0.7 0.2 145 / 0.8))"))
        XCTAssertEqual(radial.center, .zero)
        XCTAssertTrue(radial.ellipse)
        let angular = try XCTUnwrap(
            DialFill("conic-gradient(from 0.5turn at 25% 60%, color(display-p3 1 0.4 0.2), #fff 90deg, #000)"))
        XCTAssertEqual(angular.stops[1].position, 0.25)
        XCTAssertEqual(angular.angle, 180)
        XCTAssertEqual(DialFill(angular.css), angular)
        for invalid in ["linear-gradient(#FFF)", "linear-gradient(#123 80%, #456 20%)", "red", "var(--x)", "#12345"] {
            XCTAssertNil(DialFill(invalid))
        }
        let panel = DialPanelState(
            name: "Solid", initial: Model(), controls: [.color("fill", keyPath: \.fill, allowGradient: false)])
        panel.setValue("fill", gradient.css)
        XCTAssertEqual(panel.values.fill, "#09FA")
    }

    func testPathValidationAndEditing() throws {
        var curve = try XCTUnwrap(DialPath("M0 0C1,2 2,3 3,4 4,5 6,7 8,9"))
        XCTAssertEqual(curve.points.count, 7)
        XCTAssertEqual(curve.point(at: 1), CGPoint(x: 8, y: 9))
        let mid = curve.point(at: 0.25)
        curve.insert(at: 0.25)
        XCTAssertEqual(curve.points[3], mid)
        let old = curve.points[2]
        curve.move(3, to: .init(x: mid.x + 5, y: mid.y), linked: true)
        XCTAssertEqual(curve.points[2].x, old.x + 5)
        curve.remove(3)
        XCTAssertEqual(curve.points.count, 7)
        XCTAssertNotNil(DialPath(curve.svg))
        for invalid in ["M0 0", "m0 0 C1 2 3 4 5 6", "M0 0L10 10", "M0 0C1 2 3 4 5 6Z", "M1 2 C3 4"] {
            XCTAssertNil(DialPath(invalid))
        }
    }

    func testTimelineDurationUsesTransitionUnlessExplicitlyOverridden() {
        let ease = DialTransition.easing(duration: 1.2, bezier: .standard)
        var clip = DialClip(transition: ease)
        XCTAssertEqual(clip.length, 1.2)
        clip.resize(to: 2.4)
        XCTAssertEqual(clip.transition.timelineDuration, 2.4)
        XCTAssertEqual(DialClip(duration: 3, transition: ease).length, 3)
        XCTAssertEqual(DialClip(transition: .spring(.time(duration: 0.7, bounce: 0.1))).length, 0.7)
    }

    func testTimelineSequencesTracksSpeedAndLoopPhase() throws {
        let linear = DialTransition.easing(duration: 1, bezier: .init(x1: 0, y1: 0, x2: 1, y2: 1))
        let clip = DialClip(
            at: 0.5, from: ["x": 0, "y": 1], transition: linear,
            steps: [
                DialStep(duration: 1, to: ["x": 10]), DialStep(duration: 2, to: ["y": 5]),
            ])
        XCTAssertFalse(clip.sample(at: 0).started)
        XCTAssertEqual(clip.length, 3)
        let sample = clip.sample(at: 2.5)
        XCTAssertEqual(sample.step, 1)
        XCTAssertEqual(sample.current["x"], 10)
        XCTAssertEqual(try XCTUnwrap(sample.current["y"]), 3, accuracy: 0.0001)
        let tracks = DialClip(
            transition: linear, loop: true,
            props: [
                "x": .init(from: 0, to: 1, duration: 1), "y": .init(delay: 0.5, from: 0, to: 10, duration: 2),
            ])
        let timeline = DialTimelineState(
            name: "Study", clips: ["float": tracks], duration: 3, loopFrom: 1.5, autoplay: false)
        XCTAssertFalse(DialStore.shared.panels.contains { $0.id == timeline.panel.id })
        let speed = DialPlayback.shared
        defer { while speed.speed != 1 { speed.cycle() } }
        speed.cycle()
        timeline.advance(5)
        XCTAssertEqual(timeline.time, 1.25)
        XCTAssertEqual(try XCTUnwrap(timeline["float"]?.current["x"]), 0.25, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(timeline["float"]?.current["y"]), 3.75, accuracy: 0.0001)
        timeline.advance(8)
        XCTAssertEqual(timeline.time, 1.75)
        XCTAssertEqual(try XCTUnwrap(timeline["float"]?.current["x"]), 0.25, accuracy: 0.0001)
        timeline.seek(1.75)
        XCTAssertEqual(try XCTUnwrap(timeline["float"]?.current["x"]), 0.75, accuracy: 0.0001)
    }
}
