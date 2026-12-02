import XCTest
@testable import PernoCore

final class LiveActivityTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    override func setUp() {
        super.setUp()
        Units.unit = .kilograms
        Units.step = PlateStep.standard
    }

    private func input(_ phase: SessionPhase, mode: RestMode = .stopwatch, exercise: String? = "Chest press",
                       kind: SetKind = .work, number: Int = 2, canPostpone: Bool = false,
                       awaitingChoice: Bool = false) -> LiveActivityInput {
        LiveActivityInput(phase: phase, routine: "Upper body", exercise: exercise, exerciseWorkSets: 3,
                          setKind: kind, setNumber: number, weight: 62.5, reps: 10, restMode: mode,
                          restDuration: 130, restLabel: "Recupero, di solito 2:10", countdownSeconds: 3,
                          canPostpone: canPostpone, awaitingChoice: awaitingChoice, sessionStart: t0,
                          workSetsDone: 14, workSetsTotal: 14)
    }

    func testWarmUp() {
        let state = LiveActivityText.state(for: input(.warmUp(since: t0)), now: t0)
        XCTAssertEqual(state.tone, .warmUp)
        XCTAssertEqual(state.label, "Riscaldamento in corso")
        XCTAssertEqual(state.title, "Poi Chest press")
        XCTAssertEqual(state.setLabel, "3 set")
        XCTAssertNil(state.setValue)
        XCTAssertEqual(state.primary, LiveActivityButton("Riscaldamento fatto", .endWarmUp))
        XCTAssertEqual(state.secondary, LiveActivityButton("Salta", .skipWarmUp))
        XCTAssertNil(state.timerEnd)
    }

    func testChangeoverWithPostpone() {
        let state = LiveActivityText.state(for: input(.changeover(since: t0), kind: .approach, number: 1,
                                                      canPostpone: true), now: t0)
        XCTAssertEqual(state.tone, .changeover)
        XCTAssertEqual(state.label, "Cambio esercizio")
        XCTAssertEqual(state.setLabel, "Avv. 1")
        XCTAssertEqual(state.setValue, "62,5 × 10")
        XCTAssertEqual(state.primary, LiveActivityButton("Inizia avvicinamento 1", .start))
        XCTAssertEqual(state.secondary, LiveActivityButton("Rimanda", .postpone))
    }

    func testFreeSessionAwaitingChoice() {
        let state = LiveActivityText.state(for: input(.changeover(since: t0), exercise: nil, awaitingChoice: true),
                                           now: t0)
        XCTAssertEqual(state.title, "Nessun esercizio")
        XCTAssertEqual(state.setLabel, "Sessione libera")
        XCTAssertEqual(state.primary, LiveActivityButton("Scegli esercizi", .open))
        XCTAssertNil(state.secondary)
    }

    func testRestAfterApproachHasWarmTone() {
        // I28: il recupero dopo un avvicinamento ha la tinta calda, con gli stessi testi e pulsanti del recupero.
        var after = input(.rest(since: t0), mode: .countdown, kind: .work, number: 1)
        after.afterApproach = true
        after.restDuration = 60
        let warm = LiveActivityText.state(for: after, now: t0)
        XCTAssertEqual(warm.tone, .restAfterApproach)
        XCTAssertEqual(warm.timerEnd, t0.addingTimeInterval(60))
        XCTAssertEqual(warm.secondary, LiveActivityButton("+15 s", .addFifteen))
        after.afterApproach = false
        XCTAssertEqual(LiveActivityText.state(for: after, now: t0).tone, .rest)
    }

    func testRestAfterApproachKeepsToneInStopwatchMode() {
        var after = input(.rest(since: t0), mode: .stopwatch)
        after.afterApproach = true
        XCTAssertEqual(LiveActivityText.state(for: after, now: t0).tone, .restAfterApproach)
    }

    func testCountdownShowsTheSetWithClockFromTheEnd() {
        // I3: durante il 3-2-1 la card è già allo stato del set, con l'orologio che parte dalla fine del 3-2-1.
        let since = t0.addingTimeInterval(100)
        for kind in [PauseKind.rest, .changeover] {
            let state = LiveActivityText.state(
                for: input(.countdown(since: since, pauseStart: t0, pauseKind: kind)), now: since)
            XCTAssertEqual(state.tone, .inSet)
            XCTAssertEqual(state.label, "Set 2 in corso")
            XCTAssertEqual(state.timerStart, Countdown.end(since: since))
            XCTAssertNil(state.timerEnd)
            XCTAssertFalse(state.bigTimer)
            XCTAssertEqual(state.primary, LiveActivityButton("Set 2 fatto", .setDone))
        }
        // Stessa card dopo lo zero: nessun salto quando la sessione passa davvero a «set in corso».
        let after = LiveActivityText.state(for: input(.inSet(since: Countdown.end(since: since))),
                                           now: Countdown.end(since: since))
        let during = LiveActivityText.state(
            for: input(.countdown(since: since, pauseStart: t0, pauseKind: .rest)), now: since)
        XCTAssertEqual(during, after)
    }

    func testInSet() {
        let state = LiveActivityText.state(for: input(.inSet(since: t0)), now: t0)
        XCTAssertEqual(state.tone, .inSet)
        XCTAssertEqual(state.label, "Set 2 in corso")
        XCTAssertEqual(state.setLabel, "Set 2, obiettivo")
        XCTAssertEqual(state.primary, LiveActivityButton("Set 2 fatto", .setDone))
        XCTAssertNil(state.secondary)
    }

    func testRestStopwatch() {
        let state = LiveActivityText.state(for: input(.rest(since: t0)), now: t0.addingTimeInterval(500))
        XCTAssertEqual(state.label, "Recupero, di solito 2:10")
        XCTAssertNil(state.timerEnd)
        XCTAssertFalse(state.showsProgress)
        XCTAssertEqual(state.primary, LiveActivityButton("Inizia set 2", .start))
        XCTAssertNil(state.secondary)
        XCTAssertNil(LiveActivityText.nextChange(for: input(.rest(since: t0)), now: t0))
    }

    func testRestCountdownThenOvertime() {
        let rest = input(.rest(since: t0), mode: .countdown)
        let running = LiveActivityText.state(for: rest, now: t0.addingTimeInterval(60))
        XCTAssertEqual(running.timerEnd, t0.addingTimeInterval(130))
        XCTAssertTrue(running.showsProgress)
        XCTAssertNil(running.timerPrefix)
        XCTAssertEqual(running.secondary, LiveActivityButton("+15 s", .addFifteen))
        XCTAssertEqual(LiveActivityText.nextChange(for: rest, now: t0), t0.addingTimeInterval(130))

        let over = LiveActivityText.state(for: rest, now: t0.addingTimeInterval(142))
        XCTAssertEqual(over.label, "Recupero finito, tempo in più")
        XCTAssertEqual(over.timerPrefix, "+")
        XCTAssertNil(over.secondary)
        XCTAssertEqual(over.primary, LiveActivityButton("Inizia set 2", .start))
        XCTAssertNil(LiveActivityText.nextChange(for: rest, now: t0.addingTimeInterval(142)))
    }

    func testFinished() {
        let state = LiveActivityText.state(for: input(.finished), now: t0)
        XCTAssertEqual(state.tone, .finished)
        XCTAssertEqual(state.label, "Tutti i set fatti")
        XCTAssertEqual(state.title, "Upper body")
        XCTAssertEqual(state.setLabel, "14 set su 14")
        XCTAssertEqual(state.timerStart, t0)
        XCTAssertEqual(state.primary, LiveActivityButton("Vai al riepilogo", .open))
    }

    func testRestOverBody() {
        XCTAssertEqual(LiveActivityText.restOverBody(setName: "Set 2", exercise: "Chest press", value: "62,5 × 10"),
                       "Set 2 di Chest press, 62,5 × 10.")
        XCTAssertEqual(LiveActivityText.restOverBody(setName: "Set 2", exercise: "Chest press", value: nil),
                       "Set 2 di Chest press.")
    }

    func testStateRoundTripsThroughJSON() throws {
        let state = LiveActivityText.state(for: input(.rest(since: t0), mode: .countdown), now: t0)
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(LiveActivityState.self, from: data), state)
    }

    // MARK: Pausa (F1)

    func testPausedCardShowsFrozenTimeAndResume() {
        var paused = input(.rest(since: t0), mode: .countdown)
        paused.pausedTime = "1:24"
        let state = LiveActivityText.state(for: paused, now: t0.addingTimeInterval(500))
        XCTAssertEqual(state.tone, .paused)
        XCTAssertEqual(state.label, "In pausa")
        XCTAssertEqual(state.frozenTime, "1:24")
        XCTAssertEqual(state.title, "Chest press")
        XCTAssertEqual(state.primary, LiveActivityButton("Riprendi", .resume))
        XCTAssertNil(state.secondary)
        XCTAssertFalse(state.showsProgress)
        XCTAssertNil(state.timerEnd)
    }

    func testPausedCardWithoutExerciseHasNoSet() {
        var paused = input(.changeover(since: t0), exercise: nil)
        paused.pausedTime = "0:10"
        let state = LiveActivityText.state(for: paused, now: t0)
        XCTAssertEqual(state.tone, .paused)
        XCTAssertEqual(state.setLabel, "")
        XCTAssertNil(state.setValue)
    }

    func testNoScheduledChangeWhilePaused() {
        var paused = input(.rest(since: t0), mode: .countdown)
        XCTAssertNotNil(LiveActivityText.nextChange(for: paused, now: t0))
        paused.pausedTime = "0:30"
        XCTAssertNil(LiveActivityText.nextChange(for: paused, now: t0))
    }
}

final class NextExerciseTests: XCTestCase {
    func testTexts() {
        XCTAssertEqual(NextExerciseText.detail(sets: 3, repsMin: 8, repsMax: 12), "3 set da 8 a 12")
        XCTAssertEqual(NextExerciseText.detail(sets: 4, repsMin: 10, repsMax: 10), "4 set da 10")
        XCTAssertEqual(NextExerciseText.detail(sets: 3, repsMin: 8, repsMax: 12, seconds: 45), "3 set da 0:45")
        XCTAssertEqual(NextExerciseText.subtitle(exercise: "Lat machine", detail: "3 set da 8 a 12"),
                       "Poi Lat machine, 3 set da 8 a 12")
        XCTAssertEqual(NextExerciseText.goTo("Lat machine"), "Vai a Lat machine")
    }

    func testCardOffersGoToNext() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let input = LiveActivityInput(phase: .changeover(since: t0), routine: "Upper body", exercise: "Lat machine",
                                      exerciseWorkSets: 3, setKind: .approach, setNumber: 1, weight: 30, reps: 10,
                                      restMode: .stopwatch, restDuration: 120, restLabel: "Recupero",
                                      countdownSeconds: 3, canPostpone: true, awaitingChoice: false,
                                      sessionStart: t0, workSetsDone: 3, workSetsTotal: 12,
                                      awaitingNext: true, nextDetail: "3 set da 8 a 12")
        let state = LiveActivityText.state(for: input, now: t0)
        XCTAssertEqual(state.tone, .changeover)
        XCTAssertEqual(state.label, "Cambio esercizio")
        XCTAssertEqual(state.title, "Poi Lat machine")
        XCTAssertEqual(state.setLabel, "3 set da 8 a 12")
        XCTAssertNil(state.setValue)
        XCTAssertEqual(state.timerStart, t0)
        XCTAssertEqual(state.primary, LiveActivityButton("Vai a Lat machine", .goToNext))
        XCTAssertNil(state.secondary)
    }
}
