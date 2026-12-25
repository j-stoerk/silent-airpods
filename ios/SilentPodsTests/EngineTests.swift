import XCTest
@testable import SilentPods

/// The whole way from motion to action, with made-up AirPods readings.
@MainActor
final class EngineTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private var engine: Engine!
    private var motion = FakeMotion()
    private var started: [CommandAction] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
        engine = makeEngine()
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func makeEngine() -> Engine {
        Engine(folder: folder.appendingPathComponent("data"), importFolder: folder, defaults: defaults,
               runner: { [weak self] in self?.started.append($0); return nil })
    }

    private func play(_ shape: FakeMotion.Shape? = nil, rest: Double = 0) {
        motion.samples(shape, rest: rest).forEach { engine.receive($0, bud: "right") }
    }

    private func mouth(_ shape: FakeMotion.Shape?) {
        play(rest: 0.6)
        engine.hold(true)
        play(shape, rest: shape == nil ? 2.5 : 0.1)
        engine.hold(false)
        play(rest: 0.6)
    }

    private func train() async {
        engine.screen = .train
        while !engine.trainingComplete {
            mouth(engine.nextWord == noneWord ? nil : FakeMotion.spotify)
        }
        await engine.training?.value
        engine.screen = .use
    }

    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    func testTrainingAlternatesAndIsKept() async {
        await train()
        XCTAssertEqual(engine.takes.count, 20)
        XCTAssertEqual(engine.takes.prefix(4).map(\.word),
                       [engine.commands[0].phrase, noneWord, engine.commands[0].phrase, noneWord])
        XCTAssertEqual(engine.scores.map(\.right), [10, 10])
        XCTAssertTrue(started.isEmpty)
        XCTAssertEqual(makeEngine().takes, engine.takes)
    }

    func testButtonStartsTheAction() async {
        await train()
        mouth(FakeMotion.spotify)
        await settle()
        XCTAssertEqual(started.map(\.value), ["spotify:collection:tracks"])
        XCTAssertEqual(engine.outcome?.accepted, true)
    }

    func testAnUnsureGuessCanBeConfirmed() async {
        await train()
        let phrase = engine.commands[0].phrase
        let take = Take(word: "", loc: "right", samples: engine.takes[0].samples)
        let guess = Prediction(word: phrase, confidence: 0.56, runnerUp: nil, accepted: true)
        engine.react(to: guess, .tooLong, take, .handsFree)
        await settle()
        XCTAssertTrue(started.isEmpty)
        XCTAssertEqual(engine.outcome?.detail,
                       "56 % sicher, aber viel länger als im Training. Deshalb nicht ausgeführt.")
        engine.confirm()
        engine.confirm()
        await settle()
        XCTAssertEqual(started.count, 1)
        XCTAssertEqual(engine.count(phrase), 11)
        XCTAssertEqual(engine.outcome?.accepted, true)
    }

    func testACommandWithoutAnActionSaysSo() async {
        await train()
        var command = engine.commands[0]
        command.action = CommandAction(kind: .show)
        XCTAssertNil(engine.save(command))
        await engine.training?.value
        mouth(FakeMotion.spotify)
        await settle()
        XCTAssertTrue(started.isEmpty)
        XCTAssertEqual(engine.outcome?.detail.contains("keine Aktion eingestellt"), true)
    }

    func testClosedMouthAndOtherMovementsStartNothing() async {
        await train()
        mouth(nil)
        mouth(FakeMotion.calendar)
        await settle()
        XCTAssertTrue(started.isEmpty)
        XCTAssertEqual(engine.outcome?.accepted, false)
    }

    func testSwitchListensWithoutTheButton() async {
        await train()
        play(rest: 4)
        play(FakeMotion.spotify, rest: 2)
        await settle()
        XCTAssertTrue(started.isEmpty, "The switch is off")

        engine.handsFree = true
        play(rest: 4)
        XCTAssertFalse(engine.measuringRest)
        play(FakeMotion.spotify, rest: 2)
        await settle()
        XCTAssertEqual(started.count, 1)
        XCTAssertTrue(makeEngine().handsFree, "The switch is remembered")
    }

    func testHandsFreeOnlyWorksOnItsOwnScreen() async {
        await train()
        engine.handsFree = true
        engine.screen = .commands
        play(rest: 4)
        play(FakeMotion.spotify, rest: 2)
        await settle()
        XCTAssertTrue(started.isEmpty)
        XCTAssertEqual(engine.takes.count, 20)
    }

    func testListeningOnceStopsAfterOneCommand() async {
        await train()
        engine.open(URL(string: "silentpods://listen")!)
        XCTAssertTrue(engine.isListening)
        play(rest: 4)
        play(FakeMotion.spotify, rest: 2)
        await settle()
        XCTAssertEqual(started.count, 1)
        XCTAssertFalse(engine.isListening)
    }

    func testCorrectingAMistakeAddsATake() async {
        await train()
        mouth(FakeMotion.calendar)
        engine.correct(to: noneWord)
        engine.correct(to: noneWord)
        XCTAssertEqual(engine.count(noneWord), 11)
    }

    func testRecordingsFromThePCAreTakenOver() async throws {
        await train()
        var old = engine.takes
        for i in old.indices where old[i].word != noneWord { old[i].word = "Rufe zu Hause an" }
        for i in old.indices { old[i].id = "pc-\(i)" }
        try JSONEncoder().encode(old).write(to: folder.appendingPathComponent("takes.json"))
        engine.importTakes()
        engine.importTakes()
        XCTAssertEqual(engine.takes.count, 40)
        XCTAssertEqual(engine.commands.map(\.phrase), [Command.starter[0].phrase, "Rufe zu Hause an"])
        XCTAssertEqual(engine.notice, "20 Aufnahmen übernommen.")
    }

    func testRenamingAndDeletingACommandTakesItsRecordingsAlong() async {
        await train()
        var command = engine.commands[0]
        command.phrase = "Musik an"
        XCTAssertNil(engine.save(command))
        XCTAssertEqual(engine.count("Musik an"), 10)
        XCTAssertNotNil(engine.save(Command(phrase: "Musik an", action: CommandAction(kind: .show))))
        XCTAssertNotNil(engine.save(Command(phrase: "  ", action: CommandAction(kind: .show))))
        engine.delete(command)
        XCTAssertEqual(engine.takes.count, 10)
        XCTAssertTrue(engine.commands.isEmpty)
    }
}
