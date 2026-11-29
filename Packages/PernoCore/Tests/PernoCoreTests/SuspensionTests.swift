import XCTest
@testable import PernoCore

final class SuspensionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 100_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testOverlapAndActive() {
        var log = SuspensionLog()
        log.suspend(at: at(60))
        log.resume(at: at(120))
        XCTAssertEqual(log.overlap(from: at(0), to: at(300)), 60)
        XCTAssertEqual(log.active(from: at(0), to: at(300)), 240)
        // Intervallo solo in parte nella pausa.
        XCTAssertEqual(log.overlap(from: at(90), to: at(200)), 30)
        XCTAssertEqual(log.overlap(from: at(130), to: at(200)), 0)
    }

    func testOpenSuspensionFreezesTime() {
        var log = SuspensionLog()
        log.suspend(at: at(60))
        XCTAssertTrue(log.isSuspended)
        XCTAssertEqual(log.suspendedSince, at(60))
        // Con la pausa aperta il tempo che conta resta fermo, qualunque sia «adesso».
        XCTAssertEqual(log.active(from: at(0), to: at(100)), 60)
        XCTAssertEqual(log.active(from: at(0), to: at(500)), 60)
        XCTAssertEqual(log.total(until: at(500)), 440)
        log.resume(at: at(500))
        XCTAssertFalse(log.isSuspended)
        XCTAssertEqual(log.active(from: at(0), to: at(560)), 120)
    }

    func testAnchorShiftsStartByPausedTime() {
        var log = SuspensionLog()
        log.suspend(at: at(60))
        log.resume(at: at(120))
        let anchor = log.anchor(at(0), now: at(300))
        XCTAssertEqual(anchor, at(60))
        XCTAssertEqual(at(300).timeIntervalSince(anchor), 240)
        // Una data dopo la pausa non cambia.
        XCTAssertEqual(log.anchor(at(130), now: at(300)), at(130))
    }

    func testDoubleSuspendAndResumeAreIgnored() {
        var log = SuspensionLog()
        log.resume(at: at(10))
        XCTAssertTrue(log.intervals.isEmpty)
        log.suspend(at: at(20))
        log.suspend(at: at(30))
        XCTAssertEqual(log.intervals.count, 1)
        log.resume(at: at(40))
        log.resume(at: at(50))
        XCTAssertEqual(log.intervals.first?.end, at(40))
    }

    func testEncodingRoundTrip() {
        var log = SuspensionLog()
        log.suspend(at: at(60))
        log.resume(at: at(120))
        log.suspend(at: at(400))
        let copy = SuspensionLog(encoded: log.encoded)
        XCTAssertEqual(copy, log)
        XCTAssertTrue(copy.isSuspended)
        XCTAssertEqual(SuspensionLog(encoded: nil), SuspensionLog())
        XCTAssertEqual(SuspensionLog(encoded: ""), SuspensionLog())
        XCTAssertEqual(SuspensionLog(encoded: "garbage"), SuspensionLog())
    }

    func testSummaryText() {
        XCTAssertNil(SuspensionText.summary(10))
        XCTAssertEqual(SuspensionText.summary(360), "in pausa 6 min")
        XCTAssertEqual(SuspensionText.summary(40), "in pausa 1 min")
    }

    // MARK: Nella macchina

    private func machine() -> SessionMachine {
        let planned = PlannedExercise(name: "Chest press",
                                      sets: [PlannedSet(kind: .work, weight: 60, reps: 10),
                                             PlannedSet(kind: .work, weight: 60, reps: 10)])
        return SessionMachine(exercises: [planned], warmUp: false, at: t0)
    }

    func testSetDurationAndRestSkipSuspendedTime() throws {
        var m = machine()
        try m.start(at: at(10))
        try m.countdownFinished(at: at(13))
        // Il set dura 40 s, di cui 15 in pausa.
        try m.suspend(at: at(20))
        m.resumeFromSuspension(at: at(35))
        try m.setDone(at: at(53))
        XCTAssertEqual(m.completedSets.last?.duration ?? 0, 25, accuracy: 0.001)
        // Recupero di 60 s con 20 s di pausa.
        try m.suspend(at: at(70))
        m.resumeFromSuspension(at: at(90))
        try m.start(at: at(113))
        try m.countdownFinished(at: at(116))
        let rest = m.pauses.first { $0.kind == .rest }
        XCTAssertEqual(rest?.duration ?? 0, 40, accuracy: 0.001)
    }

    func testCannotSuspendDuringCountdownOrWhenFinished() throws {
        var m = machine()
        try m.start(at: at(10))
        XCTAssertThrowsError(try m.suspend(at: at(11)))
        try m.cancelCountdown()
        XCTAssertNoThrow(try m.suspend(at: at(12)))
        XCTAssertTrue(m.isSuspended)
    }
}
