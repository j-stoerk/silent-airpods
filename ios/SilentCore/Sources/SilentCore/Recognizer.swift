import Foundation

// Silent-speech recognizer for AirPods motion: a Swift port of pc/silentpods/recognizer.py, which itself ports
// Spiro-12/silent-speech's DTW + kNN model (MIT). RecognizerTests compares it with the Python results.
//
//   1. Mirror a right-AirPod take into the left AirPod's frame.
//   2. Put the readings on a 50 Hz grid, high-pass them at 1 Hz (forward and backward), stretch to 96 points.
//   3. Normalise each take on its own (mean 0, spread 1).
//   4. Compare with every training take (DTW); the 3 closest vote. "unknown" and "stillness" compete too.

/// The "mouth closed, say nothing" class.
let noneWord = "none"

/// One AirPods reading: user acceleration (g), rotation rate (rad/s), attitude (rad).
struct Sample: Equatable, Sendable {
    var t: Double
    var ax = 0.0, ay = 0.0, az = 0.0
    var rx = 0.0, ry = 0.0, rz = 0.0
    var pitch = 0.0, roll = 0.0, yaw = 0.0
}

/// Stored as a plain list of 10 numbers, the same as the PC version's takes.json.
extension Sample: Codable {
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var v: [Double] = []
        while !c.isAtEnd, v.count < 10 { v.append(try c.decode(Double.self)) }
        guard v.count == 10 else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "A reading needs 10 numbers.")
        }
        self.init(t: v[0], ax: v[1], ay: v[2], az: v[3], rx: v[4], ry: v[5], rz: v[6],
                  pitch: v[7], roll: v[8], yaw: v[9])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        for v in [t, ax, ay, az, rx, ry, rz, pitch, roll, yaw] { try c.encode(v) }
    }
}

/// One recording of a phrase (or of a closed mouth).
struct Take: Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var word: String
    var loc = ""  // "left" / "right": the AirPod that sent the motion, "" = unknown
    var created = Date().timeIntervalSince1970
    var samples: [Sample]

    var duration: Double { (samples.last?.t ?? 0) - (samples.first?.t ?? 0) }
}

extension Take: Codable {
    private enum Key: String, CodingKey { case id, word, loc, created, samples }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        word = try c.decode(String.self, forKey: .word)
        loc = try c.decodeIfPresent(String.self, forKey: .loc) ?? ""
        created = try c.decodeIfPresent(Double.self, forKey: .created) ?? 0
        samples = try c.decode([Sample].self, forKey: .samples)
    }
}

// MARK: - Preprocessing

enum Preprocess {
    static let length = 96
    static let channels = 6
    static let gridHz = 50.0
    /// Turns a right-AirPod take into the left AirPod's frame: rotation x y z, acceleration x y z.
    private static let mirror = [1.0, -1.0, -1.0, -1.0, 1.0, 1.0]

    struct Highpass: Sendable {
        let b0, b1, b2, a1, a2: Double

        /// 2nd-order Butterworth high-pass.
        init(hz: Double, rate: Double = Preprocess.gridHz) {
            let k = tan(Double.pi * hz / rate), k2 = k * k
            let norm = 1 / (1 + 2.0.squareRoot() * k + k2)
            b0 = norm
            b1 = -2 * norm
            b2 = norm
            a1 = 2 * (k2 - 1) * norm
            a2 = (1 - 2.0.squareRoot() * k + k2) * norm
        }

        /// Start state for a constant input of 1 (scipy's lfilter_zi).
        var steady: (Double, Double) {
            // Solve [[1 + a1, -1], [a2, 1]] * z = [b1 - a1*b0, b2 - a2*b0]
            let r0 = b1 - a1 * b0, r1 = b2 - a2 * b0
            let det = (1 + a1) + a2
            return ((r0 + r1) / det, ((1 + a1) * r1 - a2 * r0) / det)
        }

        func run(_ x: [Double]) -> [Double] {
            guard let first = x.first else { return [] }
            let zi = steady
            var z1 = zi.0 * first, z2 = zi.1 * first
            return x.map { xi in
                let yi = b0 * xi + z1
                z1 = b1 * xi + z2 - a1 * yi
                z2 = b2 * xi - a2 * yi
                return yi
            }
        }

        /// Forward and backward, with the ends mirrored (scipy's filtfilt with odd padding).
        func runBothWays(_ x: [Double]) -> [Double] {
            let n = x.count
            guard n > 1 else { return x }
            let e = min(9, n - 1)
            var ext: [Double] = []
            ext.reserveCapacity(n + 2 * e)
            for i in stride(from: e, through: 1, by: -1) { ext.append(2 * x[0] - x[i]) }
            ext += x
            for i in 1...e { ext.append(2 * x[n - 1] - x[n - 1 - i]) }
            let forward = Array(run(ext).reversed())
            let both = Array(run(forward).reversed())
            return Array(both[e..<(e + n)])
        }
    }

    private static let highpass = Highpass(hz: 1.0)

    /// Value of the line through (xs, ys) at each of the ascending `at` positions; flat beyond the ends.
    static func interpolate(_ at: [Double], _ xs: [Double], _ ys: [Double]) -> [Double] {
        var j = 0
        return at.map { x in
            if x <= xs[0] { return ys[0] }
            if x >= xs[xs.count - 1] { return ys[ys.count - 1] }
            while j + 1 < xs.count - 1, xs[j + 1] <= x { j += 1 }
            return ys[j] + (ys[j + 1] - ys[j]) / (xs[j + 1] - xs[j]) * (x - xs[j])
        }
    }

    /// The take as 96 points x 6 channels, row after row. nil when there is nothing to work with.
    static func raw(_ samples: [Sample], loc: String) -> [Double]? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.enumerated()
            .sorted { $0.element.t != $1.element.t ? $0.element.t < $1.element.t : $0.offset < $1.offset }
            .map { $0.element }
        var t: [Double] = []
        var columns = [[Double]](repeating: [], count: channels)
        for s in sorted where t.last.map({ s.t > $0 }) ?? true {
            t.append(s.t)
            let row = [s.rx, s.ry, s.rz, s.ax, s.ay, s.az]
            for c in 0..<channels { columns[c].append(loc == "right" ? row[c] * mirror[c] : row[c]) }
        }
        let n = Int(((t[t.count - 1] - t[0]) * gridHz + 1e-6).rounded(.down)) + 1
        let grid = (0..<n).map { t[0] + Double($0) / gridHz }
        let steps = (0..<n).map(Double.init)
        let positions = (0..<length).map { Double($0) * Double(n - 1) / Double(length - 1) }
        var out = [Double](repeating: 0, count: length * channels)
        for c in 0..<channels {
            var g = t.count > 1 ? interpolate(grid, t, columns[c]) : [Double](repeating: columns[c][0], count: n)
            g = highpass.runBothWays(g)
            let stretched = n > 1 ? interpolate(positions, steps, g) : [Double](repeating: g[0], count: length)
            for i in 0..<length { out[i * channels + c] = stretched[i] }
        }
        return out
    }

    private static func meanAndSpread(_ raw: [Double], _ c: Int) -> (Double, Double) {
        var mean = 0.0
        for i in 0..<length { mean += raw[i * channels + c] }
        mean /= Double(length)
        var sum = 0.0
        for i in 0..<length { let d = raw[i * channels + c] - mean; sum += d * d }
        return (mean, (sum / Double(length)).squareRoot())
    }

    /// Per-channel spread floor: half the median of every training take's own spread.
    static func spreadFloor(_ raws: [[Double]]) -> [Double] {
        (0..<channels).map { c in max(0.5 * (median(raws.map { meanAndSpread($0, c).1 }) ?? 0), 1e-8) }
    }

    static func normalise(_ raw: [Double], floor: [Double]) -> [Double] {
        var out = raw
        for c in 0..<channels {
            let (mean, spread) = meanAndSpread(raw, c)
            let scale = max(spread, floor[c])
            for i in 0..<length { out[i * channels + c] = (raw[i * channels + c] - mean) / scale }
        }
        return out
    }
}

func median(_ values: [Double]) -> Double? {
    let v = values.filter { $0.isFinite }.sorted()
    guard !v.isEmpty else { return nil }
    return v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
}

// MARK: - Comparing two takes

enum DTW {
    static let radius = 5  // 5 % of 96 points

    /// Dynamic time warping with squared distances: small when two takes move alike, even at another speed.
    static func distance(_ q: [Double], _ t: [Double]) -> Double {
        let n = Preprocess.length, dims = Preprocess.channels
        return q.withUnsafeBufferPointer { q in
            t.withUnsafeBufferPointer { t in
                var previous = [Double](repeating: .infinity, count: n + 1)
                previous[0] = 0
                for i in 0..<n {
                    var current = [Double](repeating: .infinity, count: n + 1)
                    var left = Double.infinity
                    for j in max(0, i - radius)...min(n - 1, i + radius) {
                        var cost = 0.0
                        for c in 0..<dims {
                            let d = q[i * dims + c] - t[j * dims + c]
                            cost += d * d
                        }
                        left = cost + min(previous[j], previous[j + 1], left)
                        current[j + 1] = left
                    }
                    previous = current
                }
                return previous[n]
            }
        }
    }
}

// MARK: - Decision

struct Prediction: Equatable, Sendable {
    var word: String
    var confidence: Double
    var runnerUp: String?
    var accepted: Bool
}

/// The 3 closest takes vote; confidence also drops when nothing is really close or the take was mostly still.
func decide(distances: [Double], labels: [String], reference: Double?, energy: Double,
            threshold: Double) -> Prediction {
    let classes = Array(Set(labels)).sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    let index = Dictionary(uniqueKeysWithValues: classes.enumerated().map { ($1, $0) })
    let y = labels.map { index[$0]! }
    var nearest = [Double](repeating: .infinity, count: classes.count)
    for (i, d) in distances.enumerated() { nearest[y[i]] = min(nearest[y[i]], d) }

    let order = distances.indices.sorted {
        distances[$0] != distances[$1] ? distances[$0] < distances[$1] : $0 < $1
    }
    var votes = [Double](repeating: 0, count: classes.count)
    for o in order.prefix(3) { votes[y[o]] += 1 / (distances[o] + 1e-9) }
    let best = classes.indices.filter { votes[$0] > 0 }.min {
        if votes[$0] != votes[$1] { return votes[$0] > votes[$1] }
        if nearest[$0] != nearest[$1] { return nearest[$0] < nearest[$1] }
        return $0 < $1
    }!

    let closest = nearest.min()!
    let known = classes.count >= 2 ? reference.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } : nil
    let tau = known.map { 0.1 * $0 } ?? (0.1 * closest + 1e-12)
    let unknown = known.map { 1.7 * $0 } ?? .infinity
    let still = known == nil ? .infinity : 1.25 * energy
    let m = -min(closest, unknown, still) / tau
    func share(_ d: Double) -> Double { d.isFinite ? exp(-d / tau - m) : 0 }

    let z = share(unknown) + share(still) + nearest.reduce(0) { $0 + share($1) }
    let word = classes[best]
    let voteShare = votes[best] / votes.reduce(0, +)
    let separation = share(nearest[best]) / z + (word == noneWord ? share(still) / z : 0)
    var confidence = voteShare * separation
    if known == nil { confidence = min(confidence, threshold / 2) }
    let runnerUp = classes.indices.filter { $0 != best }
        .min { nearest[$0] != nearest[$1] ? nearest[$0] < nearest[$1] : $0 < $1 }
    return Prediction(word: word, confidence: confidence, runnerUp: runnerUp.map { classes[$0] },
                      accepted: word != noneWord && confidence >= threshold)
}

// MARK: - Model

/// Every take is a template, so "training" only prepares them.
struct Model: Sendable {
    static let threshold = 0.5

    let labels: [String]
    let floor: [Double]
    let templates: [[Double]]
    let reference: Double?
    private let durations: [String: ClosedRange<Double>]
    private let pairs: [[Double]]

    /// nil until there are takes of at least two classes (a phrase and the closed mouth).
    init?(_ takes: [Take]) {
        let usable = takes.compactMap { take in Preprocess.raw(take.samples, loc: take.loc).map { (take, $0) } }
        guard Set(usable.map { $0.0.word }).count >= 2 else { return nil }
        labels = usable.map { $0.0.word }
        let floor = Preprocess.spreadFloor(usable.map { $0.1 })
        let templates = usable.map { Preprocess.normalise($0.1, floor: floor) }
        var pairs = [[Double]](repeating: [Double](repeating: .infinity, count: templates.count),
                               count: templates.count)
        for i in templates.indices {
            for j in templates.indices where j > i {
                let d = DTW.distance(templates[i], templates[j])
                pairs[i][j] = d
                pairs[j][i] = d
            }
        }
        // Typical distance between two takes of the same phrase.
        let labels = self.labels
        reference = median(templates.indices.map { i in
            templates.indices.filter { $0 != i && labels[$0] == labels[i] }.map { pairs[i][$0] }.min() ?? .infinity
        })
        self.floor = floor
        self.templates = templates
        self.pairs = pairs
        durations = Dictionary(grouping: usable.map { $0.0 }, by: { $0.word }).mapValues { takes in
            let d = takes.map { $0.duration }
            return (0.5 * d.min()!)...(2 * d.max()!)
        }
    }

    func predict(_ samples: [Sample], loc: String, threshold: Double = Model.threshold) -> Prediction? {
        guard let raw = Preprocess.raw(samples, loc: loc) else { return nil }
        let q = Preprocess.normalise(raw, floor: floor)
        return decide(distances: templates.map { DTW.distance(q, $0) }, labels: labels, reference: reference,
                      energy: q.reduce(0) { $0 + $1 * $1 }, threshold: threshold)
    }

    enum Verdict: Equatable, Sendable { case run, unsure, quiet, tooShort, tooLong }

    /// Whether a guess is good enough to start something. Stretching hides how long a take was, so hands-free
    /// listening also wants a length that is not far from the training. With the button you decide the length.
    func verdict(_ guess: Prediction, seconds: Double, handsFree: Bool) -> Verdict {
        if guess.word == noneWord { return .quiet }
        guard guess.accepted else { return .unsure }
        guard handsFree, let usual = durations[guess.word] else { return .run }
        if seconds < usual.lowerBound { return .tooShort }
        return seconds > usual.upperBound ? .tooLong : .run
    }

    struct Score: Equatable, Sendable {
        var word: String
        var takes: Int
        var right: Int  // phrases: recognised. Closed mouth: nothing triggered.
    }

    /// Leaves out one take at a time and asks the others. Counts what would really happen (threshold included):
    /// how often each phrase is recognised, and how often a closed mouth stays quiet.
    func selfTest(threshold: Double = Model.threshold) -> [Score] {
        var scores: [String: Score] = [:]
        for i in templates.indices {
            let others = templates.indices.filter { $0 != i }
            let p = decide(distances: others.map { pairs[i][$0] }, labels: others.map { labels[$0] },
                           reference: reference, energy: templates[i].reduce(0) { $0 + $1 * $1 },
                           threshold: threshold)
            let right = labels[i] == noneWord ? !p.accepted : (p.accepted && p.word == labels[i])
            scores[labels[i], default: Score(word: labels[i], takes: 0, right: 0)].takes += 1
            if right { scores[labels[i]]!.right += 1 }
        }
        return scores.values.sorted { $0.word < $1.word }
    }
}
