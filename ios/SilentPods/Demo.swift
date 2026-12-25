#if targetEnvironment(simulator)
import Foundation

/// Made-up AirPods motion, for the simulator and the tests. Never part of the app on a real iPhone.
struct FakeMotion {
    /// Syllables per second and strength for each rotation axis.
    struct Shape {
        var speed: [Double]
        var strength: [Double]
        var seconds: Double
    }

    static let spotify = Shape(speed: [3, 0, 1.5], strength: [0.5, 0, 0.3], seconds: 3)
    static let calendar = Shape(speed: [0, 4, 2], strength: [0, 0.6, 0.2], seconds: 2)

    private(set) var time = 1000.0
    private var random = SeededRandom(state: 7)

    /// The next readings: rest, or a phrase with a slightly different length and phase each time.
    mutating func samples(_ shape: Shape? = nil, rest: Double = 0) -> [Sample] {
        let seconds = (shape?.seconds ?? 0) * Double.random(in: 0.9...1.1, using: &random)
        let phase = Double.random(in: 0...0.4, using: &random)
        let count = Int((seconds + rest) * 50)
        return (0..<count).map { i in
            let t = Double(i) / 50
            let envelope: Double = t < seconds ? max(0, sin(Double.pi * t / seconds)).squareRoot() : 0
            var rot = [0.0, 0, 0], acc = [0.0, 0, 0]
            for k in 0..<3 {
                let strength: Double = envelope * (shape?.strength[k] ?? 0)
                let speed: Double = shape?.speed[k] ?? 0
                let angle: Double = 2 * Double.pi * speed * t + phase
                rot[k] = noise(0.02) + strength * sin(angle)
                acc[k] = noise(0.004) + 0.06 * strength * cos(angle)
            }
            time += 0.02
            return Sample(t: time, ax: acc[0], ay: acc[1], az: acc[2], rx: rot[0], ry: rot[1], rz: rot[2])
        }
    }

    private mutating func noise(_ size: Double) -> Double { Double.random(in: -size...size, using: &random) }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// `-demo use|train|commands` fills the simulator with example data, for screenshots.
@MainActor
enum Demo {
    static let engine: Engine? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-demo") else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        let engine = Engine(folder: folder, importFolder: nil, defaults: defaults, runner: { _ in nil })
        _ = engine.save(Command(phrase: "Öffne meinen Kalender",
                                action: CommandAction(kind: .link, value: "calshow://")))
        _ = engine.save(Command(phrase: "Ton aus", action: CommandAction(kind: .shortcut, value: "Stumm schalten")))
        var motion = FakeMotion()
        @MainActor func play(_ samples: [Sample]) { for s in samples { engine.receive(s, bud: "right") } }
        @MainActor func record(_ word: String, _ shape: FakeMotion.Shape?, times: Int) {
            engine.chosenWord = word
            for _ in 0..<times {
                play(motion.samples(rest: 1))
                engine.hold(true)
                play(motion.samples(shape, rest: shape == nil ? 2 : 0.2))
                engine.hold(false)
                play(motion.samples(rest: 0.6))
            }
        }
        engine.screen = .train
        record(engine.commands[0].phrase, FakeMotion.spotify, times: 10)
        record(noneWord, nil, times: 10)
        record(engine.commands[1].phrase, FakeMotion.calendar, times: 6)
        engine.chosenWord = nil
        engine.screen = arguments.dropFirst(at + 1).first.flatMap(Engine.Screen.init(rawValue:)) ?? .use
        Task { [motion] in
            var motion = motion
            await engine.training?.value
            if engine.screen == .use {
                engine.handsFree = true
                play(motion.samples(rest: 4))
                play(motion.samples(FakeMotion.spotify, rest: 2))
            }
            while !Task.isCancelled {
                play(motion.samples(rest: 0.1))
                try? await Task.sleep(for: .seconds(0.1))
            }
        }
        return engine
    }()
}
#endif
