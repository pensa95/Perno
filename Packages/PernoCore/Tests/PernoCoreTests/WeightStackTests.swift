import XCTest
@testable import PernoCore

final class WeightStackTests: XCTestCase {
    private func stack(extra: Double? = 2.5) -> WeightStack {
        WeightStack(min: 5, max: 100, plate: 5, extra: extra)!
    }

    func testWeights() {
        let withExtra = stack().weights
        XCTAssertEqual(Array(withExtra.prefix(5)), [5, 7.5, 10, 12.5, 15])
        XCTAssertEqual(withExtra.last, 100)
        XCTAssertTrue(withExtra.contains(97.5))
        XCTAssertEqual(stack(extra: nil).weights.count, 20)
        XCTAssertEqual(stack(extra: nil).weights.last, 100)
    }

    func testInvalid() {
        XCTAssertNil(WeightStack(min: 50, max: 10, plate: 5))
        XCTAssertNil(WeightStack(min: 0, max: 10, plate: 0))
        XCTAssertNil(WeightStack(min: 0, max: 10, plate: 5, extra: 5))
    }

    func testNextPreviousNearest() {
        let machine = stack()
        XCTAssertEqual(machine.next(after: 55), 57.5)
        XCTAssertEqual(machine.previous(before: 55), 52.5)
        XCTAssertNil(machine.next(after: 100))
        XCTAssertNil(machine.previous(before: 5))
        XCTAssertEqual(machine.nearest(to: 56), 55)
        XCTAssertEqual(machine.nearest(to: 56.5), 57.5)
        // Un peso fuori dal pacco va al disponibile successivo / precedente.
        XCTAssertEqual(machine.stepped(56, by: 1), 57.5)
        XCTAssertEqual(machine.stepped(56, by: -1), 55)
        XCTAssertEqual(machine.stepped(100, by: 1), 100)
    }

    func testProgressionUsesNextAvailableWeight() {
        let machine = stack()
        let last = (0..<3).map { _ in Progression.WorkSet(weight: 55, reps: 12, feeling: .light) }
        XCTAssertEqual(Progression.decide(history: [last], workSets: 3, repsMin: 8, repsMax: 12, step: 2.5,
                                          stack: machine), .increase(to: 57.5))
        // Senza pacco resta il passo dei dischi.
        XCTAssertEqual(Progression.decide(history: [last], workSets: 3, repsMin: 8, repsMax: 12, step: 2.5),
                       .increase(to: 57.5))
        let big = WeightStack(min: 10, max: 100, plate: 10)!
        XCTAssertEqual(Progression.decide(history: [last], workSets: 3, repsMin: 8, repsMax: 12, step: 2.5,
                                          stack: big), .increase(to: 60))
        // Al peso più alto del pacco non si sale.
        let top = (0..<3).map { _ in Progression.WorkSet(weight: 100, reps: 12, feeling: .light) }
        XCTAssertEqual(Progression.decide(history: [top], workSets: 3, repsMin: 8, repsMax: 12, step: 2.5,
                                          stack: machine), .holdFeeling)
    }

    func testPlanAfterJumpRestartsFromMinimumAndRoundsApproaches() {
        let big = WeightStack(min: 10, max: 100, plate: 10)!
        let last = (0..<3).map { _ in Progression.WorkSet(weight: 50, reps: 12, feeling: .light) }
        let plan = SessionPlanner.plan(workSets: 3, repsMin: 8, repsMax: 12, approaches: 2,
                                       history: [last], step: 2.5, stack: big)
        XCTAssertEqual(plan.filter { $0.kind == .work }.map(\.weight), [60, 60, 60])
        XCTAssertEqual(plan.filter { $0.kind == .work }.map(\.reps), [8, 8, 8])
        // 50% e 75% di 60 → 30 e 45 → 40 disponibile? 45 è a pari distanza tra 40 e 50: il più leggero.
        XCTAssertEqual(plan.filter { $0.kind == .approach }.map(\.weight), [30, 40])
    }

    func testPreviewText() {
        let text = WeightStackText.preview(today: 55, next: 57.5, repsMax: 12, repsMin: 8, unit: "kg") {
            Weights.format($0)
        }
        XCTAssertEqual(text, "Oggi 55 kg. Quando arrivi a 12 in tutti i set, la volta dopo l'app propone 57,5 kg e riparte da 8 ripetizioni.")
        let window = WeightStackText.window(stack().weights, around: 55)
        XCTAssertEqual(window, [45, 47.5, 50, 52.5, 55, 57.5, 60, 62.5, 65])
    }
}
