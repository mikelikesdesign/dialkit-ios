import Combine

public final class DialPlayback: ObservableObject {
    public static let shared = DialPlayback()
    @Published public private(set) var speed: Double = 1
    public var label: String { speed == 1 ? "100%" : speed == 0.25 ? "25%" : "5%" }
    public func cycle() { speed = speed == 1 ? 0.25 : speed == 0.25 ? 0.05 : 1 }
    private init() {}
}
