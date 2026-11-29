import Foundation

/// Dock a schermo intero (E1). Si apre da solo al tocco su «Inizia set» (parte il 3-2-1 dentro il dock), resta
/// aperto per tutto il set e si riduce al «Set fatto» (o allo zero di un set a tempo). Si riduce a mano
/// trascinando in giù (e resta piccolo fino al set dopo), si apre a mano trascinando in su in qualsiasi fase.
public struct FullDock: Equatable, Sendable {
    public private(set) var isOpen = false

    public init() {}

    /// Un trascinamento verticale del dock: abbastanza lungo e più verticale che orizzontale.
    public enum Swipe: Equatable, Sendable { case up, down, none }

    /// Distanza minima del trascinamento, in punti.
    public static let swipeDistance: Double = 60

    public static func swipe(translationX: Double, translationY: Double) -> Swipe {
        guard abs(translationY) >= swipeDistance, abs(translationY) > abs(translationX) * 1.5 else { return .none }
        return translationY < 0 ? .up : .down
    }

    private static func isCountdown(_ phase: SessionPhase) -> Bool {
        if case .countdown = phase { return true }
        return false
    }

    private static func isInSet(_ phase: SessionPhase) -> Bool {
        if case .inSet = phase { return true }
        return false
    }

    /// Cambio di fase della sessione. Con l'interruttore spento il dock resta sempre piccolo.
    public mutating func phaseChanged(from old: SessionPhase, to new: SessionPhase, enabled: Bool) {
        guard enabled, new != .finished else {
            isOpen = false
            return
        }
        if Self.isCountdown(new), !Self.isCountdown(old) {
            isOpen = true // «Inizia set»: il 3-2-1 compare dentro il dock
        } else if Self.isCountdown(old), !Self.isCountdown(new), !Self.isInSet(new) {
            isOpen = false // 3-2-1 annullato
        } else if Self.isInSet(old), !Self.isInSet(new) {
            isOpen = false // «Set fatto» o set a tempo arrivato a zero
        }
    }

    /// Trascinamento in giù: abbassa solo il dock. Non vale durante il 3-2-1 (c'è «Annulla»).
    public mutating func pulledDown(phase: SessionPhase) {
        guard !Self.isCountdown(phase) else { return }
        isOpen = false
    }

    /// Trascinamento in su sul dock piccolo, in qualsiasi fase di una sessione ancora aperta.
    public mutating func pulledUp(phase: SessionPhase, enabled: Bool) {
        guard enabled, phase != .finished else { return }
        isOpen = true
    }
}

/// Testi del dock a schermo intero.
public enum FullDockText {
    /// «Set 2 · 62,5 kg × 10», «Avv. 1 · 30 kg × 10».
    public static func repsLine(_ kind: SetKind, _ number: Int, weight: Double, reps: Int) -> String {
        "\(SessionText.shortName(kind, number)) · \(Units.show(weight)) \(Units.unit.symbol) × \(reps)"
    }

    /// «Set 1 · 0:45», con il peso «Set 1 · 0:45 · 10 kg».
    public static func timedLine(_ kind: SetKind, _ number: Int, seconds: Int, weight: Double?) -> String {
        var line = "\(SessionText.shortName(kind, number)) · \(Clock.text(Double(seconds)))"
        if let weight { line += " · \(Units.show(weight)) \(Units.unit.symbol)" }
        return line
    }
}
