import Foundation

/// «La volta scorsa» di un set (dock grande, I9; colonna delle piastre, I11): il set di lavoro nella stessa
/// posizione dell'ultima sessione chiusa in cui l'esercizio aveva set fatti.
public enum LastTime {
    /// Set di lavoro fatto la volta scorsa.
    public struct Done: Equatable, Sendable {
        public var weight: Double?
        public var reps: Int?
        public var seconds: Int?

        public init(weight: Double?, reps: Int?, seconds: Int? = nil) {
            self.weight = weight
            self.reps = reps
            self.seconds = seconds
        }
    }

    /// Il set di lavoro di oggi in posizione `workIndex` (0 = primo, avvicinamenti esclusi); `nil` se la
    /// volta scorsa quel set non c'era.
    public static func set(workIndex: Int, in done: [Done]) -> Done? {
        done.indices.contains(workIndex) ? done[workIndex] : nil
    }

    /// «19 nov».
    public static func dateText(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "").lowercased()
    }
}

/// Set che hanno battuto il record dell'esercizio (coppa sulla piastra, I12).
public enum RecordSets {
    /// Posizioni, nell'elenco `scores`, dei set che battono il record. `scores` ha un valore per ogni set della
    /// sessione nell'ordine in cui si fanno (massimale stimato, a tempo i secondi), `nil` per quelli che non contano
    /// (avvicinamenti, non fatti, peso o ripetizioni a zero). Un set batte il record se supera il migliore delle
    /// volte prima **e** i set di oggi che lo precedono. Senza una volta prima (`previousBest` nil) non c'è record:
    /// la prima volta non lo è.
    public static func beating(scores: [Double?], previousBest: Double?) -> Set<Int> {
        guard var best = previousBest else { return [] }
        var result = Set<Int>()
        for (position, score) in scores.enumerated() {
            guard let score, score > best + 0.001 else { continue }
            best = score
            result.insert(position)
        }
        return result
    }
}
