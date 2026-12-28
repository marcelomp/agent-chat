import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
public final class AudioLevelSimulator {
    public private(set) var level: CGFloat = 0

    private let interval: Duration

    public init(interval: Duration = .milliseconds(120)) {
        self.interval = interval
    }

    public func run() async {
        let clock = ContinuousClock()
        let start = clock.now
        let totalDuration = Duration.seconds(6)

        while !Task.isCancelled {
            let elapsed = start.duration(to: clock.now)
            if elapsed >= totalDuration {
                break
            }
            level = level(at: elapsed)
            try? await Task.sleep(for: interval)
        }
        level = 0
    }

    private func level(at elapsed: Duration) -> CGFloat {
        let seconds = Double(elapsed.components.seconds)
            + Double(elapsed.components.attoseconds) / 1e18

        switch seconds {
        case ..<1.5:
            return CGFloat.random(in: 0.14...0.26)
        case ..<4.5:
            return CGFloat.random(in: 0.72...0.96)
        default:
            return CGFloat.random(in: 0.14...0.26)
        }
    }
}
