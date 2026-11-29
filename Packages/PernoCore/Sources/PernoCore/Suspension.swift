import Foundation

/// Pausa di tutta la sessione (F1): telefonate, spogliatoio. Il tempo in pausa non conta nella durata della
/// sessione né nei tempi di set, recupero e cambio. Il registro tiene gli intervalli di pausa; l'ultimo può
/// essere ancora aperto (sessione in pausa adesso). Si salva come testo (`encoded`) sulla sessione.
public struct SuspensionLog: Equatable, Sendable {
    public struct Interval: Equatable, Sendable {
        public var start: Date
        /// `nil` finché la sessione è in pausa.
        public var end: Date?

        public init(start: Date, end: Date? = nil) {
            self.start = start
            self.end = end
        }
    }

    public private(set) var intervals: [Interval]

    public init(intervals: [Interval] = []) {
        self.intervals = intervals
    }

    /// Da quando è in pausa; `nil` se la sessione non è in pausa.
    public var suspendedSince: Date? {
        guard let last = intervals.last, last.end == nil else { return nil }
        return last.start
    }

    public var isSuspended: Bool { suspendedSince != nil }

    public mutating func suspend(at now: Date) {
        guard !isSuspended else { return }
        intervals.append(Interval(start: now))
    }

    public mutating func resume(at now: Date) {
        guard let last = intervals.last, last.end == nil else { return }
        intervals[intervals.count - 1].end = max(now, last.start)
    }

    /// Secondi di pausa dentro l'intervallo da `from` a `to` (una pausa aperta arriva fino a `to`).
    public func overlap(from: Date, to: Date) -> TimeInterval {
        guard to > from else { return 0 }
        return intervals.reduce(0) { total, interval in
            let start = max(interval.start, from)
            let end = min(interval.end ?? to, to)
            return end > start ? total + end.timeIntervalSince(start) : total
        }
    }

    /// Tempo che conta da `from` a `to`, senza le pause. Con la sessione in pausa si ferma.
    public func active(from: Date, to: Date) -> TimeInterval {
        max(0, to.timeIntervalSince(from) - overlap(from: from, to: to))
    }

    /// Inizio spostato in avanti del tempo in pausa: `now − anchor(since, now)` è il tempo che conta, fermo
    /// durante la pausa. Per mostrare i tempi e calcolare le scadenze (fine recupero, fine set a tempo).
    public func anchor(_ since: Date, now: Date) -> Date {
        since.addingTimeInterval(overlap(from: since, to: now))
    }

    /// Totale delle pause fino a `now`.
    public func total(until now: Date) -> TimeInterval {
        intervals.reduce(0) { total, interval in
            let end = min(interval.end ?? now, now)
            return end > interval.start ? total + end.timeIntervalSince(interval.start) : total
        }
    }

    // MARK: Salvataggio

    /// «inizio|fine;inizio|» con date in secondi dal 1970 (fine vuota = ancora in pausa).
    public var encoded: String {
        intervals.map { interval in
            "\(Int(interval.start.timeIntervalSince1970 * 1000))|" +
                (interval.end.map { String(Int($0.timeIntervalSince1970 * 1000)) } ?? "")
        }.joined(separator: ";")
    }

    public init(encoded: String?) {
        guard let encoded, !encoded.isEmpty else {
            self.intervals = []
            return
        }
        self.intervals = encoded.split(separator: ";").compactMap { part in
            let fields = part.split(separator: "|", omittingEmptySubsequences: false)
            guard fields.count == 2, let start = Double(fields[0]) else { return nil }
            return Interval(start: Date(timeIntervalSince1970: start / 1000),
                            end: Double(fields[1]).map { Date(timeIntervalSince1970: $0 / 1000) })
        }
    }
}

/// Testi della pausa.
public enum SuspensionText {
    /// «in pausa 6 min»; `nil` sotto i 30 secondi.
    public static func summary(_ seconds: TimeInterval) -> String? {
        guard seconds >= 30 else { return nil }
        let minutes = max(1, Int((seconds / 60).rounded()))
        return "in pausa \(minutes) min"
    }
}
