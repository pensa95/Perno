import XCTest
@testable import PernoCore

final class DockTests: XCTestCase {
    func testProgressFollowsFinger() {
        // Corsa 600: 300 punti in su da chiuso = metà; in giù da aperto = metà.
        XCTAssertEqual(FullDock.progress(start: 0, translationY: -300, travel: 600), 0.5, accuracy: 0.0001)
        XCTAssertEqual(FullDock.progress(start: 1, translationY: 300, travel: 600), 0.5, accuracy: 0.0001)
        XCTAssertEqual(FullDock.progress(start: 0, translationY: 0, travel: 600), 0)
        // Senza corsa (schermo non misurato) non si muove.
        XCTAssertEqual(FullDock.progress(start: 0.3, translationY: -50, travel: 0), 0.3)
    }

    func testResistanceBeyondTravel() {
        XCTAssertEqual(FullDock.resisted(0.4), 0.4)
        XCTAssertGreaterThan(FullDock.resisted(1.5), 1)
        XCTAssertLessThan(FullDock.resisted(1.5), 1 + FullDock.resistanceLimit)
        XCTAssertLessThan(FullDock.resisted(5), 1 + FullDock.resistanceLimit + 0.0001)
        XCTAssertLessThan(FullDock.resisted(-0.5), 0)
        XCTAssertGreaterThan(FullDock.resisted(-0.5), -FullDock.resistanceLimit - 0.0001)
        // Più si tira, meno il dock segue.
        XCTAssertLessThan(FullDock.resisted(1.4) - FullDock.resisted(1.2), 0.2)
    }

    func testReleaseDecision() {
        // Lento: conta dove si è.
        XCTAssertTrue(FullDock.shouldOpen(progress: 0.6, speed: 0))
        XCTAssertFalse(FullDock.shouldOpen(progress: 0.4, speed: 0))
        XCTAssertTrue(FullDock.shouldOpen(progress: 0.5, speed: -250))
        XCTAssertFalse(FullDock.shouldOpen(progress: 0.45, speed: 250))
        // Un colpo veloce decide da solo, anche dopo pochi punti (I20), nei due versi.
        XCTAssertTrue(FullDock.shouldOpen(progress: 0.03, speed: FullDock.flickSpeed))
        XCTAssertFalse(FullDock.shouldOpen(progress: 0.97, speed: -FullDock.flickSpeed))
        XCTAssertTrue(FullDock.shouldOpen(progress: 0.1, speed: 900))
        XCTAssertFalse(FullDock.shouldOpen(progress: 0.9, speed: -900))
    }

    func testSpringVelocity() {
        // Verso il bersaglio: velocità relativa alla distanza.
        XCTAssertEqual(FullDock.springVelocity(velocity: 1, from: 0.5, to: 1), 2, accuracy: 0.0001)
        XCTAssertEqual(FullDock.springVelocity(velocity: -1, from: 0.5, to: 0), 2, accuracy: 0.0001)
        // Contro il bersaglio o già arrivato: 0.
        XCTAssertEqual(FullDock.springVelocity(velocity: -1, from: 0.5, to: 1), 0)
        XCTAssertEqual(FullDock.springVelocity(velocity: 1, from: 0.99, to: 1), 0)
        // Mai oltre un tetto.
        XCTAssertEqual(FullDock.springVelocity(velocity: 5, from: 0.9, to: 1), 8)
    }

    func testDockTexts() {
        XCTAssertEqual(FullDockText.setOf(.work, 2, total: 3), "Set 2 di 3")
        XCTAssertEqual(FullDockText.thenSet(.work, 2, total: 3), "Poi set 2 di 3")
        XCTAssertEqual(FullDockText.thenSet(.approach, 1, total: 2), "Poi avv. 1 di 2")
        let split = SessionText.splitLabel("Recupero, di solito 2:10")
        XCTAssertEqual(split.title, "Recupero")
        XCTAssertEqual(split.detail, "di solito 2:10")
        XCTAssertEqual(SessionText.splitLabel("Recupero").detail, nil)
        XCTAssertEqual(SessionText.splitLabel("Recupero, fissato a 2:00").detail, "fissato a 2:00")
    }

    func testLastTime() {
        let done = [LastTime.Done(weight: 62.5, reps: 9), LastTime.Done(weight: 62.5, reps: 8)]
        XCTAssertEqual(LastTime.set(workIndex: 1, in: done)?.reps, 8)
        XCTAssertNil(LastTime.set(workIndex: 2, in: done))
        XCTAssertNil(LastTime.set(workIndex: -1, in: done))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 12))!
        XCTAssertEqual(LastTime.dateText(date, calendar: calendar), "19 nov")
    }
}

final class RecordSetsTests: XCTestCase {
    func testRunningRecord() {
        // Prima 100: il 2° set (105) è record, il 3° (103) no, il 4° (110) sì.
        let scores: [Double?] = [98, 105, 103, 110]
        XCTAssertEqual(RecordSets.beating(scores: scores, previousBest: 100), [1, 3])
    }

    func testSkippedAndFirstTime() {
        // Set che non contano (nil) si saltano, ma restano nelle posizioni.
        XCTAssertEqual(RecordSets.beating(scores: [nil, 120, nil], previousBest: 100), [1])
        // Senza volte prima non c'è record.
        XCTAssertEqual(RecordSets.beating(scores: [120, 130], previousBest: nil), [])
        // Pari al record non lo batte.
        XCTAssertEqual(RecordSets.beating(scores: [100], previousBest: 100), [])
    }
}
