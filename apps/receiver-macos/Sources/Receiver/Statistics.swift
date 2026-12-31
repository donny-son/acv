import Foundation
import QuartzCore

final class Statistics {
    private let lock = NSLock()
    private var start = CACurrentMediaTime()
    private var bytes = 0, received = 0, presented = 0
    private var delay = 0.0
    private var rgb = false
    private var audio = false
    private var lastFrame: Double?

    var format: String { lock.withLock { rgb ? "RGB 4:4:4" : "YUV 4:2:2" } }

    func frame(_ stream: VideoStream) {
        lock.withLock {
            bytes += stream.videoBytes
            received += 1
            rgb = stream.rgb
            lastFrame = stream.headerTime
        }
    }

    func sound(_ count: Int) {
        lock.withLock { audio = true; bytes += count + 64 }
    }

    func track(_ drawable: CAMetalDrawable) {
        guard let header = lock.withLock({ () -> Double? in
            defer { lastFrame = nil }
            return lastFrame
        }) else { return }
        drawable.addPresentedHandler { [weak self] frame in
            guard let self, frame.presentedTime >= header else { return }
            self.lock.withLock {
                self.presented += 1
                self.delay += frame.presentedTime - header
            }
        }
    }

    func sample() -> String {
        lock.withLock {
            let now = CACurrentMediaTime()
            let duration = max(0.001, now - start)
            defer {
                start = now
                received = 0
                presented = 0
                bytes = 0
                delay = 0
                audio = false
            }
            let latency = presented == 0 ? "—" : String(format: "%.1f ms", locale: Locale.current, 1000 * delay / Double(presented))
            let rates = String(format: String(localized: "%.0f in · %.0f shown fps   %.2f Gb/s"), locale: Locale.current,
                              Double(received)/duration, Double(presented)/duration, Double(bytes)*8e-9/duration)
            return "  5K   " + (rgb ? "RGB 4:4:4" : "YUV 4:2:2") + "   " + rates +
                "   " + String(localized: "RX → screen") + " " + latency + (audio ? "   " + String(localized: "Stereo") + "  " : "  ")
        }
    }
}
