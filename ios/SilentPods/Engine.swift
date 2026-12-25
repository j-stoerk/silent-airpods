import CoreMotion
import SwiftUI
import UIKit

/// The heart of the app: reads the AirPods, cuts out takes, trains, recognises and starts the actions.
@MainActor
final class Engine: ObservableObject {
    enum Screen: String { case use, train, commands }

    struct Outcome {
        var take: Take
        var title: String
        var detail: String
        var accepted: Bool
        /// Not started, but this is what it probably was.
        var suggestion: Command?
        var corrected = false
    }

    /// Starts an action; returns a message if that failed.
    typealias Runner = @MainActor (CommandAction) async -> String?

    static let shared = Engine(
        folder: URL.applicationSupportDirectory.appendingPathComponent("SilentPods"),
        importFolder: URL.documentsDirectory, defaults: .standard, runner: ActionRunner.run)
    static let takesPerPhrase = 10

    @Published private(set) var commands: [Command]
    @Published private(set) var takes: [Take]
    @Published private(set) var scores: [Model.Score] = []
    @Published private(set) var isTrained = false

    @Published private(set) var streaming = false
    @Published private(set) var bud = ""  // "left" / "right": the AirPod that sends the motion
    @Published private(set) var sensorProblem: String?

    @Published private(set) var capturing = false
    @Published private(set) var measuringRest = true
    @Published private(set) var activity = 0.0
    @Published private(set) var outcome: Outcome?
    @Published private(set) var listeningOnce = false
    @Published var notice: String?

    /// The phrase to record next; nil = whichever has the fewest takes.
    @Published var chosenWord: String?
    @Published var screen = Screen.use { didSet { segmenter.reset(); updateListening() } }

    /// The "Sprachfunktion" switch: listen without holding the button.
    @Published var handsFree: Bool {
        didSet {
            defaults.set(handsFree, forKey: "handsFree")
            if handsFree, !oldValue { segmenter.measureRest() }
            updateListening()
        }
    }

    let segmenter = Segmenter()
    private(set) var training: Task<Void, Never>?

    private let store: Store
    private let importFolder: URL?
    private let defaults: UserDefaults
    private let runner: Runner
    private let motion = CMHeadphoneMotionManager()
    private var model: Model?
    private var modelVersion = 0
    private var lastSample = Date.distantPast
    private var lastMeter = Date.distantPast
    private var listenUntil: Date?
    private var ignoreUntil = Date.distantPast
    private var ticker: Task<Void, Never>?

    init(folder: URL, importFolder: URL?, defaults: UserDefaults, runner: @escaping Runner) {
        store = Store(folder: folder)
        self.importFolder = importFolder
        self.defaults = defaults
        self.runner = runner
        commands = store.loadCommands() ?? Command.starter
        takes = store.loadTakes()
        handsFree = defaults.bool(forKey: "handsFree")
        segmenter.onSegment = { [weak self] samples, source in
            MainActor.assumeIsolated { self?.handle(samples, source) }
        }
        rebuildModel()
        updateListening()
    }

    // MARK: - App comes and goes

    func enterForeground() {
        UIApplication.shared.isIdleTimerDisabled = true
        importTakes()
        startMotion()
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    /// iOS lets no app start other apps from the background, so there is nothing to listen for there.
    func enterBackground() {
        UIApplication.shared.isIdleTimerDisabled = false
        ticker?.cancel()
        ticker = nil
        motion.stopDeviceMotionUpdates()
        segmenter.reset()
        stopListeningOnce()
        streaming = false
        capturing = false
    }

    func open(_ url: URL) {
        guard url.scheme == "silentpods" else { return }
        switch url.host {
        case "listen":
            listenOnce()
        case "failed":
            let reason = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "errorMessage" }?.value
            outcome?.detail = "Kurzbefehl fehlgeschlagen" + (reason.map { ": \($0)" } ?? ".")
            outcome?.accepted = false
        default:
            break  // "done": a shortcut has finished and brought us back
        }
    }

    // MARK: - AirPods

    private func startMotion() {
        guard !motion.isDeviceMotionActive else { return }
        guard motion.isDeviceMotionAvailable else {
            sensorProblem = "Dieses Gerät kann die AirPods-Bewegung nicht lesen."
            return
        }
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.userAcceleration, r = data.rotationRate, att = data.attitude
            let sample = Sample(t: data.timestamp, ax: a.x, ay: a.y, az: a.z, rx: r.x, ry: r.y, rz: r.z,
                                pitch: att.pitch, roll: att.roll, yaw: att.yaw)
            let bud = switch data.sensorLocation {
            case .headphoneLeft: "left"
            case .headphoneRight: "right"
            default: ""
            }
            MainActor.assumeIsolated { self?.receive(sample, bud: bud) }
        }
    }

    func receive(_ sample: Sample, bud: String) {
        lastSample = Date()
        if !streaming { streaming = true }
        if sensorProblem != nil { sensorProblem = nil }
        if self.bud != bud { self.bud = bud }
        segmenter.feed(sample)
        if capturing != segmenter.isCapturing { capturing = segmenter.isCapturing }
        if measuringRest != segmenter.isMeasuringRest {
            measuringRest = segmenter.isMeasuringRest
            if !measuringRest, isListening { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        }
        if lastSample.timeIntervalSince(lastMeter) > 0.1 {
            lastMeter = lastSample
            activity = segmenter.activity
        }
    }

    private func tick() {
        if streaming, Date().timeIntervalSince(lastSample) > 1.5 {
            streaming = false
            capturing = false
            segmenter.reset()
        }
        if !streaming, CMHeadphoneMotionManager.authorizationStatus() == .denied {
            sensorProblem = "Bewegung ist gesperrt. Erlaube sie unter Einstellungen › Datenschutz & Sicherheit › "
                + "Bewegung & Fitness."
        }
        if let until = listenUntil, Date() > until { stopListeningOnce() }
    }

    /// Which AirPod most takes were recorded with, if it is the other one now.
    var wrongEar: String? {
        let known = takes.map(\.loc).filter { !$0.isEmpty }
        guard streaming, !bud.isEmpty, !known.isEmpty else { return nil }
        let right = known.filter { $0 == "right" }.count
        let trained = right * 2 >= known.count ? "right" : "left"
        return trained == bud ? nil : trained
    }

    // MARK: - Listening

    var isListening: Bool { segmenter.handsFree }

    private func updateListening() {
        segmenter.handsFree = screen == .use && (handsFree || listeningOnce)
    }

    /// Listens for one command without the button (Back Tap, Action button, shortcut).
    func listenOnce(seconds: Double = 20) {
        screen = .use
        listenUntil = Date().addingTimeInterval(seconds)
        listeningOnce = true
        updateListening()
    }

    private func stopListeningOnce() {
        listenUntil = nil
        listeningOnce = false
        updateListening()
    }

    func hold(_ down: Bool) {
        if down {
            segmenter.press()
        } else {
            segmenter.release()
        }
        capturing = segmenter.isCapturing
        UIImpactFeedbackGenerator(style: down ? .medium : .light).impactOccurred()
    }

    private func handle(_ samples: [Sample], _ source: Segmenter.Source) {
        let take = Take(word: "", loc: bud, samples: samples)
        switch screen {
        case .use:
            recognise(take, source)
        case .train:
            if source == .button { record(take) }
        case .commands:
            break
        }
    }

    private func recognise(_ take: Take, _ source: Segmenter.Source) {
        guard Date() >= ignoreUntil else { return }
        guard let model, let guess = model.predict(take.samples, loc: take.loc) else {
            outcome = Outcome(take: take, title: "Noch nicht trainiert",
                              detail: "Nimm zuerst unter „Training“ einen Befehl und „Mund geschlossen“ auf.",
                              accepted: false)
            return
        }
        react(to: guess, model.verdict(guess, seconds: take.duration, handsFree: source == .handsFree), take, source)
    }

    /// Runs the recognised command, or says why not and offers to run it anyway.
    func react(to guess: Prediction, _ verdict: Model.Verdict, _ take: Take, _ source: Segmenter.Source) {
        let percent = "\(Int((guess.confidence * 100).rounded())) % sicher"
        let command = commands.first { $0.phrase == guess.word }
        if verdict == .run, let command {
            outcome = Outcome(take: take, title: command.phrase, detail: percent, accepted: true)
            start(command)
            return
        }
        let detail = switch verdict {
        case .quiet: percent
        case .tooShort: "\(percent), aber viel kürzer als im Training. Deshalb nicht ausgeführt."
        case .tooLong: "\(percent), aber viel länger als im Training. Deshalb nicht ausgeführt."
        case .unsure, .run: "Nur \(percent). Ausgeführt wird ab \(Int(Model.threshold * 100)) %."
        }
        outcome = Outcome(take: take, title: command.map { "„\($0.phrase)“?" } ?? "Kein Befehl", detail: detail,
                          accepted: false, suggestion: command)
        if source == .button { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    /// "Ja, ausführen": the guess was right. Runs it and keeps the attempt as a training take.
    func confirm() {
        guard let command = outcome?.suggestion else { return }
        outcome?.suggestion = nil
        outcome?.title = command.phrase
        outcome?.accepted = true
        correct(to: command.phrase)
        start(command)
    }

    private func start(_ command: Command) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        ignoreUntil = Date().addingTimeInterval(1.5)
        stopListeningOnce()
        let recognised = outcome?.detail ?? ""
        guard command.action.kind != .show else {
            outcome?.detail = "Erkannt, aber für diesen Befehl ist keine Aktion eingestellt. Das geht unter „Befehle“."
            return
        }
        Task {
            if let problem = await runner(command.action) {
                outcome?.detail = problem
                outcome?.accepted = false
            } else {
                outcome?.detail = "\(recognised) · \(command.action.summary)"
            }
        }
    }

    /// Starts an action from the editor. Returns a message if that failed.
    func test(_ action: CommandAction) async -> String? { await runner(action) }

    /// The last attempt becomes a training take for what it really was, so the app learns from its mistakes.
    func correct(to word: String) {
        guard var take = outcome?.take, outcome?.corrected == false else { return }
        take.word = word
        outcome?.corrected = true
        add([take])
    }

    // MARK: - Training

    var words: [String] { commands.map(\.phrase) + [noneWord] }

    func count(_ word: String) -> Int { takes.lazy.filter { $0.word == word }.count }

    var nextWord: String {
        if let chosenWord, words.contains(chosenWord) { return chosenWord }
        return words.min { count($0) < count($1) } ?? noneWord
    }

    var trainingComplete: Bool { words.allSatisfy { count($0) >= Self.takesPerPhrase } }

    private func record(_ take: Take) {
        var take = take
        take.word = nextWord
        add([take])
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func removeLastTake() {
        guard !takes.isEmpty else { return }
        takes.removeLast()
        takesChanged()
    }

    func removeTakes(of word: String) {
        takes.removeAll { $0.word == word }
        takesChanged()
    }

    private func add(_ new: [Take]) {
        takes += new
        takesChanged()
    }

    private func takesChanged() {
        do { try store.save(takes) } catch { notice = "Speichern fehlgeschlagen: \(error.localizedDescription)" }
        rebuildModel()
    }

    private func rebuildModel() {
        modelVersion += 1
        let version = modelVersion
        let known = Set(words)
        let usable = takes.filter { known.contains($0.word) }
        training = Task { [weak self] in
            let (model, scores) = await Task.detached(priority: .userInitiated) {
                let model = Model(usable)
                return (model, model?.selfTest() ?? [])
            }.value
            guard let self, version == self.modelVersion else { return }
            self.model = model
            self.scores = scores
            self.isTrained = model != nil
        }
    }

    /// Takes over a takes.json that was put into the app's folder (Files app, iTunes file sharing).
    /// The PC version writes the same format.
    func importTakes() {
        guard let importFolder else { return }
        let file = importFolder.appendingPathComponent("takes.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        guard let found = try? Store.readTakes(file) else {
            notice = "Die Datei takes.json ließ sich nicht lesen."
            return
        }
        let have = Set(takes.map(\.id))
        let new = found.filter { !have.contains($0.id) }
        var known = Set(words)
        for take in new where known.insert(take.word).inserted {
            commands.append(Command(phrase: take.word, action: CommandAction(kind: .show)))
        }
        saveCommands()
        add(new)
        let done = importFolder.appendingPathComponent("takes-importiert.json")
        try? FileManager.default.removeItem(at: done)
        try? FileManager.default.moveItem(at: file, to: done)
        notice = "\(new.count) Aufnahmen übernommen."
    }

    // MARK: - Commands

    /// Adds or changes a command. Returns a message if the phrase cannot be used.
    func save(_ command: Command) -> String? {
        var command = command
        command.phrase = command.phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.phrase.isEmpty else { return "Bitte einen Satz eingeben." }
        guard command.phrase != noneWord,
              !commands.contains(where: { $0.phrase == command.phrase && $0.id != command.id }) else {
            return "Diesen Satz gibt es schon."
        }
        if let i = commands.firstIndex(where: { $0.id == command.id }) {
            let old = commands[i].phrase
            commands[i] = command
            if old != command.phrase {
                for k in takes.indices where takes[k].word == old { takes[k].word = command.phrase }
                if chosenWord == old { chosenWord = command.phrase }
            }
        } else {
            commands.append(command)
        }
        saveCommands()
        takesChanged()
        return nil
    }

    func delete(_ command: Command) {
        commands.removeAll { $0.id == command.id }
        saveCommands()
        removeTakes(of: command.phrase)
    }

    private func saveCommands() {
        do { try store.save(commands) } catch { notice = "Speichern fehlgeschlagen: \(error.localizedDescription)" }
    }
}
