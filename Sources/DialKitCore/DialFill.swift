import Foundation

private func scalar(_ text: String, percent: Double = 1) -> Double? {
    let value = text.hasSuffix("%") ? Double(text.dropLast()).map { $0 * percent / 100 } : Double(text)
    guard let value, value.isFinite else { return nil }
    return value
}

private func degrees(_ text: String) -> Double? {
    for (unit, factor) in [("deg", 1.0), ("turn", 360), ("rad", 180 / Double.pi)] where text.hasSuffix(unit) {
        if let angle = Double(text.dropLast(unit.count)), (angle * factor).isFinite { return angle * factor }
    }
    return nil
}

package struct DialRGBA: Equatable {
    package let red, green, blue, alpha: Double
    package let p3: Bool

    package init?(_ input: String) {
        let value = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
        p3 = value.hasPrefix("color(display-p3 ")
        if value == "transparent" {
            (red, green, blue, alpha) = (0, 0, 0, 0)
            return
        }
        if dialIsValidHexColor(value) {
            var digits = String(value.dropFirst())
            if digits.count <= 4 { digits = digits.map { "\($0)\($0)" }.joined() }
            if digits.count == 6 { digits += "FF" }
            guard let bits = UInt32(digits, radix: 16) else { return nil }
            func component(_ shift: Int) -> Double { Double((bits >> shift) & 255) / 255 }
            (red, green, blue, alpha) = (component(24), component(16), component(8), component(0))
            return
        }
        guard let open = value.firstIndex(of: "("), value.last == ")" else { return nil }
        let function = value[..<open]
        var args = value[value.index(after: open)...].dropLast().split { $0.isWhitespace || $0 == "," || $0 == "/" }.map(
            String.init)
        if p3 { args.removeFirst() }
        guard args.count == 3 || args.count == 4,
            let opacity = scalar(args.count == 4 ? args[3] : "1")
        else { return nil }
        alpha = clamp(opacity)
        switch function {
        case "rgb", "rgba", "color":
            guard function != "color" || p3 else { return nil }
            let scale = p3 ? 1.0 : 255
            guard let r = scalar(args[0], percent: scale), let g = scalar(args[1], percent: scale),
                let b = scalar(args[2], percent: scale)
            else { return nil }
            (red, green, blue) = (clamp(r / scale), clamp(g / scale), clamp(b / scale))
        case "hsl", "hsla":
            guard let h = degrees(args[0]) ?? scalar(args[0]), let s = scalar(args[1]), let l = scalar(args[2]) else {
                return nil
            }
            let hue = h.truncatingRemainder(dividingBy: 360) + 360
            func channel(_ n: Double) -> Double {
                let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
                return clamp(l) - clamp(s) * min(clamp(l), 1 - clamp(l)) * max(-1, min(k - 3, 9 - k, 1))
            }
            (red, green, blue) = (channel(0), channel(8), channel(4))
        case "oklch":
            guard let l = scalar(args[0]), let c = scalar(args[1], percent: 0.4),
                let h = degrees(args[2]) ?? scalar(args[2]), c >= 0
            else { return nil }
            let rgb = Self.rgb(lightness: clamp(l), chroma: c, hue: h)
            (red, green, blue) = (rgb.0, rgb.1, rgb.2)
        default: return nil
        }
    }

    // OKLab -> linear sRGB. Search along constant hue/lightness for the gamut boundary.
    private static func rgb(lightness l: Double, chroma: Double, hue: Double) -> (Double, Double, Double) {
        let radians = hue.truncatingRemainder(dividingBy: 360) * .pi / 180
        func linear(_ c: Double) -> (Double, Double, Double) {
            let a = c * cos(radians), b = c * sin(radians)
            let x = pow(l + 0.39633778 * a + 0.21580376 * b, 3)
            let y = pow(l - 0.10556135 * a - 0.06385417 * b, 3)
            let z = pow(l - 0.08948418 * a - 1.29148555 * b, 3)
            return (
                4.07674166 * x - 3.30771159 * y + 0.23096993 * z,
                -1.268438 * x + 2.6097574 * y - 0.3413194 * z,
                -0.00419609 * x - 0.70341861 * y + 1.7076147 * z
            )
        }
        var low = 0.0, high = min(chroma, 1), c = high
        for _ in 0..<16 {
            let (r, g, b) = linear(c)
            if min(r, g, b) >= 0 && max(r, g, b) <= 1 { low = c } else { high = c }
            if low == high { break }
            c = (low + high) / 2
        }
        func gamma(_ v: Double) -> Double { v < 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        let (r, g, b) = linear(low)
        return (gamma(r), gamma(g), gamma(b))
    }
}

public struct DialFill: Equatable {
    public enum Mode: String, CaseIterable { case solid, linear, radial, angular }
    public struct Stop: Equatable {
        public var color: String
        public var position: Double
        package init(_ color: String, _ position: Double) { self.color = color; self.position = position }
    }
    public package(set) var mode: Mode = .solid
    public package(set) var stops: [Stop] = []
    public package(set) var angle = 180.0
    public package(set) var center = CGPoint(x: 0.5, y: 0.5)
    public package(set) var ellipse = false

    public init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if DialRGBA(value) != nil { stops = [Stop(value, 0)]; return }
        guard let open = value.firstIndex(of: "("), value.last == ")" else { return nil }
        switch value[..<open].lowercased() {
        case "linear-gradient": mode = .linear
        case "radial-gradient": mode = .radial
        case "conic-gradient": mode = .angular; angle = 0
        default: return nil
        }
        var depth = 0, parts = [""]
        for character in value[value.index(after: open)...].dropLast() {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            guard depth >= 0 else { return nil }
            if character == "," && depth == 0 { parts.append("") } else { parts[parts.count - 1].append(character) }
        }
        guard depth == 0 else { return nil }
        parts = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if parseHeader(parts[0].lowercased()) { parts.removeFirst() }
        guard parts.count >= 2 else { return nil }
        var fixed = 0
        for (i, part) in parts.enumerated() {
            var color = part
            var position: Double?
            if let space = part.lastIndex(where: \.isWhitespace) {
                let token = String(part[part.index(after: space)...])
                if token.hasSuffix("%") {
                    position = scalar(token)
                } else if mode == .angular {
                    position = degrees(token).map { $0 / 360 }
                }
                if position != nil { color = String(part[..<space]).trimmingCharacters(in: .whitespaces) }
            }
            guard DialRGBA(color) != nil else { return nil }
            if i == 0 { position = position ?? 0 }
            if i == parts.count - 1 { position = position ?? 1 }
            stops.append(.init(color, position ?? 0))
            if let end = position {
                let start = stops[fixed].position
                guard (0...1).contains(end), end >= start else { return nil }
                for j in (fixed + 1)..<max(fixed + 1, i) {
                    stops[j].position = start + (end - start) * Double(j - fixed) / Double(i - fixed)
                }
                fixed = i
            }
        }
    }

    private mutating func parseHeader(_ header: String) -> Bool {
        if mode == .linear {
            let directions = [
                "to top": 0.0, "to right": 90, "to bottom": 180, "to left": 270,
                "to top right": 45, "to bottom right": 135, "to bottom left": 225, "to top left": 315,
            ]
            guard let value = directions[header] ?? degrees(header) else { return false }
            angle = value
            return true
        }
        var words = header.split(separator: " ").map(String.init)
        if mode == .angular, words.first == "from", words.count >= 2, let d = degrees(words[1]) {
            angle = d
            words.removeFirst(2)
        } else if mode == .radial, words.first == "circle" || words.first == "ellipse" {
            ellipse = words.removeFirst() == "ellipse"
        }
        if words.isEmpty { return !header.isEmpty }
        guard words.removeFirst() == "at", (1...2).contains(words.count) else { return false }
        if words.count == 1 { words.append("center") }
        if ["top", "bottom"].contains(words[0]) || ["left", "right"].contains(words[1]) { words.reverse() }
        func coordinate(_ token: String, _ lower: String, _ upper: String) -> Double? {
            if token == lower { return 0 }
            if token == upper { return 1 }
            if token == "center" { return 0.5 }
            return token.hasSuffix("%") ? scalar(token) : nil
        }
        guard let x = coordinate(words[0], "left", "right"), let y = coordinate(words[1], "top", "bottom") else {
            return false
        }
        center = CGPoint(x: x, y: y)
        return true
    }

    public var css: String {
        func format(_ number: Double) -> String {
            number.formatted(
                .number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...4)))
        }
        let location = "at \(format(center.x * 100))% \(format(center.y * 100))%"
        let start: String
        switch mode {
        case .solid: return stops[0].color
        case .linear: start = "linear-gradient(\(format(angle))deg"
        case .radial: start = "radial-gradient(\(ellipse ? "ellipse" : "circle") \(location)"
        case .angular: start = "conic-gradient(from \(format(angle))deg \(location)"
        }
        return start + stops.map { ", \($0.color) \(format($0.position * 100))%" }.joined() + ")"
    }

    func randomized() -> String {
        var result = self
        let colors = ["#FFB19A", "#7AD8EC", "#BDB0FB", "#FBC165", "#283568", "#DA6979"].shuffled()
        for i in stops.indices { result.stops[i].color = colors[i % colors.count] }
        result.angle = .random(in: 0...360)
        return result.css
    }
}
