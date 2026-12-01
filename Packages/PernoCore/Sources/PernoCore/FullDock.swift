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

// MARK: - Un solo dock che segue il dito (I7)

extension FullDock {
    /// Quanto il dock può uscire oltre la corsa (in frazione della corsa) trascinando: resistenza elastica.
    public static let resistanceLimit = 0.12
    /// Velocità (corse al secondo) da cui il gesto decide da solo, senza guardare dov'è il dock.
    public static let flickVelocity = 1.0
    /// Quanto avanti si proietta il gesto al rilascio, in secondi.
    public static let projection = 0.25

    /// Resistenza oltre la corsa: dentro 0…1 non cambia niente, fuori cresce sempre meno (al massimo `resistanceLimit`).
    public static func resisted(_ raw: Double) -> Double {
        let limit = resistanceLimit
        func stretch(_ distance: Double) -> Double { limit * (1 - exp(-distance / limit)) }
        if raw < 0 { return -stretch(-raw) }
        if raw > 1 { return 1 + stretch(raw - 1) }
        return raw
    }

    /// Avanzamento del dock (0 = piccolo, 1 = a schermo intero) mentre il dito si muove.
    /// - `start`: avanzamento a inizio gesto; `translationY`: spostamento del dito (negativo = in su);
    /// - `travel`: corsa del dock in punti (altezza dello schermo meno quella del dock piccolo).
    public static func progress(start: Double, translationY: Double, travel: Double) -> Double {
        guard travel > 1 else { return start }
        return resisted(start - translationY / travel)
    }

    /// Al rilascio: aperto o chiuso. Un gesto veloce decide da solo; altrimenti si guarda dove arriverebbe
    /// il dock dopo `projection` secondi, aperto da metà corsa in su.
    /// `velocity` in corse al secondo (positiva = il dock sale).
    public static func shouldOpen(progress: Double, velocity: Double) -> Bool {
        if abs(velocity) >= flickVelocity { return velocity > 0 }
        return progress + velocity * projection >= 0.5
    }

    /// Velocità per la molla al rilascio: corse al secondo divise per la distanza ancora da fare
    /// (la molla la vuole in frazione del suo percorso). Poca distanza o verso opposto: 0.
    public static func springVelocity(velocity: Double, from progress: Double, to target: Double) -> Double {
        let distance = target - progress
        guard abs(distance) > 0.02 else { return 0 }
        let relative = velocity / distance
        return relative > 0 ? min(relative, 8) : 0
    }
}

/// Testi del dock a schermo intero.
public enum FullDockText {
    /// «Set 2 · 62,5 kg × 10», «Avv. 1 · 30 kg × 10».
    public static func repsLine(_ kind: SetKind, _ number: Int, weight: Double, reps: Int) -> String {
        "\(SessionText.shortName(kind, number)) · \(Units.show(weight)) \(Units.unit.symbol) × \(reps)"
    }

    /// «Set 2 di 3», «Avv. 1 di 2».
    public static func setOf(_ kind: SetKind, _ number: Int, total: Int) -> String {
        "\(SessionText.shortName(kind, number)) di \(total)"
    }

    /// «Poi set 2 di 3», «Poi avv. 1 di 2» (dock grande nel recupero).
    public static func thenSet(_ kind: SetKind, _ number: Int, total: Int) -> String {
        let name = setOf(kind, number, total: total)
        return "Poi " + name.prefix(1).lowercased() + name.dropFirst()
    }

    /// «Set 1 · 0:45», con il peso «Set 1 · 0:45 · 10 kg».
    public static func timedLine(_ kind: SetKind, _ number: Int, seconds: Int, weight: Double?) -> String {
        var line = "\(SessionText.shortName(kind, number)) · \(Clock.text(Double(seconds)))"
        if let weight { line += " · \(Units.show(weight)) \(Units.unit.symbol)" }
        return line
    }
}
