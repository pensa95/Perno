import Foundation

/// Pacco della macchina (I18): i pesi che un esercizio può davvero avere. Da `min` ad `max` ogni `plate`
/// chili; con il «pesetto in più» (`extra`) ogni piastra può avere anche il pesetto (45, 47,5, 50…).
/// Tutto in chili. Senza pacco (Libero) i pesi seguono il passo dei dischi, come prima.
public struct WeightStack: Equatable, Sendable {
    public static let plateRange: ClosedRange<Double> = 0.5...50
    public static let weightRange: ClosedRange<Double> = 0...500
    public static let defaultMin = 5.0
    public static let defaultMax = 100.0
    public static let defaultPlate = 5.0
    /// Passo dei campi del foglio (chili).
    public static let editStep = 0.5

    public var min: Double
    public var max: Double
    public var plate: Double
    /// Pesetto in più (facoltativo): `nil` = nessuno.
    public var extra: Double?

    /// `nil` se i valori non formano un pacco (piastra a zero, massimo sotto il minimo…).
    public init?(min: Double, max: Double, plate: Double, extra: Double? = nil) {
        guard plate >= Self.plateRange.lowerBound, min >= 0, max >= min,
              (max - min) / plate <= 1000 else { return nil }
        if let extra, extra <= 0 || extra >= plate { return nil }
        self.min = min
        self.max = max
        self.plate = plate
        self.extra = extra
    }

    /// Pesi disponibili, dal più leggero: ogni piastra e, con il pesetto, ogni piastra più il pesetto
    /// (esclusa l'ultima: sopra il massimo la macchina non ha altre piastre).
    public var weights: [Double] {
        var result: [Double] = []
        let count = Int(((max - min) / plate + 0.0001).rounded(.down))
        for index in 0...count {
            let base = min + Double(index) * plate
            result.append(base)
            if let extra, base + extra <= max + 0.0001, index < count {
                result.append(base + extra)
            }
        }
        return result
    }

    /// Primo peso sopra `weight`; `nil` se è già il massimo.
    public func next(after weight: Double) -> Double? {
        weights.first { $0 > weight + 0.001 }
    }

    /// Ultimo peso sotto `weight`; `nil` se è già il minimo.
    public func previous(before weight: Double) -> Double? {
        weights.last { $0 < weight - 0.001 }
    }

    /// Il peso disponibile più vicino (a pari distanza, il più leggero).
    public func nearest(to weight: Double) -> Double {
        weights.min { abs($0 - weight) < abs($1 - weight) - 0.0001 } ?? weight
    }

    /// − e + del peso in sessione: da peso disponibile a peso disponibile. Un peso fuori dal pacco (storico di
    /// prima, o libero) va prima al disponibile più vicino in quella direzione. Ai due estremi resta dov'è.
    public func stepped(_ weight: Double, by direction: Int) -> Double {
        if direction > 0 { return next(after: weight) ?? weight }
        if direction < 0 { return previous(before: weight) ?? weight }
        return weight
    }

    /// Il peso è uno di quelli disponibili.
    public func contains(_ weight: Double) -> Bool {
        weights.contains { abs($0 - weight) < 0.001 }
    }
}

public enum WeightStackText {
    /// «Oggi 55 kg. Quando arrivi a 12 in tutti i set, la volta dopo l'app propone 57,5 kg e riparte da 8
    /// ripetizioni.» `next` nil (già al massimo del pacco): resta al peso di oggi.
    public static func preview(today: Double?, next: Double?, repsMax: Int, repsMin: Int, unit: String,
                               format: (Double) -> String) -> String {
        guard let today else {
            return "Oggi scegli tu il peso. Dalla prossima volta l'app propone il peso disponibile successivo."
        }
        let head = "Oggi \(format(today)) \(unit)."
        guard let next else {
            return "\(head) Sei al peso più alto del pacco: arrivato a \(repsMax) in tutti i set, resti qui."
        }
        return "\(head) Quando arrivi a \(repsMax) in tutti i set, la volta dopo l'app propone \(format(next)) \(unit) e riparte da \(repsMin) ripetizioni."
    }

    /// Pesi da mostrare nell'anteprima: una finestra attorno al peso di oggi (fino a 4 prima e 4 dopo).
    public static func window(_ weights: [Double], around today: Double?, before: Int = 4, after: Int = 4) -> [Double] {
        guard !weights.isEmpty else { return [] }
        let center: Int
        if let today {
            center = weights.indices.min { abs(weights[$0] - today) < abs(weights[$1] - today) } ?? 0
        } else {
            center = 0
        }
        let start = Swift.max(0, center - before)
        let end = Swift.min(weights.count, center + after + 1)
        return Array(weights[start..<end])
    }
}
