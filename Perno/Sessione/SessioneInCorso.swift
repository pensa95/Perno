import Foundation
import Observation
import SwiftData
import PernoCore

/// Sessione aperta: tiene la macchina a stati di `PernoCore` e a ogni tocco scrive nel registro
/// (set fatti, pause misurate, ultimo tocco), così niente si perde se l'app si chiude.
@Observable
final class SessioneInCorso: Identifiable {
    let sessione: WorkoutSession
    /// Esercizi nell'ordine della scheda (gli indici della macchina puntano qui).
    private(set) var esercizi: [SessionExercise]
    /// Set di ogni esercizio, avvicinamenti prima (stessi indici della macchina).
    private(set) var set: [[SessionSet]]
    /// Set di lavoro dell'ultima volta, per «prima 60 × 12».
    private(set) var prima: [[(weight: Double, reps: Int)]]
    /// Set a tempo dell'ultima volta, per «prima 10 × 0:40» e «+5 s» (UI v5).
    private(set) var primaATempo: [[TimedSet]]
    /// Secondi del 3-2-1: sempre 3 (UI v6, vedi `Countdown`).
    let secondiContoAllaRovescia = Countdown.seconds

    private(set) var macchina: SessionMachine
    /// Recupero abituale dell'esercizio corrente; aggiornato a ogni tocco.
    private(set) var recuperoAbituale: TimeInterval? = nil
    /// Avviso dopo «Set fatto» (ripetizioni, riserva, Annulla); `nil` quando è chiuso.
    private(set) var avviso: Avviso? = nil
    /// Secondi in cui l'avviso resta aperto (15, D2): la scadenza è fissa, i tocchi non la spostano.
    static let durataAvviso: TimeInterval = NoticeText.duration

    /// Recupero in cronometro o alla rovescia dell'esercizio di adesso (UI v6, T14): scelto nell'esercizio
    /// della scheda e copiato nella sessione; il tocco sul tempo lo cambia solo per oggi.
    var modoRecupero: RestMode {
        dopoAvvicinamento ? .countdown : (esercizioCorrente?.restMode ?? .stopwatch)
    }

    /// Recupero dopo un avvicinamento (I13): 1:00 alla rovescia, mai da solo, fuori dal «di solito».
    var dopoAvvicinamento: Bool { macchina.restFollowsApproach }

    /// «Parti da solo a fine recupero» dell'esercizio di adesso (solo alla rovescia).
    var partiDaSolo: Bool {
        !dopoAvvicinamento && (esercizioCorrente?.autoStartAfterRest ?? false)
    }
    /// Secondi aggiunti con «+15 s» al recupero che inizia in `inizio`.
    private var aggiunta: (inizio: Date, secondi: TimeInterval)? = nil

    struct Avviso: Equatable {
        let esercizio: Int
        let set: Int
        var scadenza: Date
    }

    private let context: ModelContext
    /// Orario di «Rimanda» per esercizio (per «Macchinario occupato alle 18:20» nella scaletta).
    private(set) var rimandatiAlle: [Int: Date] = [:]
    private var setScritti = 0
    private var pauseScritte = 0

    let id: UUID
    /// Fotografia della scheda all'avvio o all'ultimo allineamento (T12): si applica solo quello che cambia.
    private var fotoScheda: [RoutineSync.EntrySnapshot] = []

    /// `riprendi`: sessione interrotta (app chiusa) che riparte dal set dopo l'ultimo «Set fatto»,
    /// con il recupero ricalcolato da adesso.
    init(sessione: WorkoutSession, riscaldamento: Bool = true, riprendi: Bool = false,
         alle ora: Date = .now, context: ModelContext) {
        self.sessione = sessione
        self.id = sessione.id
        self.fotoScheda = sessione.routine?.orderedEntries.compactMap(\.fotografia) ?? []
        self.context = context
        let esercizi = sessione.orderedExercises
        self.esercizi = esercizi
        let set = esercizi.map(\.orderedSets)
        self.set = set
        self.prima = esercizi.map { $0.exercise.map(WorkoutSession.ultimiSetDiLavoro) ?? [] }
        self.primaATempo = esercizi.map { voce in
            voce.isTimed ? (voce.exercise.map(WorkoutSession.ultimiSetATempo) ?? []) : []
        }
        let piano = zip(esercizi, set).map { esercizio, sets in
            PlannedExercise(name: esercizio.name, sets: sets.map {
                PlannedSet(kind: $0.kind, weight: $0.targetWeight, reps: $0.targetReps)
            })
        }
        let pausaSalvata = SuspensionLog(encoded: sessione.suspensionsRaw)
        if riprendi {
            var fatti: [CompletedSet] = []
            for (esercizio, sets) in set.enumerated() {
                for (indice, registrato) in sets.enumerated() {
                    guard let fine = registrato.endedAt, let peso = registrato.weight,
                          let ripetizioni = registrato.reps else { continue }
                    fatti.append(CompletedSet(exerciseIndex: esercizio, setIndex: indice, kind: registrato.kind,
                                              weight: peso, reps: ripetizioni,
                                              startedAt: registrato.startedAt ?? fine, endedAt: fine,
                                              suspended: pausaSalvata.overlap(from: registrato.startedAt ?? fine, to: fine)))
                }
            }
            let pause = sessione.orderedPauses.map { pausa in
                Pause(kind: pausa.kind,
                      exerciseIndex: esercizi.firstIndex { $0 === pausa.sessionExercise },
                      afterApproach: pausa.afterApproach, start: pausa.start, end: pausa.end,
                      suspended: pausaSalvata.overlap(from: pausa.start, to: pausa.end))
            }
            self.macchina = SessionMachine(resuming: piano, completed: fatti, pauses: pause,
                                           openEnded: sessione.isFree, at: ora)
            sessione.lastActivityAt = ora
        } else if sessione.isFree {
            self.macchina = SessionMachine(openEndedAt: sessione.startedAt, warmUp: riscaldamento)
        } else {
            self.macchina = SessionMachine(exercises: piano, warmUp: riscaldamento, at: sessione.startedAt)
        }
        macchina.restoreSuspensions(pausaSalvata)
        // Quello che è già nel registro non va riscritto.
        setScritti = macchina.completedSets.count
        pauseScritte = macchina.pauses.count
        aggiornaRecuperoAbituale()
    }

    // MARK: Lettura

    var fase: SessionPhase { macchina.phase }

    // MARK: Pausa della sessione (F1)

    /// La sessione è in pausa: i tempi sono fermi e lo schermo è velato.
    var inPausa: Bool { macchina.isSuspended }

    /// Da quando è in pausa.
    var inPausaDal: Date? { macchina.suspensions.suspendedSince }

    /// Tempo che conta da `inizio` a `ora`, senza le pause (fermo mentre la sessione è in pausa).
    func trascorso(da inizio: Date, a ora: Date) -> TimeInterval {
        macchina.suspensions.active(from: inizio, to: ora)
    }

    /// `inizio` spostato in avanti del tempo in pausa: serve per le scadenze (fine recupero, zero del set).
    func ancora(_ inizio: Date, _ ora: Date = .now) -> Date {
        macchina.suspensions.anchor(inizio, now: ora)
    }

    /// Totale delle pause fino a `ora`.
    func totalePausa(fino ora: Date = .now) -> TimeInterval {
        macchina.suspensions.total(until: ora)
    }

    /// Non si mette in pausa durante il 3-2-1 (prima «Annulla») né a sessione finita.
    var puoMettereInPausa: Bool {
        if case .countdown = fase { return false }
        return !inPausa && fase != .finished && !riepilogoAperto && !conclusa
    }

    func mettiInPausa(alle ora: Date = .now) {
        guard puoMettereInPausa else { return }
        do { try macchina.suspend(at: ora) } catch { return }
        avviso = nil
        salvaPausa(ora)
    }

    func riprendiDallaPausa(alle ora: Date = .now) {
        guard inPausa else { return }
        macchina.resumeFromSuspension(at: ora)
        salvaPausa(ora)
    }

    private func salvaPausa(_ ora: Date) {
        sessione.suspensionsRaw = macchina.suspensions.encoded
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Esercizio sullo schermo: quello corrente; a sessione finita, quello dell'ultimo avviso o
    /// dell'ultimo set fatto («Continua» dal riepilogo dopo l'ultimo set).
    var indiceEsercizio: Int? {
        esercizioFinito ?? macchina.currentExerciseIndex ?? avviso?.esercizio ?? macchina.completedSets.last?.exerciseIndex
    }

    /// Esercizio appena finito (UI v6, tavola 6): dopo l'ultimo set non si passa da soli al successivo,
    /// si resta qui con il dock «Cambio esercizio» e «Vai a …». Il tempo del cambio parte comunque
    /// dall'ultimo «Set fatto» (è la fase `changeover` della macchina). Vale solo finché la macchina è
    /// ancora nel cambio verso un altro esercizio.
    var esercizioFinito: Int? {
        guard let finito = ultimoFinito, case .changeover = macchina.phase,
              let prossimo = macchina.currentExerciseIndex, prossimo != finito else { return nil }
        return finito
    }
    private var ultimoFinito: Int?

    /// «Vai a Lat machine»: si apre il cambio esercizio del successivo.
    func vaiAlProssimo() {
        ultimoFinito = nil
    }

    /// Pacco della macchina dell'esercizio all'indice dato (I18); `nil` = peso libero.
    func pacco(_ indice: Int) -> WeightStack? {
        esercizi.indices.contains(indice) ? esercizi[indice].exercise?.weightStack : nil
    }

    var esercizioCorrente: SessionExercise? {
        indiceEsercizio.map { esercizi[$0] }
    }

    /// Vero quando la sessione è chiusa: la schermata si chiude.
    private(set) var conclusa = false

    var setCorrente: SessionSet? {
        guard let indice = macchina.currentExerciseIndex, macchina.setIndex < set[indice].count else { return nil }
        return set[indice][macchina.setIndex]
    }

    /// Posizione dell'esercizio corrente nell'ordine di oggi (1…).
    var numeroEsercizio: Int {
        if let finito = esercizioFinito, let posizione = macchina.order.firstIndex(of: finito) {
            return posizione + 1
        }
        return min(macchina.position + 1, macchina.order.count)
    }

    /// Numero del set corrente dentro il suo tipo («Avv. 2», «Set 1»).
    var numeroSetCorrente: Int {
        guard let indice = macchina.currentExerciseIndex else { return 1 }
        let numeri = SessionText.numbers(set[indice].map(\.kind))
        return macchina.setIndex < numeri.count ? numeri[macchina.setIndex] : 1
    }

    /// Esercizi nell'ordine di oggi (per «Poi, in ordine» del riscaldamento).
    var ordineDiOggi: [SessionExercise] { macchina.order.map { esercizi[$0] } }

    var puoRimandare: Bool {
        if case .changeover = fase, macchina.setIndex == 0, macchina.position < macchina.order.count - 1 {
            return true
        }
        return false
    }

    // MARK: Tocchi

    func riscaldamentoFatto(alle ora: Date = .now) { esegui(ora) { try $0.endWarmUp(at: ora) } }

    func inizia(alle ora: Date = .now) {
        avviso = nil
        esegui(ora) { try $0.start(at: ora) }
    }

    func annullaContoAllaRovescia() { esegui(.now) { try $0.cancelCountdown() } }

    func contoAllaRovesciaFinito(alle ora: Date) { esegui(ora) { try $0.countdownFinished(at: ora) } }

    func setFatto(alle ora: Date = .now) {
        let fattiPrima = macchina.completedSets.count
        esegui(ora) { try $0.setDone(at: ora) }
        if let fatto = macchina.completedSets.last, macchina.completedSets.count > fattiPrima {
            // Ultimo set di un esercizio con un altro dopo: si resta sull'esercizio finito (UI v6).
            ultimoFinito = macchina.currentExerciseIndex != fatto.exerciseIndex ? fatto.exerciseIndex : nil
            if esercizi[fatto.exerciseIndex].isTimed {
                // A tempo: si salva il tempo fatto, mai oltre l'obiettivo (a zero si chiude da solo).
                let registrato = set[fatto.exerciseIndex][fatto.setIndex]
                registrato.seconds = TimedText.secondsDone(duration: fatto.duration,
                                                           target: obiettivoSecondi(registrato))
                try? context.save()
            }
            avviso = Avviso(esercizio: fatto.exerciseIndex, set: fatto.setIndex,
                            scadenza: ora.addingTimeInterval(Self.durataAvviso))
        }
    }

    // MARK: Set a tempo (UI v5)

    /// L'esercizio si misura a tempo.
    func aTempo(_ indice: Int) -> Bool {
        esercizi.indices.contains(indice) && esercizi[indice].isTimed
    }

    /// Durata obiettivo di un set a tempo, in secondi.
    func obiettivoSecondi(_ registrato: SessionSet) -> Int {
        registrato.targetSeconds ?? registrato.sessionExercise?.targetSeconds ?? DurationLimits.standard
    }

    /// Peso da mostrare per un esercizio a tempo: `nil` senza «Con peso».
    func pesoATempo(_ indice: Int, _ peso: Double) -> Double? {
        esercizi[indice].withWeight ? peso : nil
    }

    /// L'ultima volta con set di lavoro fatti per un esercizio (data e set), per la tabellina del dock grande (I9).
    private struct UltimaVolta {
        let data: Date
        let fatti: [LastTime.Done]
    }

    @ObservationIgnored private var cacheUltimaVolta: [PersistentIdentifier: UltimaVolta] = [:]

    /// «La volta scorsa» di un set di lavoro: stesso posto tra i set di lavoro dell'ultima sessione chiusa in
    /// cui l'esercizio aveva set fatti; `nil` per gli avvicinamenti o se quel set non c'era. La ricerca si fa
    /// una volta per esercizio (il dock si ridisegna a ogni fotogramma).
    func voltaScorsa(indice: Int, _ registrato: SessionSet) -> (data: Date, fatto: LastTime.Done)? {
        guard esercizi.indices.contains(indice), registrato.kind != .approach,
              let esercizio = esercizi[indice].exercise else { return nil }
        let chiave = esercizio.persistentModelID
        let ultima: UltimaVolta
        if let nota = cacheUltimaVolta[chiave] {
            ultima = nota
        } else {
            let volte = esercizio.sessionExercises
                .filter { $0.session?.endedAt != nil && $0.session?.id != sessione.id }
                .sorted { ($0.session?.startedAt ?? .distantPast) > ($1.session?.startedAt ?? .distantPast) }
            var trovata = UltimaVolta(data: .distantPast, fatti: [])
            for voce in volte {
                let fatti = voce.orderedSets
                    .filter { $0.kind != .approach && $0.isDone }
                    .map { LastTime.Done(weight: $0.weight, reps: $0.reps, seconds: $0.seconds) }
                if !fatti.isEmpty {
                    trovata = UltimaVolta(data: voce.session?.startedAt ?? .distantPast, fatti: fatti)
                    break
                }
            }
            cacheUltimaVolta[chiave] = trovata
            ultima = trovata
        }
        let lavoro = set[indice].filter { $0.kind != .approach }
        guard let posizione = lavoro.firstIndex(where: { $0 === registrato }),
              let fatto = LastTime.set(workIndex: posizione, in: ultima.fatti) else { return nil }
        return (ultima.data, fatto)
    }

    // MARK: Coppa (I12)

    /// Set corretti a mano in questa sessione: la coppa si mostra subito, anche se l'esercizio è ancora aperto.
    private(set) var setCorretti: Set<ObjectIdentifier> = []
    /// Miglior punteggio delle volte prima, per esercizio (`nil` = nessuna volta prima).
    @ObservationIgnored private var cacheMigliorePrima: [PersistentIdentifier: Double?] = [:]

    private func punteggio(_ registrato: SessionSet, aTempo: Bool) -> Double? {
        guard registrato.isDone, registrato.kind != .approach else { return nil }
        if aTempo {
            let secondi = registrato.seconds ?? registrato.targetSeconds ?? 0
            return secondi > 0 ? Double(secondi) : nil
        }
        guard let peso = registrato.weight, let ripetizioni = registrato.reps, peso > 0, ripetizioni > 0 else { return nil }
        return SessionSummary.Lift(weight: peso, reps: ripetizioni).estimatedMax
    }

    /// Posizioni dei set dell'esercizio che battono il record (stesse regole del riepilogo).
    private func setRecord(esercizio indice: Int) -> Set<Int> {
        guard esercizi.indices.contains(indice), let esercizio = esercizi[indice].exercise else { return [] }
        let tempo = aTempo(indice)
        let chiave = esercizio.persistentModelID
        let migliore: Double?
        if let nota = cacheMigliorePrima[chiave] {
            migliore = nota
        } else {
            let punteggi = esercizio.sessionExercises
                .filter { altra in
                    guard let altraSessione = altra.session else { return false }
                    return altraSessione.id != sessione.id && altraSessione.endedAt != nil
                        && altraSessione.startedAt < sessione.startedAt
                }
                .flatMap(\.sets)
                .compactMap { punteggio($0, aTempo: tempo) }
            migliore = punteggi.max()
            cacheMigliorePrima[chiave] = .some(migliore)
        }
        return RecordSets.beating(scores: set[indice].map { punteggio($0, aTempo: tempo) }, previousBest: migliore)
    }

    /// Coppa sulla piastra: il set batte il record e l'esercizio è chiuso (si è passati oltre) o il set è stato
    /// corretto. Durante l'esercizio non compare: il toast e il dock dicono già del record.
    func mostraCoppa(esercizio indice: Int, set posizione: Int) -> Bool {
        guard let registrato = set[safe: indice]?[safe: posizione], registrato.isDone else { return false }
        let chiuso = fase == .finished || macchina.currentExerciseIndex != indice
        guard chiuso || setCorretti.contains(ObjectIdentifier(registrato)) else { return false }
        return setRecord(esercizio: indice).contains(posizione)
    }

    /// Dopo «Annulla» su un set a tempo già allo zero non si richiude da solo: si chiude a mano.
    @ObservationIgnored private var chiusuraSospesaDal: Date? = nil

    /// Zero del set a tempo in corso: lì il set si chiude da solo.
    var fineSetATempo: Date? {
        guard !inPausa, case let .inSet(dal) = fase, let indice = macchina.currentExerciseIndex, aTempo(indice),
              let registrato = setCorrente, chiusuraSospesaDal != dal else { return nil }
        return ancora(dal).addingTimeInterval(TimeInterval(obiettivoSecondi(registrato)))
    }

    /// −/+ di 5 s sulla durata del set a tempo appena fatto.
    func cambiaSecondi(di passi: Int, alle ora: Date = .now) {
        guard let registrato = setDellAvviso else { return }
        let attuali = registrato.seconds ?? obiettivoSecondi(registrato)
        registrato.seconds = DurationLimits.stepped(attuali, by: passi)
        rinnovaAvviso(ora)
    }

    // MARK: Recupero

    /// Durata del conto alla rovescia del recupero in corso (fissato, abituale o 2:00, più i «+15 s»).
    var durataRecupero: TimeInterval {
        let base = dopoAvvicinamento
            ? RestTimer.afterApproachDuration
            : RestTimer.duration(fixed: esercizioCorrente?.fixedRest, usual: recuperoAbituale)
        guard case let .rest(dal) = fase, let aggiunta, aggiunta.inizio == dal else { return base }
        return base + aggiunta.secondi
    }

    var etichettaRecupero: String {
        if dopoAvvicinamento { return RestTimer.afterApproachLabel }
        return RestTimer.label(fixed: esercizioCorrente?.fixedRest, usual: recuperoAbituale)
    }

    /// Tocco sul tempo: cronometro ↔ conto alla rovescia, solo per questo esercizio e solo oggi
    /// (la scheda non cambia).
    func cambiaModoRecupero() {
        guard !dopoAvvicinamento, let esercizio = esercizioCorrente else { return }
        esercizio.restMode = esercizio.restMode.toggled
        try? context.save()
    }

    /// «+15 s» (solo nel conto alla rovescia): allunga il recupero in corso.
    func aggiungiQuindiciSecondi() {
        guard case let .rest(dal) = fase else { return }
        let gia = aggiunta?.inizio == dal ? (aggiunta?.secondi ?? 0) : 0
        aggiunta = (dal, gia + RestTimer.extraStep)
    }

    // MARK: Correggi set

    /// «Salva» in Correggi set. Su un set fatto corregge i valori registrati; su un set da fare
    /// (anche quello di adesso) cambia l'obiettivo. I set dopo con lo stesso obiettivo prendono il
    /// peso nuovo (e, dal primo set di lavoro, anche gli avvicinamenti da fare).
    func correggi(esercizio: Int, set indice: Int, peso: Double, ripetizioni: Int,
                  tipo: SetKind, faccina: Feeling?, secondi: Int? = nil, alle ora: Date = .now) {
        let registrato = set[esercizio][indice]
        if let secondi {
            // A tempo: durata fatta su un set fatto, durata obiettivo su un set da fare.
            if macchina.isDone(exercise: esercizio, set: indice) {
                registrato.seconds = secondi
            } else {
                registrato.targetSeconds = secondi
            }
        }
        let cambiati: [Int]
        do {
            if macchina.isDone(exercise: esercizio, set: indice) {
                cambiati = try macchina.correctSet(exercise: esercizio, set: indice, weight: peso,
                                                   reps: ripetizioni, kind: tipo)
            } else {
                cambiati = try macchina.retargetSet(exercise: esercizio, set: indice, weight: peso,
                                                    reps: ripetizioni, kind: tipo, step: PlateStep.current)
            }
        } catch {
            return
        }
        if macchina.isDone(exercise: esercizio, set: indice) { setCorretti.insert(ObjectIdentifier(registrato)) }
        if let fatto = macchina.completedSets.first(where: { $0.exerciseIndex == esercizio && $0.setIndex == indice }) {
            registrato.weight = fatto.weight
            registrato.reps = fatto.reps
            registrato.kind = fatto.kind
            // Faccina solo sui set di lavoro; la riserva dei dati vecchi resta com'è.
            registrato.feeling = fatto.kind == .approach ? nil : faccina
        }
        for cambiato in cambiati {
            let piano = macchina.exercises[esercizio].sets[cambiato]
            let daAggiornare = set[esercizio][cambiato]
            daAggiornare.targetWeight = piano.weight
            daAggiornare.targetReps = piano.reps
            daAggiornare.kind = piano.kind
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// «Elimina set»: il set torna non fatto.
    func eliminaSet(esercizio: Int, set indice: Int, alle ora: Date = .now) {
        do {
            try macchina.removeSet(exercise: esercizio, set: indice)
        } catch {
            return
        }
        let registrato = set[esercizio][indice]
        registrato.weight = nil
        registrato.reps = nil
        registrato.reserve = nil
        registrato.feeling = nil
        registrato.startedAt = nil
        registrato.endedAt = nil
        registrato.seconds = nil
        setScritti = macchina.completedSets.count
        if avviso?.esercizio == esercizio && avviso?.set == indice {
            avviso = nil
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    // MARK: Avviso dopo «Set fatto»

    /// Set dell'avviso, con i valori registrati.
    var setDellAvviso: SessionSet? {
        avviso.map { set[$0.esercizio][$0.set] }
    }

    /// −/+ sulle ripetizioni del set appena fatto.
    func cambiaRipetizioni(di passo: Int, alle ora: Date = .now) {
        guard let registrato = setDellAvviso, let attuali = registrato.reps else { return }
        do {
            try macchina.correctLastSet(reps: attuali + passo)
        } catch {
            return
        }
        registrato.reps = macchina.completedSets.last?.reps
        rinnovaAvviso(ora)
    }

    /// «Com'è andato?» (UI v6): un secondo tocco sulla stessa faccina la toglie.
    func scegliFaccina(_ faccina: Feeling, alle ora: Date = .now) {
        guard let registrato = setDellAvviso else { return }
        registrato.feeling = registrato.feeling == faccina ? nil : faccina
        rinnovaAvviso(ora)
    }

    /// Faccina dopo, su un set di lavoro già chiuso (D3): scelta rapida dalla piastra, senza il foglio intero.
    func impostaFaccina(_ faccina: Feeling?, esercizio: Int, set indice: Int, alle ora: Date = .now) {
        guard let registrato = set[safe: esercizio]?[safe: indice],
              registrato.isDone, registrato.kind != .approach else { return }
        registrato.feeling = faccina
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Tocco fuori dall'avviso (D2): conferma i valori mostrati (già scritti a ogni −/+ o faccina) e chiude.
    func confermaAvviso(alle ora: Date = .now) {
        sessione.lastActivityAt = ora
        try? context.save()
        chiudiAvviso()
    }

    /// «Annulla»: il set torna in corso, con il cronometro di prima.
    func annullaSetFatto(alle ora: Date = .now) {
        guard let registrato = setDellAvviso else { return }
        do {
            try macchina.undoLastSet()
        } catch {
            return
        }
        registrato.weight = nil
        registrato.reps = nil
        registrato.reserve = nil
        registrato.feeling = nil
        registrato.startedAt = nil
        registrato.endedAt = nil
        registrato.seconds = nil
        setScritti = macchina.completedSets.count
        avviso = nil
        if case let .inSet(dal) = fase, let indice = macchina.currentExerciseIndex, aTempo(indice) {
            chiusuraSospesaDal = dal
        }
        sessione.lastActivityAt = ora
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    /// Fine dei 15 s. Dopo l'ultimo set della sessione si apre il riepilogo, con la
    /// durata che finisce all'ultimo set.
    func chiudiAvviso() {
        avviso = nil
        if macchina.phase == .finished {
            apriRiepilogo(alle: macchina.completedSets.map(\.endedAt).max() ?? .now)
        }
    }

    /// Un tocco sui valori dell'avviso segna l'attività ma non sposta la scadenza (D2).
    private func rinnovaAvviso(_ ora: Date) {
        sessione.lastActivityAt = ora
        try? context.save()
    }

    func rimanda(alle ora: Date = .now) {
        let corrente = macchina.currentExerciseIndex
        esegui(ora) { try $0.postponeCurrent() }
        if let corrente, esercizi[corrente].isPostponed {
            rimandatiAlle[corrente] = ora
        }
    }

    // MARK: Sessione libera e Aggiungi esercizi

    /// Durata del riscaldamento fatto (per «Riscaldamento fatto, 6 minuti»).
    var durataRiscaldamento: TimeInterval? {
        macchina.pauses.first { $0.kind == .warmUp }?.duration
    }

    /// Cambio esercizio senza esercizio da fare: si sceglie il prossimo («Scegli esercizi»).
    var daScegliere: Bool {
        if case .changeover = fase, macchina.currentExerciseIndex == nil { return true }
        return false
    }

    /// «Aggiungi esercizi» (solo per oggi): in fondo all'ordine di oggi, 3 set da 8 a 12 senza
    /// avvicinamenti, obiettivi dalla volta precedente. La scheda non cambia.
    func aggiungi(_ nuovi: [Exercise], alle ora: Date = .now) {
        guard !nuovi.isEmpty else { return }
        var piani: [PlannedExercise] = []
        for esercizio in nuovi {
            let precedenti = WorkoutSession.ultimiSetDiLavoro(esercizio)
            let registrato = SessionExercise(position: esercizi.count, exercise: esercizio, name: esercizio.name,
                                             repsMin: FreeSessionText.addedRepsMin,
                                             repsMax: FreeSessionText.addedRepsMax)
            context.insert(registrato)
            registrato.session = sessione
            let piano = SessionPlanner.plan(workSets: FreeSessionText.addedSets, repsMin: FreeSessionText.addedRepsMin,
                                            repsMax: FreeSessionText.addedRepsMax, approaches: 0,
                                            history: WorkoutSession.storiaSetDiLavoro(esercizio),
                                            step: PlateStep.current)
            var sets: [SessionSet] = []
            for (posizione, pianificato) in piano.enumerated() {
                let nuovo = SessionSet(position: posizione, kind: pianificato.kind,
                                       targetWeight: pianificato.weight, targetReps: pianificato.reps)
                context.insert(nuovo)
                nuovo.sessionExercise = registrato
                sets.append(nuovo)
            }
            esercizi.append(registrato)
            set.append(sets)
            prima.append(precedenti)
            primaATempo.append([])
            piani.append(PlannedExercise(name: esercizio.name, sets: piano))
        }
        macchina.appendExercises(piani, at: ora)
        for (posizione, indice) in macchina.order.enumerated() {
            esercizi[indice].position = posizione
        }
        sessione.lastActivityAt = ora
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    // MARK: Obiettivi di oggi (UI v6)

    /// Obiettivi di oggi dell'esercizio (set di lavoro, peso, ripetizioni) e, a tempo, la durata.
    func obiettiviDiOggi(_ indice: Int) -> (obiettivi: TodayTargets, secondi: Int?)? {
        guard let obiettivi = macchina.todayTargets(exercise: indice) else { return nil }
        let secondi = aTempo(indice)
            ? (set[indice].first { $0.kind != .approach }.map(obiettivoSecondi) ?? esercizi[indice].targetSeconds)
            : nil
        return (obiettivi, secondi)
    }

    /// In scaletta: «3 × 40 × 10» (a tempo «3 × 0:45»).
    func testoObiettivi(_ indice: Int) -> String? {
        guard let valori = obiettiviDiOggi(indice) else { return nil }
        return valori.obiettivi.summary(seconds: valori.secondi,
                                        withWeight: !aTempo(indice) || esercizi[indice].withWeight)
    }

    func puoCambiareObiettivi(_ indice: Int) -> Bool {
        macchina.canSetTodayTargets(exercise: indice)
    }

    /// «Obiettivi di oggi» → «Salva» (tavola 11): valgono per tutti i set di oggi, solo per questa sessione.
    /// I set dell'esercizio (nessuno è fatto) si rifanno dal piano nuovo.
    func impostaObiettivi(_ indice: Int, _ obiettivi: TodayTargets, secondi: Int?, alle ora: Date = .now) {
        do {
            try macchina.setTodayTargets(exercise: indice, targets: obiettivi, step: PlateStep.current)
        } catch {
            return
        }
        for vecchio in set[indice] { context.delete(vecchio) }
        let nuovi = macchina.exercises[indice].sets.enumerated().map { posizione, piano -> SessionSet in
            let nuovo = SessionSet(position: posizione, kind: piano.kind,
                                   targetWeight: piano.weight, targetReps: piano.reps)
            if let secondi, piano.kind != .approach { nuovo.targetSeconds = secondi }
            context.insert(nuovo)
            nuovo.sessionExercise = esercizi[indice]
            return nuovo
        }
        set[indice] = nuovi
        sessione.lastActivityAt = ora
        try? context.save()
    }

    // MARK: Sostituisci (UI v6)

    /// «Sostituisci» si può usare sull'esercizio: ha set da fare e nessun suo set è in corso.
    func puoSostituire(_ indice: Int) -> Bool {
        macchina.canReplace(exercise: indice)
    }

    /// «Sostituisci» (tavola 12), solo per oggi: i set fatti restano sul vecchio, quelli da fare passano al
    /// nuovo (stesso numero di set di lavoro, gli avvicinamenti no) con gli obiettivi dalla sua ultima volta.
    /// Il nuovo entra subito dopo il vecchio nell'ordine di oggi. La scheda non cambia: il vecchio tiene il
    /// legame con la scheda, il nuovo non ce l'ha.
    func sostituisci(_ indice: Int, con nuovo: Exercise, alle ora: Date = .now) {
        guard puoSostituire(indice) else { return }
        let vecchio = esercizi[indice]
        let daFare = set[indice].indices.filter { !macchina.isDone(exercise: indice, set: $0) }
        let lavoro = max(1, daFare.filter { set[indice][$0].kind != .approach }.count)
        let piano = SessionPlanner.plan(workSets: lavoro, repsMin: vecchio.repsMin, repsMax: vecchio.repsMax,
                                        approaches: 0, history: WorkoutSession.storiaSetDiLavoro(nuovo),
                                        step: PlateStep.current)
        let nuovoIndice: Int
        do {
            nuovoIndice = try macchina.replaceExercise(indice, with: PlannedExercise(name: nuovo.name, sets: piano),
                                                       at: ora)
        } catch {
            return
        }
        // Il vecchio tiene solo i set fatti.
        for posizione in daFare.reversed() {
            context.delete(set[indice].remove(at: posizione))
        }
        for (posizione, rimasto) in set[indice].enumerated() {
            rimasto.position = posizione
        }
        let registrato = SessionExercise(position: esercizi.count, exercise: nuovo, name: nuovo.name,
                                         repsMin: vecchio.repsMin, repsMax: vecchio.repsMax)
        registrato.restModeRaw = vecchio.restModeRaw
        registrato.autoStartAfterRest = vecchio.autoStartAfterRest
        context.insert(registrato)
        registrato.session = sessione
        var nuoviSet: [SessionSet] = []
        for (posizione, pianificato) in piano.enumerated() {
            let nuovoSet = SessionSet(position: posizione, kind: pianificato.kind,
                                      targetWeight: pianificato.weight, targetReps: pianificato.reps)
            context.insert(nuovoSet)
            nuovoSet.sessionExercise = registrato
            nuoviSet.append(nuovoSet)
        }
        esercizi.append(registrato)
        set.append(nuoviSet)
        prima.append(WorkoutSession.ultimiSetDiLavoro(nuovo))
        primaATempo.append([])
        assert(esercizi.count - 1 == nuovoIndice)
        for (posizione, voce) in macchina.order.enumerated() {
            esercizi[voce].position = posizione
        }
        // Un vecchio rimasto senza set è fuori dall'ordine di oggi: va in fondo.
        if !macchina.order.contains(indice) {
            vecchio.position = macchina.order.count + indice
        }
        sessione.lastActivityAt = ora
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    // MARK: Menu «…» dell'esercizio

    /// «Aggiungi set»: un set di lavoro in più in fondo all'esercizio di adesso.
    /// «Aggiungi set» sotto le piastre (UI v6, tavola 9): un set uguale all'ultimo (anche a tempo)
    /// sull'esercizio mostrato. Se l'esercizio era già finito (dopo l'ultimo set o a fine sessione) si
    /// torna lì, dal set nuovo, con il cambio esercizio da adesso.
    func aggiungiSet(alle ora: Date = .now) {
        guard let indice = indiceEsercizio, aggiungiSetDiLavoro(indice) else { return }
        if indice != macchina.currentExerciseIndex || macchina.phase == .finished {
            ultimoFinito = nil
            try? macchina.complete(exercise: indice, at: ora)
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Un set di lavoro in più in fondo all'esercizio `indice`, uguale all'ultimo (anche a tempo).
    @discardableResult
    private func aggiungiSetDiLavoro(_ indice: Int) -> Bool {
        guard let nuovo = try? macchina.addSet(toExercise: indice) else { return false }
        let piano = macchina.exercises[indice].sets[nuovo]
        let registrato = SessionSet(position: nuovo, kind: piano.kind,
                                    targetWeight: piano.weight, targetReps: piano.reps)
        if aTempo(indice) {
            registrato.targetSeconds = set[indice].last.map(obiettivoSecondi) ?? esercizi[indice].targetSeconds
        }
        context.insert(registrato)
        registrato.sessionExercise = esercizi[indice]
        set[indice].append(registrato)
        return true
    }

    // MARK: Modifiche alla scheda a sessione aperta (UI v6, T12)

    /// Dopo ogni salvataggio: confronta la scheda con la fotografia presa all'avvio (o all'ultimo
    /// allineamento) e applica solo quello che è cambiato nella scheda (`RoutineSync`). Le modifiche fatte in
    /// sessione restano; i set fatti non si toccano mai.
    func allineaAllaScheda(alle ora: Date = .now) {
        guard let scheda = sessione.routine, sessione.endedAt == nil, !conclusa else { return }
        let adesso = scheda.orderedEntries.compactMap(\.fotografia)
        let modifiche = RoutineSync.changes(from: fotoScheda, to: adesso)
        fotoScheda = adesso
        guard !modifiche.isEmpty else { return }

        // Voci cambiate: parametri copiati, set da fare adeguati.
        for cambio in modifiche.changed {
            guard let indice = esercizi.firstIndex(where: { $0.routineEntryID == cambio.after.id }) else { continue }
            let esercizio = esercizi[indice]
            let voce = cambio.after
            esercizio.repsMin = voce.repsMin
            esercizio.repsMax = voce.repsMax
            esercizio.fixedRest = voce.fixedRest
            esercizio.setup = voce.setup
            esercizio.cues = voce.cues
            esercizio.restModeRaw = voce.restMode
            esercizio.autoStartAfterRest = voce.autoStartAfterRest
            if cambio.repsChanged && !esercizio.isTimed {
                for (posizione, registrato) in set[indice].enumerated()
                where registrato.kind != .approach && !macchina.isDone(exercise: indice, set: posizione) {
                    let nuove = RoutineSync.reps(registrato.targetReps, min: voce.repsMin, max: voce.repsMax)
                    guard nuove != registrato.targetReps,
                          (try? macchina.retargetSet(exercise: indice, set: posizione, weight: registrato.targetWeight,
                                                     reps: nuove, kind: registrato.kind,
                                                     step: PlateStep.current)) != nil else { continue }
                    registrato.targetReps = nuove
                }
            }
            if cambio.workSetDelta > 0 {
                for _ in 0..<cambio.workSetDelta { aggiungiSetDiLavoro(indice) }
            } else if cambio.workSetDelta < 0 {
                for _ in 0..<(-cambio.workSetDelta) {
                    guard let posizione = set[indice].indices.last(where: {
                        set[indice][$0].kind != .approach && macchina.canDeleteUndoneSet(exercise: indice, set: $0)
                    }) else { break }
                    togliSet(esercizio: indice, set: posizione, alle: ora)
                }
            }
        }

        // Voci tolte: l'esercizio sparisce solo se non ha set fatti (i suoi set da fare si cancellano).
        for id in modifiche.removed {
            guard let indice = esercizi.firstIndex(where: { $0.routineEntryID == id }),
                  (try? macchina.drop(exercise: indice, at: ora)) != nil else { continue }
            for vecchio in set[indice] { context.delete(vecchio) }
            set[indice] = []
            esercizi[indice].position = macchina.order.count + indice
        }

        // Voci aggiunte: in fondo ai «Da fare», con «Aggiunto dalla scheda».
        var piani: [PlannedExercise] = []
        for voce in scheda.orderedEntries where voce.entryID.map(modifiche.added.contains) == true {
            let registrato = SessionExercise(position: esercizi.count, entry: voce)
            registrato.addedFromRoutine = true
            context.insert(registrato)
            registrato.session = sessione
            let (piano, durata) = WorkoutSession.pianoDi(voce)
            var nuovi: [SessionSet] = []
            for (posizione, pianificato) in piano.enumerated() {
                let nuovo = SessionSet(position: posizione, kind: pianificato.kind,
                                       targetWeight: pianificato.weight, targetReps: pianificato.reps)
                if voce.isTimed { nuovo.targetSeconds = durata }
                context.insert(nuovo)
                nuovo.sessionExercise = registrato
                nuovi.append(nuovo)
            }
            esercizi.append(registrato)
            set.append(nuovi)
            prima.append(voce.exercise.map(WorkoutSession.ultimiSetDiLavoro) ?? [])
            primaATempo.append(voce.isTimed ? (voce.exercise.map { WorkoutSession.ultimiSetATempo($0) } ?? []) : [])
            piani.append(PlannedExercise(name: registrato.name, sets: piano))
        }
        if !piani.isEmpty {
            macchina.appendExercises(piani, at: ora)
            for (posizione, indice) in macchina.order.enumerated() {
                esercizi[indice].position = posizione
            }
        }
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    /// Si può togliere scorrendo questa piastra (set da fare, non quello in corso).
    func puoTogliere(esercizio: Int, set indice: Int) -> Bool {
        macchina.canDeleteUndoneSet(exercise: esercizio, set: indice)
    }

    /// «Rimuovi» scorrendo una piastra da fare (UI v6, tavola 9): il set sparisce da oggi, senza conferma.
    func togliSet(esercizio: Int, set indice: Int, alle ora: Date = .now) {
        do {
            try macchina.deleteUndoneSet(exercise: esercizio, set: indice, at: ora)
        } catch {
            return
        }
        let tolto = set[esercizio].remove(at: indice)
        context.delete(tolto)
        for (posizione, rimasto) in set[esercizio].enumerated() {
            rimasto.position = posizione
        }
        if var aperto = avviso, aperto.esercizio == esercizio, aperto.set > indice {
            aperto = Avviso(esercizio: aperto.esercizio, set: aperto.set - 1, scadenza: aperto.scadenza)
            avviso = aperto
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Nota dell'esercizio per questa sessione.
    func salvaNota(_ testo: String, esercizio indice: Int, alle ora: Date = .now) {
        esercizi[indice].note = testo.trimmingCharacters(in: .whitespacesAndNewlines)
        sessione.lastActivityAt = ora
        try? context.save()
    }

    // MARK: Scaletta

    var scaletta: Lineup {
        Lineup(order: macchina.order, position: macchina.position,
               postponed: Set(esercizi.indices.filter { esercizi[$0].isPostponed }))
    }

    /// Set di lavoro fatti e previsti di un esercizio («1 di 3»).
    func setDiLavoro(di indice: Int) -> (fatti: Int, totale: Int) {
        let lavoro = set[indice].filter { $0.kind != .approach }
        return (lavoro.filter(\.isDone).count, lavoro.count)
    }

    /// Nuovo ordine dopo l'esercizio di adesso (da fare riordinati, poi rimandati).
    func riordina(_ coda: [Int], alle ora: Date = .now) {
        do {
            try macchina.reorderUpcoming(coda)
        } catch {
            return
        }
        for (posizione, indice) in macchina.order.enumerated() {
            esercizi[indice].position = posizione
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Lo slot «Adesso» della scaletta accetta un altro esercizio (I15).
    var puoMettereAdesso: Bool { macchina.canReplaceCurrent }

    /// Un esercizio «Da fare» trascinato nello slot prende il posto di quello di adesso, che torna in cima ai
    /// «Da fare». Il tempo del cambio non riparte.
    func mettiAdesso(_ indice: Int, alle ora: Date = .now) {
        do {
            try macchina.replaceCurrent(with: indice)
        } catch {
            return
        }
        for (posizione, voce) in macchina.order.enumerated() {
            esercizi[voce].position = posizione
        }
        sessione.lastActivityAt = ora
        try? context.save()
    }

    /// Ora dell'ultimo «Set fatto» dell'esercizio («Fatto alle 18:12», I14).
    func fattoAlle(_ indice: Int) -> Date? {
        set[indice].compactMap(\.endedAt).max()
    }

    /// «Fai dopo questo»: il rimandato torna tra i da fare, subito dopo l'esercizio di adesso.
    func faiDopoQuesto(_ indice: Int, alle ora: Date = .now) {
        esercizi[indice].isPostponed = false
        rimandatiAlle[indice] = nil
        riordina(scaletta.bringingForward(indice), alle: ora)
    }

    /// Set di lavoro fatti e previsti in tutta la sessione.
    var setDiLavoroTotali: (fatti: Int, totale: Int) {
        esercizi.indices.reduce((0, 0)) { somma, indice in
            let conto = setDiLavoro(di: indice)
            return (somma.0 + conto.fatti, somma.1 + conto.totale)
        }
    }

    // MARK: Riepilogo

    /// Riepilogo aperto sopra la sessione («Concludi» o fine dell'ultimo set).
    private(set) var riepilogoAperto = false
    /// Fine della sessione mostrata nel riepilogo (ferma finché il riepilogo è aperto).
    private(set) var fineRiepilogo: Date = .now

    /// «Concludi», o fine dell'ultimo set: il riepilogo si apre, la sessione non è ancora chiusa.
    func apriRiepilogo(alle ora: Date = .now) {
        riprendiDallaPausa(alle: ora)
        avviso = nil
        fineRiepilogo = ora
        riepilogoAperto = true
    }

    /// «Continua»: si torna alla sessione da dove era.
    func continua() {
        riepilogoAperto = false
    }

    /// «Completa» su un esercizio con set non fatti: diventa quello di adesso, dal primo set non
    /// fatto, con il cambio esercizio da adesso.
    func completa(_ esercizio: SessionExercise, alle ora: Date = .now) {
        guard let indice = esercizi.firstIndex(where: { $0 === esercizio }) else { return }
        do {
            try macchina.complete(exercise: indice, at: ora)
        } catch {
            return
        }
        esercizi[indice].isPostponed = false
        rimandatiAlle[indice] = nil
        for (posizione, voce) in macchina.order.enumerated() {
            esercizi[voce].position = posizione
        }
        riepilogoAperto = false
        sessione.lastActivityAt = ora
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    /// «Salva sessione»: la sessione si chiude alla fine del riepilogo e va nello storico.
    func salva(alle ora: Date = .now) {
        macchina.finish()
        avviso = nil
        riepilogoAperto = false
        conclusa = true
        sessione.endedAt = sessione.endedAt ?? fineRiepilogo
        sessione.pausedSeconds = macchina.suspensions.total(until: sessione.endedAt ?? ora)
        sessione.isSaved = true
        sessione.lastActivityAt = ora
        try? context.save()
    }

    private func esegui(_ ora: Date, _ azione: (inout SessionMachine) throws -> Void) {
        // Un'azione dal dock conferma i valori dell'avviso e lo chiude (D2).
        avviso = nil
        let ordinePrima = macchina.order
        do {
            try azione(&macchina)
        } catch {
            return
        }
        scriviNelRegistro(ora: ora, ordinePrima: ordinePrima)
    }

    // MARK: Registro

    private func scriviNelRegistro(ora: Date, ordinePrima: [Int]) {
        for fatto in macchina.completedSets.dropFirst(setScritti) {
            let registrato = set[fatto.exerciseIndex][fatto.setIndex]
            registrato.weight = fatto.weight
            registrato.reps = fatto.reps
            registrato.startedAt = fatto.startedAt
            registrato.endedAt = fatto.endedAt
        }
        setScritti = macchina.completedSets.count

        for pausa in macchina.pauses.dropFirst(pauseScritte) {
            let registrata = SessionPause(kind: pausa.kind,
                                          sessionExercise: pausa.exerciseIndex.map { esercizi[$0] },
                                          afterApproach: pausa.afterApproach,
                                          start: pausa.start, end: pausa.end)
            context.insert(registrata)
            registrata.session = sessione
        }
        pauseScritte = macchina.pauses.count

        if macchina.order != ordinePrima {
            for (posizione, indice) in macchina.order.enumerated() {
                esercizi[indice].position = posizione
            }
            if let rimandato = ordinePrima[safe: macchina.position] {
                esercizi[rimandato].isPostponed = true
            }
        }

        sessione.lastActivityAt = ora
        aggiornaRecuperoAbituale()
        try? context.save()
    }

    /// Esercizio e numero di pause per cui il recupero abituale è già calcolato.
    @ObservationIgnored private var recuperoCalcolatoPer: (esercizio: UUID, pause: Int)? = nil

    /// Media dei recuperi dei set di lavoro di questo esercizio (sessioni passate e di oggi).
    /// Si ricalcola solo se cambia l'esercizio o se c'è una pausa nuova (non a ogni tocco).
    private func aggiornaRecuperoAbituale() {
        guard let esercizio = esercizioCorrente?.exercise else {
            recuperoAbituale = nil
            recuperoCalcolatoPer = nil
            return
        }
        let chiave = (esercizio: esercizio.id, pause: macchina.pauses.count)
        if let fatto = recuperoCalcolatoPer, fatto.esercizio == chiave.esercizio, fatto.pause == chiave.pause {
            return
        }
        recuperoCalcolatoPer = chiave
        let pause = esercizio.sessionExercises
            .flatMap(\.pauses)
            .filter { $0.kind == .rest }
            .sorted { $0.start < $1.start }
            .map { Pause(kind: $0.kind, exerciseIndex: nil, afterApproach: $0.afterApproach,
                         start: $0.start, end: $0.end) }
        recuperoAbituale = SessionStats.usualRest(pause)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
