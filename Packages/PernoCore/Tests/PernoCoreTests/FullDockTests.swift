import XCTest
@testable import PernoCore

final class FullDockTests: XCTestCase {
    private let t = Date(timeIntervalSince1970: 1_000)
    private var rest: SessionPhase { .rest(since: t) }
    private var changeover: SessionPhase { .changeover(since: t) }
    private var countdown: SessionPhase { .countdown(since: t, pauseStart: t, pauseKind: .rest) }
    private var inSet: SessionPhase { .inSet(since: t) }

    func testOpensAtStartAndClosesAtSetDone() {
        var dock = FullDock()
        dock.phaseChanged(from: rest, to: countdown, enabled: true)
        XCTAssertTrue(dock.isOpen)
        dock.phaseChanged(from: countdown, to: inSet, enabled: true)
        XCTAssertTrue(dock.isOpen)
        dock.phaseChanged(from: inSet, to: rest, enabled: true)
        XCTAssertFalse(dock.isOpen)
    }

    func testClosesWhenCountdownIsCancelledOrSessionEnds() {
        var dock = FullDock()
        dock.phaseChanged(from: changeover, to: countdown, enabled: true)
        dock.phaseChanged(from: countdown, to: changeover, enabled: true)
        XCTAssertFalse(dock.isOpen)
        dock.pulledUp(phase: rest, enabled: true)
        dock.phaseChanged(from: rest, to: .finished, enabled: true)
        XCTAssertFalse(dock.isOpen)
    }

    func testPulledDownStaysSmallUntilNextSet() {
        var dock = FullDock()
        dock.phaseChanged(from: rest, to: countdown, enabled: true)
        dock.phaseChanged(from: countdown, to: inSet, enabled: true)
        dock.pulledDown(phase: inSet)
        XCTAssertFalse(dock.isOpen)
        dock.phaseChanged(from: inSet, to: rest, enabled: true)
        XCTAssertFalse(dock.isOpen)
        dock.phaseChanged(from: rest, to: countdown, enabled: true)
        XCTAssertTrue(dock.isOpen)
    }

    func testNoPullDownDuringCountdown() {
        var dock = FullDock()
        dock.phaseChanged(from: rest, to: countdown, enabled: true)
        dock.pulledDown(phase: countdown)
        XCTAssertTrue(dock.isOpen)
    }

    func testPulledUpInAnyPhaseAndStaysThroughPhases() {
        var dock = FullDock()
        dock.pulledUp(phase: rest, enabled: true)
        XCTAssertTrue(dock.isOpen)
        dock.phaseChanged(from: rest, to: countdown, enabled: true)
        XCTAssertTrue(dock.isOpen)
    }

    func testDisabledNeverOpens() {
        var dock = FullDock()
        dock.phaseChanged(from: rest, to: countdown, enabled: false)
        dock.pulledUp(phase: rest, enabled: false)
        XCTAssertFalse(dock.isOpen)
    }

    func testSwipeDirection() {
        XCTAssertEqual(FullDock.swipe(translationX: 4, translationY: -80), .up)
        XCTAssertEqual(FullDock.swipe(translationX: 0, translationY: 80), .down)
        XCTAssertEqual(FullDock.swipe(translationX: 0, translationY: 30), .none)
        XCTAssertEqual(FullDock.swipe(translationX: 90, translationY: 70), .none)
    }

    func testLines() {
        let salvata = Units.unit
        Units.unit = .kilograms
        defer { Units.unit = salvata }
        XCTAssertEqual(FullDockText.repsLine(.work, 2, weight: 62.5, reps: 10), "Set 2 · 62,5 kg × 10")
        XCTAssertEqual(FullDockText.repsLine(.approach, 1, weight: 30, reps: 10), "Avv. 1 · 30 kg × 10")
        XCTAssertEqual(FullDockText.timedLine(.work, 1, seconds: 45, weight: nil), "Set 1 · 0:45")
        XCTAssertEqual(FullDockText.timedLine(.work, 1, seconds: 45, weight: 10), "Set 1 · 0:45 · 10 kg")
    }
}
