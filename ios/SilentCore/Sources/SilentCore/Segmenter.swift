import Foundation

/// Cuts the motion stream into takes, in one of two ways:
/// - Holding the button: from 0.3 s before the press to 0.3 s after the release.
/// - Hands-free: from the moment the jaw moves clearly more than at rest until it has been still for 0.6 s.
///   pc/tools/handsfree_reference.py is the same logic in Python; the tests compare both.
final class Segmenter {
    enum Source { case button, handsFree }

    static let pad = 0.3
    static let minHold = 0.25
    static let maxHold = 10.0

    static let smoothing = 0.25
    static let warmup = 0.5
    static let calibration = 2.0
    static let startRatio = 1.5
    static let endRatio = 1.3
    static let attack = 0.12
    static let hangover = 0.6
    static let tail = 0.3
    static let preRoll = 0.5
    static let minActive = 1.0
    static let maxLength = 7.5
    static let minFloor = 0.01

    var onSegment: (([Sample], Source) -> Void)?

    /// Listen without the button.
    var handsFree = false {
        didSet { if handsFree != oldValue { auto = nil; above = 0 } }
    }

    /// Movement at rest; nil while it still has to be measured (2 s of keeping still).
    private(set) var restLevel: Double?
    private(set) var level = 0.0
    var isCapturing: Bool { held != nil || auto != nil }
    var isMeasuringRest: Bool { restLevel == nil }
    /// 1 = at rest, 1.5 and more = speaking.
    var activity: Double { restLevel.map { level / $0 } ?? 0 }

    private struct Capture {
        var samples: [Sample]
        var start: Double
        var below = 0.0
        var releasedAt: Double?
    }

    private static let highpass = Preprocess.Highpass(hz: 1.5)
    private var z1 = [0.0, 0.0, 0.0]
    private var z2 = [0.0, 0.0, 0.0]
    private var lastT: Double?
    private var warm = 0.0
    private var calibrationLevels: [Double] = []
    private var calibrationTime = 0.0
    private var above = 0.0
    private var recent: [Sample] = []
    private var held: Capture?
    private var auto: Capture?

    /// Forget everything in progress (AirPods gone, app left). The resting level stays.
    func reset() {
        z1 = [0, 0, 0]
        z2 = [0, 0, 0]
        level = 0
        lastT = nil
        warm = 0
        calibrationLevels = []
        calibrationTime = 0
        above = 0
        recent = []
        held = nil
        auto = nil
    }

    /// Measure the resting level again.
    func measureRest() {
        restLevel = nil
        calibrationLevels = []
        calibrationTime = 0
        above = 0
        auto = nil
    }

    // MARK: Button

    func press() {
        guard held == nil else { return }
        auto = nil
        above = 0
        let now = lastT ?? 0
        held = Capture(samples: recent.filter { $0.t >= now - Self.pad }, start: now)
    }

    func release() {
        guard held != nil, held?.releasedAt == nil else { return }
        let now = lastT ?? 0
        if now - held!.start < Self.minHold {
            held = nil  // a tap, not a take
        } else {
            held!.releasedAt = now
        }
    }

    // MARK: Stream

    func feed(_ s: Sample) {
        if let last = lastT, !(s.t > last && s.t - last <= 0.5) { reset() }
        let dt = lastT.map { min(s.t - $0, 0.1) } ?? 0.02
        lastT = s.t
        updateLevel(s, dt)
        recent.append(s)
        if let first = recent.firstIndex(where: { $0.t >= s.t - Self.preRoll }), first > 0 {
            recent.removeFirst(first)
        }
        if held != nil {
            feedHeld(s)
            return
        }
        if warm < Self.warmup {
            warm += dt
            return
        }
        guard let rest = restLevel else {
            calibrationLevels.append(level)
            calibrationTime += dt
            if calibrationTime >= Self.calibration {
                restLevel = max(median(calibrationLevels) ?? 0, Self.minFloor)
                calibrationLevels = []
                calibrationTime = 0
            }
            return
        }
        if auto != nil {
            feedAuto(s, dt, ratio: level / rest)
            return
        }
        if level / rest > Self.startRatio {
            above += dt
        } else {
            above = 0
            restLevel = max(rest + (level - rest) * dt / 10, Self.minFloor)
        }
        if handsFree, above >= Self.attack {
            auto = Capture(samples: recent, start: s.t)
        }
    }

    private func updateLevel(_ s: Sample, _ dt: Double) {
        let f = Self.highpass
        let x = [s.rx, s.ry, s.rz]
        var sum = 0.0
        for c in 0..<3 {
            let y = f.b0 * x[c] + z1[c]
            z1[c] = f.b1 * x[c] + z2[c] - f.a1 * y
            z2[c] = f.b2 * x[c] - f.a2 * y
            sum += y * y
        }
        level += (sum.squareRoot() - level) * (1 - exp(-dt / Self.smoothing))
    }

    private func feedHeld(_ s: Sample) {
        held!.samples.append(s)
        let capture = held!
        let done = capture.releasedAt.map { s.t >= $0 + Self.pad } ?? (s.t - capture.start > Self.maxHold)
        guard done else { return }
        held = nil
        finish(capture.samples, .button)
    }

    private func feedAuto(_ s: Sample, _ dt: Double, ratio: Double) {
        auto!.samples.append(s)
        auto!.below = ratio < Self.endRatio ? auto!.below + dt : 0
        let capture = auto!
        let length = s.t - capture.start
        let quiet = capture.below >= Self.hangover, tooLong = length > Self.maxLength
        guard quiet || tooLong else { return }
        auto = nil
        above = 0
        if tooLong {
            measureRest()  // the resting level was measured too low
        } else if length - capture.below >= Self.minActive {
            let end = s.t - (Self.hangover - Self.tail)
            finish(capture.samples.filter { $0.t <= end }, .handsFree)
        }
    }

    private func finish(_ samples: [Sample], _ source: Source) {
        guard samples.count >= 4, samples.last!.t - samples.first!.t >= 0.15 else { return }
        onSegment?(samples, source)
    }
}
