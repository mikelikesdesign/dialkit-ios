import DialKitCore
import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct DialImageRow: View {
    let title: String
    let options: [DialOption]
    @Binding var value: String
    @State private var importing = false
    @State private var uploads: [DialOption] = []
    @State private var failed = false
    @State private var preview: Image?
    @Environment(\.dialMeasuring) private var measuring

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let preview {
                preview.resizable().scaledToFill().frame(width: 32, height: 32).clipShape(.rect(cornerRadius: 5))
            }
            Menu {
                ForEach(options + uploads) { option in Button(option.label) { value = option.value } }
                Button("Choose image…") { importing = true }
                if !value.isEmpty { Button("Remove", role: .destructive) { value = "" } }
            } label: {
                Text((options + uploads).first { $0.value == value }?.label ?? (value.isEmpty ? "Choose image" : "Image"))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .frame(minHeight: 44).dialRow()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            if case let .success(url) = result { load(url) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            load(url)
            return true
        }
        .alert("Choose a valid image up to 10 MB", isPresented: $failed) { Button("OK") {} }
        .task(id: value) {
            guard !measuring else { return }
            preview = nil
            if value.hasPrefix("data:image/"), let comma = value.firstIndex(of: ","),
                let data = Data(base64Encoded: String(value[value.index(after: comma)...])),
                let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 128,
                    ] as CFDictionary)
            {
                preview = Image(decorative: image, scale: 1)
            }
        }
    }

    private func load(_ url: URL) {
        Task {
            let dataURL = await Task.detached(priority: .userInitiated) { () -> String? in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let limit = 10 * 1024 * 1024
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit,
                    let data = try? Data(contentsOf: url), data.count <= limit,
                    let source = CGImageSourceCreateWithData(data as CFData, nil),
                    CGImageSourceGetCount(source) > 0, let type = CGImageSourceGetType(source),
                    let mime = UTType(type as String)?.preferredMIMEType, mime.hasPrefix("image/")
                else { return nil }
                return "data:\(mime);base64," + data.base64EncodedString()
            }.value
            guard let dataURL else { failed = true; return }
            if !uploads.contains(where: { $0.value == dataURL }) {
                uploads.append(.init(dataURL, label: url.lastPathComponent))
            }
            value = dataURL
        }
    }
}

struct DialPathRow: View {
    let title: String
    let size: CGSize
    @Binding var value: String
    @State private var drawing = false
    @State private var linked = true
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Button {
                    linked.toggle()
                } label: {
                    Image(systemName: "link").opacity(linked ? 1 : 0.35).frame(width: 32, height: 34)
                }.accessibilityLabel("Link tangents")
                Picker("Tool", selection: $drawing) {
                    Text("Edit").tag(false)
                    Text("Draw").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 126)
            }
            DialPathCanvas(value: $value, size: size, drawing: $drawing, linked: linked)
                .frame(height: min(260, max(100, 300 * size.height / size.width)))
                .padding(.bottom, 10)
        }.dialRow()
    }
}

/// Overlay this on artwork with a matching view box to edit the model in place.
public struct DialPathCanvas: View {
    @Binding private var value: String
    private let size: CGSize
    @Binding private var drawing: Bool
    private let linked: Bool
    @State private var samples: [CGPoint] = []
    @State private var selected: Int?

    public init(
        value: Binding<String>, size: CGSize = .init(width: 270, height: 134),
        drawing: Binding<Bool> = .constant(false), linked: Bool = true
    ) {
        _value = value
        self.size = size
        _drawing = drawing
        self.linked = linked
    }

    var path: DialPath { DialPath(value) ?? .standard(size: size) }

    public var body: some View {
        GeometryReader { proxy in
            let sx = max(0.001, proxy.size.width / max(1, size.width))
            let sy = max(0.001, proxy.size.height / max(1, size.height))
            let model = path
            let points = model.points.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
            Canvas { context, _ in
                if !samples.isEmpty {
                    var stroke = Path()
                    stroke.addLines(samples)
                    context.stroke(stroke, with: .color(.primary), lineWidth: 2)
                    return
                }
                var curve = Path()
                curve.move(to: points[0])
                for i in stride(from: 3, to: points.count, by: 3) {
                    curve.addCurve(to: points[i], control1: points[i - 2], control2: points[i - 1])
                    var handles = Path()
                    handles.addLines([points[i - 3], points[i - 2]])
                    handles.move(to: points[i - 1]); handles.addLine(to: points[i])
                    if !drawing { context.stroke(handles, with: .color(.secondary), lineWidth: 1) }
                }
                context.stroke(curve, with: .color(.primary), lineWidth: 2)
                if !drawing {
                    for (i, p) in points.enumerated() {
                        let r = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
                        let shape = i % 3 == 0 ? Path(roundedRect: r, cornerRadius: 2) : Path(ellipseIn: r)
                        context.fill(shape, with: .color(.primary))
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { p in
                guard !drawing, let i = nearest(p, points), i % 3 == 0 else { return }
                var next = model
                next.remove(i)
                value = next.svg
            }
            .onTapGesture { p in
                guard !drawing, nearest(p, points) == nil else { return }
                var best = 14.0, t = 0.0
                for i in 1..<200 {
                    let fraction = Double(i) / 200
                    let q = model.point(at: fraction)
                    let d = hypot(q.x * sx - p.x, q.y * sy - p.y)
                    if d < best { best = d; t = fraction }
                }
                if t > 0 {
                    var next = model
                    next.insert(at: t)
                    value = next.svg
                }
            }
            .gesture(
                DragGesture(minimumDistance: 2).onChanged { gesture in
                    let p = gesture.location
                    if drawing {
                        let last = samples.last ?? gesture.startLocation
                        if samples.isEmpty { samples = [last] }
                        if hypot(last.x - p.x, last.y - p.y) >= 12 { samples.append(p) }
                    } else if let i = selected ?? nearest(gesture.startLocation, points) {
                        selected = i
                        var next = model
                        next.move(i, to: .init(x: p.x / sx, y: p.y / sy), linked: linked)
                        value = next.svg
                    }
                }.onEnded { gesture in
                    if drawing {
                        samples.append(gesture.location)
                        if let new = DialPath.stroke(samples.map { CGPoint(x: $0.x / sx, y: $0.y / sy) }) {
                            value = new.svg
                        }
                        drawing = false
                    }
                    samples = []
                    selected = nil
                })
        }
    }

    private func nearest(_ point: CGPoint, _ points: [CGPoint]) -> Int? {
        var best = 18.0, result: Int?
        for (i, p) in points.enumerated() {
            let d = hypot(p.x - point.x, p.y - point.y)
            if d < best { best = d; result = i }
        }
        return result
    }
}
