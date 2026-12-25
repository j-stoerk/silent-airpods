import XCTest
@testable import SilentCore

/// Compares the Swift recognizer with the Python original (numbers from pc/tools/make_fixtures.py).
final class RecognizerTests: XCTestCase {
    private struct Golden: Decodable {
        struct Expected: Decodable {
            var take: Take
            var distances: [Double]
            var word: String
            var confidence: Double
            var runnerUp: String?
            var accepted: Bool
        }
        struct Score: Decodable { var takes: Int; var right: Int }
        var takes: [Take]
        var raw: [String: [Double]]
        var floor: [Double]
        var reference: Double
        var predictions: [Expected]
        var score: [String: Score]
        var stream: [Sample]
        var segments: [[Double]]
        var restLevel: Double
    }

    private static let golden: Golden = {
        let file = Bundle.module.url(forResource: "Fixtures/golden", withExtension: "json")!
        return try! JSONDecoder().decode(Golden.self, from: Data(contentsOf: file))
    }()
    private var golden: Golden { Self.golden }

    private func assertClose(_ a: [Double], _ b: [Double], _ tolerance: Double, _ what: String) {
        XCTAssertEqual(a.count, b.count, what)
        let worst = zip(a, b).map { abs($0 - $1) }.max() ?? 0
        XCTAssertLessThan(worst, tolerance, what)
    }

    func testPreprocessingMatchesPython() {
        XCTAssertEqual(golden.raw.count, 2)
        for (id, expected) in golden.raw {
            let take = golden.takes.first { $0.id == id }!
            assertClose(Preprocess.raw(take.samples, loc: take.loc)!, expected, 1e-8, id)
        }
        XCTAssertTrue(golden.takes.contains { $0.loc == "right" && golden.raw[$0.id] != nil })
    }

    func testModelMatchesPython() throws {
        let model = try XCTUnwrap(Model(golden.takes))
        assertClose(model.floor, golden.floor, 1e-9, "floor")
        XCTAssertEqual(try XCTUnwrap(model.reference), golden.reference, accuracy: 1e-6)
    }

    func testPredictionsMatchPython() throws {
        let model = try XCTUnwrap(Model(golden.takes))
        XCTAssertEqual(golden.predictions.count, 6)
        for expected in golden.predictions {
            let take = expected.take
            let q = Preprocess.normalise(Preprocess.raw(take.samples, loc: take.loc)!, floor: model.floor)
            assertClose(model.templates.map { DTW.distance(q, $0) }, expected.distances, 1e-6, take.id)
            let p = try XCTUnwrap(model.predict(take.samples, loc: take.loc))
            XCTAssertEqual(p.word, expected.word, take.id)
            XCTAssertEqual(p.confidence, expected.confidence, accuracy: 1e-7, take.id)
            XCTAssertEqual(p.runnerUp, expected.runnerUp, take.id)
            XCTAssertEqual(p.accepted, expected.accepted, take.id)
        }
    }

    func testSelfTestMatchesPython() throws {
        let scores = try XCTUnwrap(Model(golden.takes)).selfTest()
        XCTAssertEqual(scores.count, golden.score.count)
        for s in scores {
            XCTAssertEqual(s.takes, golden.score[s.word]?.takes, s.word)
            XCTAssertEqual(s.right, golden.score[s.word]?.right, s.word)
        }
    }

    func testHandsFreeCutsTheSameTakesAsPython() throws {
        let segmenter = Segmenter()
        segmenter.handsFree = true
        var cut: [[Double]] = []
        segmenter.onSegment = { samples, source in
            XCTAssertEqual(source, .handsFree)
            cut.append([samples.first!.t, samples.last!.t, Double(samples.count)])
        }
        golden.stream.forEach(segmenter.feed)
        XCTAssertEqual(cut, golden.segments)
        XCTAssertEqual(try XCTUnwrap(segmenter.restLevel), golden.restLevel, accuracy: 1e-9)
    }

    func testNothingIsCutWhileTheSwitchIsOff() {
        let segmenter = Segmenter()
        segmenter.onSegment = { _, _ in XCTFail("The switch is off") }
        golden.stream.forEach(segmenter.feed)
    }

    func testModelNeedsTwoClasses() {
        XCTAssertNil(Model([]))
        XCTAssertNil(Model(golden.takes.filter { $0.word == noneWord }))
    }

    func testWhatAGuessLeadsTo() throws {
        let model = try XCTUnwrap(Model(golden.takes))
        let usual = golden.takes[0].duration
        func verdict(_ word: String, _ accepted: Bool, _ seconds: Double, handsFree: Bool) -> Model.Verdict {
            model.verdict(Prediction(word: word, confidence: 0.56, runnerUp: nil, accepted: accepted),
                          seconds: seconds, handsFree: handsFree)
        }
        let phrase = golden.takes[0].word
        XCTAssertEqual(verdict(phrase, true, usual, handsFree: true), .run)
        XCTAssertEqual(verdict(phrase, true, usual * 1.6, handsFree: true), .run)
        XCTAssertEqual(verdict(phrase, true, usual * 4, handsFree: true), .tooLong)
        XCTAssertEqual(verdict(phrase, true, usual / 4, handsFree: true), .tooShort)
        XCTAssertEqual(verdict(phrase, true, usual * 4, handsFree: false), .run)
        XCTAssertEqual(verdict(phrase, false, usual, handsFree: false), .unsure)
        XCTAssertEqual(verdict(noneWord, false, usual, handsFree: true), .quiet)
    }
}

final class SegmenterTests: XCTestCase {
    private func rest(_ from: Double, _ to: Double) -> [Sample] {
        stride(from: from, to: to, by: 0.02).map { Sample(t: $0) }
    }

    func testButtonKeepsAThirdOfASecondAroundIt() {
        let segmenter = Segmenter()
        var takes: [[Sample]] = []
        segmenter.onSegment = { samples, source in
            XCTAssertEqual(source, .button)
            takes.append(samples)
        }
        rest(0, 2).forEach(segmenter.feed)
        segmenter.press()
        XCTAssertTrue(segmenter.isCapturing)
        rest(2, 3).forEach(segmenter.feed)
        segmenter.release()
        XCTAssertTrue(takes.isEmpty)
        rest(3, 4).forEach(segmenter.feed)
        XCTAssertEqual(takes.count, 1)
        XCTAssertEqual(takes[0].first!.t, 1.68, accuracy: 0.03)
        XCTAssertEqual(takes[0].last!.t, 3.28, accuracy: 0.03)
        XCTAssertFalse(segmenter.isCapturing)
    }

    func testATapIsNotATake() {
        let segmenter = Segmenter()
        segmenter.onSegment = { _, _ in XCTFail("That was only a tap") }
        rest(0, 1).forEach(segmenter.feed)
        segmenter.press()
        rest(1, 1.1).forEach(segmenter.feed)
        segmenter.release()
        rest(1.1, 3).forEach(segmenter.feed)
    }

    func testAGapInTheReadingsDropsTheTake() {
        let segmenter = Segmenter()
        segmenter.onSegment = { _, _ in XCTFail("The AirPods were gone in between") }
        rest(0, 1).forEach(segmenter.feed)
        segmenter.press()
        rest(1, 2).forEach(segmenter.feed)
        rest(10, 12).forEach(segmenter.feed)
        XCTAssertFalse(segmenter.isCapturing)
    }
}

final class CommandTests: XCTestCase {
    private func url(_ kind: CommandAction.Kind, _ value: String, back: Bool = true) -> String? {
        CommandAction(kind: kind, value: value, comeBack: back).url?.absoluteString
    }

    func testLinks() {
        XCTAssertEqual(url(.link, "spotify:collection:tracks"), "spotify:collection:tracks")
        XCTAssertEqual(url(.link, " calshow:// "), "calshow://")
        XCTAssertEqual(url(.link, "example.com/a"), "https://example.com/a")
        XCTAssertNil(url(.link, "  "))
    }

    func testShortcuts() {
        XCTAssertEqual(url(.shortcut, "Ton & Licht +1", back: false),
                       "shortcuts://run-shortcut?name=Ton%20%26%20Licht%20%2B1")
        XCTAssertEqual(url(.shortcut, "Nächstes Lied"),
                       "shortcuts://x-callback-url/run-shortcut?name=N%C3%A4chstes%20Lied"
                           + "&x-success=silentpods%3A%2F%2Fdone&x-cancel=silentpods%3A%2F%2Fdone"
                           + "&x-error=silentpods%3A%2F%2Ffailed")
        XCTAssertNil(url(.shortcut, ""))
    }

    func testCalls() {
        XCTAssertEqual(url(.call, "+49 (0)30 / 12-34"), "tel:+490301234")
        XCTAssertNil(url(.call, "abc"))
        XCTAssertNil(url(.torch, ""))
    }

    func testStoreKeepsEverything() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(folder: folder)
        XCTAssertEqual(store.loadTakes(), [])
        XCTAssertNil(store.loadCommands())
        let take = Take(word: "Öffne", loc: "right", samples: [Sample(t: 1, ax: 2, yaw: 3), Sample(t: 1.5)])
        try store.save([take])
        try store.save(Command.starter)
        XCTAssertEqual(store.loadTakes(), [take])
        XCTAssertEqual(store.loadCommands(), Command.starter)
    }
}
