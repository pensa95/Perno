import SwiftUI
import UIKit
import PernoCore

/// Schermata della sessione (tavole 1–5): Riscaldamento, Cambio esercizio, 3-2-1, Set in corso, Recupero.
/// Testata, esercizio con regolazioni e promemoria, piastre dei set e dock fisso in basso.
/// Senza audio, vibrazione, notifiche e timer in background (dopo le prove tecniche sul telefono).
struct SessioneView: View {
    let sessione: SessioneInCorso
    /// Freccia giù: la schermata si chiude, la sessione continua (barra ridotta e card in Home).
    let riduci: () -> Void
    /// Sessione chiusa («Salva sessione» nel riepilogo).
    let chiudi: () -> Void
    /// «Elimina sessione» nel riepilogo.
    let elimina: () -> Void

    @State private var correzione: Correzione?
    /// Set fatto da eliminare dal menu della piastra (con conferma, come in Correggi set).
    @State private var setDaEliminare: Correzione?
    /// Set fatto di lavoro di cui si sceglie la faccina dal posto sulla piastra (D3).
    @State private var faccinaDaScegliere: Correzione?
    /// Record battuto con l'ultimo «Set fatto»: toast in alto per 3 s (C9).
    @State private var recordToast: SessionSummary.Record?
    /// Ultimo record noto di ogni esercizio, per accorgersi di uno nuovo.
    @State private var recordNoti: [String: SessionSummary.Record] = [:]
    @State private var numeroToast = 0
    /// Progressi: dettaglio dell'esercizio di adesso, in un foglio.
    @State private var progressi: Exercise?
    @Environment(\.colorScheme) private var schema
    @Environment(\.accessibilityReduceMotion) private var menoMovimento
    @Environment(\.dynamicTypeSize) private var dimensioneTesto
    /// Il perno scivola dalla piastra fatta alla piastrina del recupero e al set dopo (C5).
    @Namespace private var spazioPerno
    @AppStorage(Impostazioni.chiediFaccina) private var chiediFaccina = true
    /// Dock a schermo intero (E1): aperto da solo con «Inizia set», si chiude al «Set fatto».
    @AppStorage(Impostazioni.dockGrande) private var dockGrandeAcceso = true
    @State private var dockGrande = FullDock()
    /// Avanzamento del dock unico: 0 piccolo, 1 a schermo intero (segue il dito, poi una molla).
    @State private var progressoDock = 0.0
    /// Regolazioni (15 pt, 18 pt in evidenza) e icone accanto: crescono con «Testo più grande».
    @ScaledMetric(relativeTo: .subheadline) private var dimensioneRegolazioni: CGFloat = 15
    @ScaledMetric(relativeTo: .title3) private var dimensioneRegolazioniEvidenza: CGFloat = 18
    @State private var scalettaAperta = false
    @State private var aggiungiAperto = false
    @State private var sostituisciAperto = false
    /// Pagina scorsa in cima (serve a «trascina giù per ridurre», T16).
    @State private var inCima = true
    @State private var scriviNota = false
    @State private var testoNota = ""

    /// Set fatto aperto in Correggi set.
    struct Correzione: Identifiable {
        let esercizio: Int
        let set: Int
        var id: String { "\(esercizio)-\(set)" }
    }

    var body: some View {
        ZStack {
            if sessione.riepilogoAperto {
                RiepilogoView(sessione: sessione.sessione,
                              fine: sessione.fineRiepilogo,
                              continua: { sessione.continua() },
                              completa: { esercizio in sessione.completa(esercizio) },
                              salva: { sessione.salva() },
                              elimina: elimina)
                    .transition(menoMovimento ? .opacity : .move(edge: .trailing))
            } else {
                TrascinaPerRidurre(inCima: inCima && !dockGrande.isOpen, riduci: riduci) {
                    schermata
                }
                .transition(menoMovimento ? .opacity : .move(edge: .leading))
            }
        }
        .animation(menoMovimento ? nil : .easeInOut(duration: 0.3), value: sessione.riepilogoAperto)
        .overlay {
            if sessione.inPausa { veloPausa }
        }
        .animation(menoMovimento ? nil : .easeInOut(duration: 0.2), value: sessione.inPausa)
        .onChange(of: sessione.fase) { vecchia, fase in
            annunciaFase(fase)
            // Un solo movimento: il dock grande sale con «Inizia set» e scende con «Set fatto» (E1).
            withAnimation(animazioneDock) {
                dockGrande.phaseChanged(from: vecchia, to: fase, enabled: dockGrandeAcceso)
            }
        }
        .onChange(of: dockGrande.isOpen) { _, aperto in
            // I5: aprendo il dock grande il toast si chiude in dissolvenza e non torna (il suo timer non scatta più).
            guard aperto, recordToast != nil else { return }
            numeroToast += 1
            withAnimation(.easeOut(duration: 0.2)) { recordToast = nil }
        }
        .onChange(of: dockGrande.isOpen) { _, _ in
            // Il dock cambia stato da solo (fase, interruttore): il contenitore lo segue con la molla.
            guard progressoDock != progressoObiettivo else { return }
            withAnimation(animazioneDock) { progressoDock = progressoObiettivo }
        }
        .onChange(of: dockGrandeAcceso) { _, acceso in
            if !acceso { dockGrande.phaseChanged(from: sessione.fase, to: sessione.fase, enabled: false) }
        }
        .onChange(of: sessione.macchina.completedSets.count) { _, _ in controllaRecord() }
        .onChange(of: sessione.conclusa) { _, conclusa in
            if conclusa { chiudi() }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            progressoDock = progressoObiettivo
            recordNoti = Dictionary(sessione.sessione.record.map { ($0.exercise, $0) }, uniquingKeysWith: { $1 })
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// Velo della pausa (F1): copre la sessione, i tempi sono fermi; «Riprendi» è l'unico giallo.
    private var veloPausa: some View {
        ZStack {
            Color.lamiera.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 20) {
                Text("In pausa")
                    .font(.piastra(56))
                    .foregroundStyle(Color.inchiostro)
                TimelineView(.periodic(from: .now, by: 1)) { contesto in
                    let da = sessione.inPausaDal ?? contesto.date
                    Text(SessionText.clock(max(0, contesto.date.timeIntervalSince(da))))
                        .font(.piastra(32))
                        .monospacedDigit()
                        .foregroundStyle(Color.inchiostroTenue)
                }
                PulsanteGiallo(titolo: "Riprendi", icona: "play.fill") {
                    sessione.riprendiDallaPausa()
                }
                .padding(.horizontal, 32)
                .padding(.top, 12)
            }
        }
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var schermata: some View {
        // Solo i tempi (testata, dock, 3-2-1) si aggiornano ogni mezzo secondo: il resto della
        // schermata si ridisegna solo quando cambia la sessione.
        ZStack {
                VStack(spacing: 0) {
                    // I10: la testata è fissa; sotto scorre solo la pagina.
                    TimelineView(.periodic(from: .now, by: 0.5)) { contesto in
                        testata(ora: contesto.date)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .blur(radius: progressoDock > 0.01 ? 6 * min(1, progressoDock) : 0)
                    ScrollViewReader { lettore in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                if case .warmUp = sessione.fase {
                                    riscaldamento
                                } else if sessione.daScegliere {
                                    SceltaEsercizio(sessione: sessione, scegli: { aggiungiAperto = true },
                                                    scaletta: { scalettaAperta = true })
                                } else {
                                    esercizio
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, 40)
                            .background(alignment: .top) {
                                GeometryReader { spazio in
                                    Color.clear.preference(key: CimaPagina.self,
                                                           value: spazio.frame(in: .named("paginaSessione")).minY)
                                }
                            }
                        }
                        .coordinateSpace(name: "paginaSessione")
                        .onPreferenceChange(CimaPagina.self) { cima in inCima = cima >= -1 }
                        .scrollBounceBehavior(.basedOnSize)
                        .chiudiScorriSeScorre()
                        // Al cambio di set o di fase la pagina scorre alla piastra di adesso, se non si vede (C8).
                        .onChange(of: chiavePiastre) { _, _ in
                            guard let indice = sessione.macchina.currentExerciseIndex else { return }
                            withAnimation(menoMovimento ? nil : .easeInOut(duration: 0.35)) {
                                lettore.scrollTo("piastra-\(indice)-\(sessione.macchina.setIndex)")
                            }
                        }
                    }
                    // Sfumature (I10): 28 pt sotto la testata, solo quando la pagina è scorsa, e 56 pt sopra il dock.
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [.lamiera, Color.lamiera.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                            .opacity(inCima ? 0 : 1)
                            .animation(menoMovimento ? nil : .easeOut(duration: 0.15), value: inCima)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [Color.lamiera.opacity(0), .lamiera], startPoint: .top, endPoint: .bottom)
                            .frame(height: 56)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .modifier(SfocaDietroAvviso(attivo: sessione.avviso != nil,
                                                conferma: { sessione.confermaAvviso() }))
                    // Mentre il dock sale la pagina dietro si sfoca.
                    .blur(radius: progressoDock > 0.01 ? 6 * min(1, progressoDock) : 0)
                    // Il dock vero è nell'overlay (`dockUnico`): qui resta il posto che occupa da piccolo.
                    if sessione.fase != .finished {
                        Color.clear.frame(height: DockUnico.altezza)
                    }
                }
                .ignoresSafeArea(edges: .bottom)

                // I5: il toast sta sotto il dock grande, che è sopra tutto.
                if let record = recordToast {
                    VStack {
                        toastRecord(record)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(menoMovimento ? .opacity : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                }

                if sessione.fase != .finished {
                    // La pagina dietro si scurisce mentre il dock sale.
                    Color.black.opacity(0.32 * min(1, max(0, progressoDock)))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    dockUnico
                }

                if sessione.avviso != nil, let set = sessione.setDellAvviso {
                    avvisoSetFatto(set)
                }

                // Il 3-2-1 sta dentro il dock grande; sopra la pagina solo se il dock grande è spento.
                if case let .countdown(dal, _, _) = sessione.fase, !(dockGrande.isOpen && dockGrandeAcceso) {
                    TimelineView(.animation) { contesto in
                        contoAllaRovescia(ora: contesto.date, dal: dal)
                    }
                }
        }
        .background(Color.lamiera.ignoresSafeArea())
        .task(id: inizioContoAllaRovescia) {
            guard let dal = inizioContoAllaRovescia else { return }
            let fine = Countdown.end(since: dal)
            let attesa = fine.timeIntervalSinceNow
            if attesa > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attesa * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            Segnali.shared.vibraVia()
            sessione.contoAllaRovesciaFinito(alle: fine)
        }
        .task(id: inizioContoAllaRovescia) {
            // Bip del 3-2-1 e «via»: programmati subito sugli stessi istanti dei numeri e dell'anello
            // (`Countdown`), così cadono al cambio del numero e suonano anche se lo schermo si blocca.
            // Le vibrazioni seguono a ogni secondo (solo in primo piano).
            guard let dal = inizioContoAllaRovescia else { return }
            await segnaliFinoA(Countdown.end(since: dal), istanti: Countdown.beeps(since: dal))
        }
        .task(id: fineRecuperoConBip) {
            // Ultimi 3 secondi del recupero alla rovescia: bip e vibrazione come nel 3-2-1. Con l'audio
            // tenuto acceso per tutta la sessione (T1) i bip suonano anche a schermo bloccato, oltre
            // alla notifica «Recupero finito»; la vibrazione si sente solo con l'app in primo piano.
            guard let fine = fineRecuperoConBip else { return }
            let anticipo = fine.timeIntervalSinceNow - 3.5
            if anticipo > 0 {
                try? await Task.sleep(nanoseconds: UInt64(anticipo * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            await segnaliFinoA(fine, durata: 3, vibraAllaFine: true)
            if !Task.isCancelled, fine.timeIntervalSinceNow <= 0 {
                Annuncio.voiceOver("Recupero finito")
            }
        }
        .task(id: fineRecuperoAutomatica) {
            // «Parti da solo a fine recupero»: a zero del conto alla rovescia parte il 3-2-1.
            guard let fine = fineRecuperoAutomatica else { return }
            let attesa = fine.timeIntervalSinceNow
            if attesa > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attesa * 1_000_000_000))
            }
            guard !Task.isCancelled, fineRecuperoAutomatica == fine else { return }
            sessione.inizia()
        }
        .task(id: sessione.fineSetATempo) {
            // Set a tempo (UI v5): bip e vibrazione negli ultimi 3 secondi come nel 3-2-1, poi a zero
            // il set si chiude da solo con la durata piena. Messi in coda subito, i bip suonano anche
            // a schermo bloccato; se l'app torna in primo piano dopo lo zero, il set si chiude allo zero.
            guard let fine = sessione.fineSetATempo else { return }
            let anticipo = fine.timeIntervalSinceNow - 3.5
            if anticipo > 0 {
                try? await Task.sleep(nanoseconds: UInt64(anticipo * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            await segnaliFinoA(fine, durata: 3, vibraAllaFine: true)
            let attesa = fine.timeIntervalSinceNow
            if attesa > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attesa * 1_000_000_000))
            }
            guard !Task.isCancelled, sessione.fineSetATempo == fine else { return }
            sessione.setFatto(alle: fine)
        }
        .task(id: sessione.avviso?.scadenza) {
            guard let scadenza = sessione.avviso?.scadenza else { return }
            let attesa = scadenza.timeIntervalSinceNow
            if attesa > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attesa * 1_000_000_000))
            }
            guard !Task.isCancelled, sessione.avviso?.scadenza == scadenza else { return }
            sessione.chiudiAvviso()
        }
        .sheet(item: $faccinaDaScegliere) { voce in
            sceltaRapidaFaccina(voce)
        }
        .sheet(isPresented: $aggiungiAperto) {
            AggiungiEserciziView(sessione: sessione)
        }
        .sheet(isPresented: $sostituisciAperto) {
            if let indice = sessione.indiceEsercizio {
                SostituisciEsercizioView(sessione: sessione, esercizio: indice)
            }
        }
        .sheet(isPresented: $scalettaAperta) {
            ScalettaView(sessione: sessione)
        }
        .confirmationDialog("Eliminare questo set?",
                            isPresented: Binding(get: { setDaEliminare != nil },
                                                 set: { if !$0 { setDaEliminare = nil } }),
                            titleVisibility: .visible) {
            Button("Elimina set", role: .destructive) {
                if let voce = setDaEliminare {
                    sessione.eliminaSet(esercizio: voce.esercizio, set: voce.set)
                }
                setDaEliminare = nil
            }
            Button("Annulla", role: .cancel) { setDaEliminare = nil }
        } message: {
            Text("Il set torna da fare.")
        }
        .sheet(item: $correzione) { correzione in
            CorreggiSetView(sessione: sessione, esercizio: correzione.esercizio, indice: correzione.set)
        }
        .sheet(item: $progressi) { esercizio in
            NavigationStack {
                DettaglioEsercizioView(esercizio: esercizio, indietro: "Sessione")
                    .destinazioniStorico()
            }
        }
    }

    /// Fine del recupero alla rovescia, se deve partire da solo (impostazione attiva e set da fare).
    private var fineRecuperoAutomatica: Date? {
        guard !sessione.inPausa, sessione.partiDaSolo, sessione.modoRecupero == .countdown,
              case let .rest(dal) = sessione.fase, sessione.setCorrente != nil else { return nil }
        return sessione.ancora(dal).addingTimeInterval(sessione.durataRecupero)
    }

    /// Fine del recupero alla rovescia che non parte da solo (se parte da solo, suona il 3-2-1).
    private var fineRecuperoConBip: Date? {
        guard !sessione.inPausa, sessione.modoRecupero == .countdown, case let .rest(dal) = sessione.fase,
              sessione.setCorrente != nil, fineRecuperoAutomatica == nil else { return nil }
        return sessione.ancora(dal).addingTimeInterval(sessione.durataRecupero)
    }

    /// Mette in coda i bip fino a `fine` e vibra a ogni secondo (`vibraAllaFine`: anche la vibrazione
    /// forte allo zero). Se il compito viene annullato prima dello zero (3-2-1 annullato, +15 s,
    /// set iniziato prima) ferma i bip rimasti; dopo lo zero il «via» finisce di suonare.
    private func segnaliFinoA(_ fine: Date, durata: Int = 3, istanti: [Date]? = nil,
                              vibraAllaFine: Bool = false) async {
        guard fine.timeIntervalSinceNow > 0 else { return }
        let istanti = istanti ?? Segnali.ultimiTre(prima: fine, durata: durata)
        Segnali.shared.sequenza(bip: istanti, via: fine)
        for istante in istanti + [fine] {
            let attesa = istante.timeIntervalSinceNow
            if attesa < -0.5 { continue }
            if attesa > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attesa * 1_000_000_000))
            }
            guard !Task.isCancelled else {
                if fine.timeIntervalSinceNow > 0.05 { Segnali.shared.ferma(via: fine) }
                return
            }
            if istante != fine {
                Segnali.shared.vibraSecondo()
            } else if vibraAllaFine {
                Segnali.shared.vibraVia()
            }
        }
    }

    /// VoiceOver: annuncia la fase nuova (chi non guarda lo schermo sentiva solo i bip).
    private func annunciaFase(_ fase: SessionPhase) {
        let tipo = sessione.setCorrente?.kind ?? .work
        let numero = sessione.numeroSetCorrente
        let testo: String
        switch fase {
        case .warmUp:
            testo = "Riscaldamento in corso"
        case .changeover:
            if let indice = sessione.macchina.currentExerciseIndex, indice < sessione.esercizi.count {
                testo = "Cambio esercizio. Prossimo: \(sessione.esercizi[indice].name)"
            } else {
                testo = "Cambio esercizio"
            }
        case .countdown:
            testo = "\(SessionText.countdownTitle(tipo, numero)) \(sessione.secondiContoAllaRovescia) secondi"
        case .inSet:
            testo = SessionText.inProgress(tipo, numero)
        case .rest:
            testo = "Recupero"
        case .finished:
            testo = "Tutti i set fatti"
        }
        Annuncio.voiceOver(testo)
    }

    private var inizioContoAllaRovescia: Date? {
        if case let .countdown(dal, _, _) = sessione.fase { return dal }
        return nil
    }

    // MARK: Testata

    /// D5 (variante B): freccia giù a sinistra; al centro il nome della scheda e sotto il tempo totale grande;
    /// a destra «Concludi» come pulsante testo neutro (il rosso resta per le azioni distruttive). La Scaletta è
    /// nella riga dell'esercizio. Il tondo pausa (F1) sta accanto a «Concludi».
    private func testata(ora: Date) -> some View {
        HStack(spacing: 4) {
            PulsanteTondo(icona: "chevron.down", etichetta: "Riduci la sessione", azione: riduci)
            VStack(spacing: 0) {
                Text(sessione.sessione.titolo)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.inchiostroTenue)
                    .lineLimit(1)
                Text(SessionText.clock(sessione.trascorso(da: sessione.sessione.startedAt, a: ora)))
                    .font(.piastra(30))
                    .monospacedDigit()
                    .foregroundStyle(Color.inchiostro)
            }
            .frame(maxWidth: .infinity)
            PulsanteTondo(icona: "pause.fill", etichetta: "Metti in pausa", dimensione: 38) {
                sessione.mettiInPausa()
            }
            .disabled(!sessione.puoMettereInPausa)
            .opacity(sessione.puoMettereInPausa ? 1 : 0.4)
            Button("Concludi") { sessione.apriRiepilogo() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.inchiostro)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 36)
                .background(Color.piastraFatta, in: Capsule())
                .buttonStyle(.plain)
                .frame(minWidth: 76, minHeight: 44, alignment: .trailing)
        }
    }

    /// Tondo Scaletta (38 pt) nella riga del nome dell'esercizio, accanto al menu «…».
    private var tondoScaletta: some View {
        PulsanteTondo(icona: "list.bullet", etichetta: "Scaletta", dimensione: 38) {
            scalettaAperta = true
        }
    }

    // MARK: Riscaldamento

    /// Tavola 1 (UI v6): stesso layout delle altre fasi, senza icona (il colore lo dà il dock);
    /// sottotitolo «A seguire:» sopra l'elenco degli esercizi.
    private var riscaldamento: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                titoloEsercizio("Riscaldamento",
                                sottotitolo: sessione.ordineDiOggi.isEmpty ? nil : "A seguire:")
                Spacer(minLength: 0)
                tondoScaletta
            }
            .padding(.top, 24)

            if !sessione.ordineDiOggi.isEmpty {
                Pila {
                    ForEach(Array(sessione.ordineDiOggi.enumerated()), id: \.offset) { indice, esercizio in
                        HStack(spacing: 12) {
                            Text("\(indice + 1)")
                                .font(.piastra(22))
                                .foregroundStyle(Color.inchiostroTenue)
                                .frame(width: 22, alignment: .leading)
                            Text(esercizio.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.inchiostro)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(setDiLavoro(esercizio))
                                .font(.footnote)
                                .foregroundStyle(Color.inchiostroTenue)
                        }
                        .vocePila(altezza: 52)
                    }
                }
                .padding(.top, 16)
            }
        }
    }

    /// Testata dell'esercizio (UI v6, tavole 1–7): nome sopra (40 pt), sottotitolo sotto (15 pt, tenue).
    private func titoloEsercizio(_ nome: String, sottotitolo: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(nome)
                .font(.piastra(40))
                .foregroundStyle(Color.inchiostro)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            if let sottotitolo {
                Text(sottotitolo)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.inchiostroTenue)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func setDiLavoro(_ esercizio: SessionExercise) -> String {
        let quanti = esercizio.sets.filter { $0.kind != .approach }.count
        return quanti == 1 ? "1 set" : "\(quanti) set"
    }

    // MARK: Esercizio

    @ViewBuilder
    private var esercizio: some View {
        if let esercizio = sessione.esercizioCorrente, let indice = sessione.indiceEsercizio {
            HStack(alignment: .top, spacing: 8) {
                titoloEsercizio(esercizio.name, sottotitolo: esercizio.isTimed
                    ? TimedText.exerciseHeader(position: sessione.numeroEsercizio,
                                               count: sessione.esercizi.count,
                                               sets: sessione.setDiLavoro(di: indice).totale,
                                               seconds: sessione.set[indice].first
                                                   .map(sessione.obiettivoSecondi) ?? esercizio.targetSeconds)
                    : SessionText.exerciseHeader(position: sessione.numeroEsercizio,
                                                 count: sessione.esercizi.count,
                                                 repsMin: esercizio.repsMin, repsMax: esercizio.repsMax))
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    tondoScaletta
                    menuEsercizio(esercizio)
                }
            }
            .padding(.top, 24)

            regolazioni(esercizio)

            // Piastre dei set con i recuperi in mezzo (UI v6): i recuperi finiti come riga sottile con il tempo
            // misurato, quello in corso come piastrina blu prima del set dopo (che dice «prossimo»).
            let riposi = PlateText.measuredRests(exercise: indice, setCount: sessione.set[indice].count,
                                                 completed: sessione.macchina.completedSets,
                                                 pauses: sessione.macchina.pauses)
            // Volta scorsa (I11): data sopra la colonna; senza una volta scorsa niente colonna.
            let primaVolta = sessione.set[indice].first(where: { $0.kind != .approach })
                .flatMap { sessione.voltaScorsa(indice: indice, $0) }
            VStack(spacing: 4) {
                if let primaVolta {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Text(LastTime.dateText(primaVolta.data))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.inchiostroTenue)
                            .frame(width: ColonnaVoltaScorsa.larghezza, alignment: .trailing)
                            .accessibilityLabel("Volta scorsa, \(LastTime.dateText(primaVolta.data))")
                    }
                }
                ForEach(Array(sessione.set[indice].enumerated()), id: \.offset) { posizione, set in
                    Group {
                        HStack(spacing: 8) {
                        Button {
                            // Dopo uno scorrimento laterale il tocco non apre il dettaglio.
                            guard !ScorriAperte.shared.tocchiBloccati else { return }
                            correzione = Correzione(esercizio: indice, set: posizione)
                        } label: {
                            piastra(set, posizione: posizione, esercizio: indice)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Correggi set")
                        .overlay(alignment: .trailing) {
                            // D3: il tocco sulla faccina (o sul suo posto vuoto) di un set di lavoro fatto apre
                            // la scelta rapida; il resto della piastra apre Correggi set.
                            if puoCambiareFaccina(set), dimensioneTesto < .xxLarge {
                                // La faccina sta a sinistra di durata (46) e coppa (18): 14 + 18 + 8 + 46 + 8 pt dal bordo.
                                Color.clear
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard !ScorriAperte.shared.tocchiBloccati else { return }
                                        faccinaDaScegliere = Correzione(esercizio: indice, set: posizione)
                                    }
                                    .accessibilityElement()
                                    .accessibilityLabel("Com'è andato?")
                                    .accessibilityAddTraits(.isButton)
                                    .padding(.trailing, 82)
                            }
                        }
                        if primaVolta != nil, !piastraGrande(set, posizione: posizione, esercizio: indice) {
                            ColonnaVoltaScorsa(contenuto: contenutoVoltaScorsa(set, esercizio: indice))
                        }
                        }
                        .id("piastra-\(indice)-\(posizione)")
                        .contextMenu {
                            menuPiastra(set, posizione: posizione, esercizio: indice)
                        }
                        .modifier(ScorriPerTogliere(attivo: sessione.puoTogliere(esercizio: indice, set: posizione)) {
                            sessione.togliSet(esercizio: indice, set: posizione)
                        })
                        // D12: tra ogni set dell'esercizio una riga di recupero; dopo l'ultimo set nessuna.
                        if posizione < sessione.set[indice].count - 1 {
                            rigaRecupero(esercizio: esercizio, indice: indice, dopo: posizione,
                                         misurato: riposi[safe: posizione] ?? nil)
                        }
                    }
                }

                // «Aggiungi set» (UI v6, tavola 9): tratteggiato, non primario; un set uguale all'ultimo.
                Button {
                    withAnimation(.snappy) { sessione.aggiungiSet() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                        Text("Aggiungi set")
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(Color.inchiostro)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background {
                        BordoTratteggiato(colore: Color.inchiostro.opacity(0.3), spessore: 1.5,
                                          trattino: 5, spazio: 4, raggio: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(.top, 16)
            .environment(\.spazioPerno, spazioPerno)
            .animation(menoMovimento ? nil : .spring(duration: 0.35, bounce: 0.12), value: chiavePiastre)
        }
    }

    /// Cambia a ogni passaggio dei set (set di adesso, recupero, 3-2-1, set in corso): serve ad animare le piastre
    /// e lo spostamento del perno.
    private var chiavePiastre: Int {
        let fase: Int
        switch sessione.fase {
        case .rest: fase = 1
        case .countdown: fase = 2
        case .inSet: fase = 3
        default: fase = 0
        }
        return ((sessione.macchina.currentExerciseIndex ?? -1) * 1000 + sessione.macchina.setIndex) * 10 + fase
    }

    /// Riga tra il set `dopo` e il successivo (D12). Recupero in corso: riga alta in blu con il tempo del dock e
    /// il perno; 3-2-1 partito dal recupero: il recupero appena finito (si registra alla fine del 3-2-1);
    /// recupero misurato: «recupero 2:12»; altrimenti la riga tenue «recupero».
    @ViewBuilder
    private func rigaRecupero(esercizio: SessionExercise, indice: Int, dopo posizione: Int,
                              misurato: TimeInterval?) -> some View {
        let seguente = posizione + 1 == sessione.macchina.setIndex
            && indice == sessione.macchina.currentExerciseIndex
        switch sessione.fase {
        case let .rest(dal) where seguente:
            TimelineView(.periodic(from: .now, by: 0.5)) { contesto in
                RigaRecuperoInCorso(
                    calda: sessione.dopoAvvicinamento,
                    tempo: RestTimer.display(mode: sessione.modoRecupero,
                                             elapsed: sessione.trascorso(da: dal, a: contesto.date),
                                             duration: sessione.durataRecupero),
                    nota: sessione.dopoAvvicinamento
                        ? nil : PlateText.restNote(fixed: esercizio.fixedRest, usual: sessione.recuperoAbituale))
            }
        case let .countdown(dal, inizioPausa, tipo) where seguente && tipo == .rest:
            RigaRecupero(testo: PlateText.restDone(sessione.trascorso(da: inizioPausa, a: dal)))
        default:
            if let misurato {
                RigaRecupero(testo: PlateText.restDone(misurato))
            } else {
                RigaRecupero(testo: "recupero", previsto: true)
            }
        }
    }

    /// Recupero in corso: il set di adesso è «prossimo» (la piastrina del recupero è «adesso»).
    private var inRecupero: Bool {
        if case .rest = sessione.fase { return true }
        return false
    }

    /// Menu «…» dell'esercizio (tavola 12, UI v6): Aggiungi nota, Sostituisci (solo se l'esercizio ha set da
    /// fare e nessuno è in corso), Progressi, Rimanda. «Aggiungi set» è il pulsante sotto i set (T9).
    private func menuEsercizio(_ esercizio: SessionExercise) -> some View {
        Menu {
            Button {
                testoNota = esercizio.note
                scriviNota = true
            } label: {
                Text(esercizio.note.isEmpty ? "Aggiungi nota" : "Modifica nota")
                Text("La ritrovi la prossima volta")
                Image(systemName: "text.bubble")
            }
            if let indice = sessione.indiceEsercizio, sessione.puoSostituire(indice) {
                Button {
                    sostituisciAperto = true
                } label: {
                    Text("Sostituisci \(esercizio.name)")
                    Text("Tutto l'esercizio, solo per oggi")
                    Image(systemName: "arrow.left.arrow.right")
                }
            }
            Button {
                progressi = esercizio.exercise
            } label: {
                Text("Progressi")
                Image(systemName: "chart.line.uptrend.xyaxis")
            }
            .disabled(esercizio.exercise == nil)
            Button {
                sessione.rimanda()
            } label: {
                Text("Rimanda")
                Image(systemName: "arrow.right")
            }
            .disabled(!sessione.puoRimandare)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.inchiostro)
                .frame(width: 38, height: 38)
                .background(Color.foglio, in: Circle())
        }
        .accessibilityLabel("Altre azioni")
        .alert(esercizio.name, isPresented: $scriviNota) {
            TextField("Nota per oggi", text: $testoNota)
            Button("Annulla", role: .cancel) {}
            Button("Salva") {
                if let indice = sessione.indiceEsercizio {
                    sessione.salvaNota(testoNota, esercizio: indice)
                }
            }
        } message: {
            Text("La ritrovi la prossima volta.")
        }
    }

    /// Card bianca: regolazioni (più grandi durante il cambio esercizio) e promemoria; sotto una riga, la nota
    /// della volta scorsa (UI v6, tavola 2) e quella di oggi («la ritrovi la prossima volta», tavola 13).
    @ViewBuilder
    private func regolazioni(_ esercizio: SessionExercise) -> some View {
        let setup = esercizio.setup.trimmingCharacters(in: .whitespacesAndNewlines)
        let promemoria = Cues.split(esercizio.cues)
        let nota = esercizio.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let precedente = esercizio.notaVoltaScorsa
        if !setup.isEmpty || !promemoria.isEmpty || !nota.isEmpty || precedente != nil {
            let inEvidenza: Bool = {
                if case .changeover = sessione.fase, sessione.esercizioFinito == nil { return true }
                return false
            }()
            VStack(alignment: .leading, spacing: 8) {
                if !setup.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "wrench.adjustable")
                            .font(.system(size: dimensioneRegolazioni, weight: .semibold))
                        Text(setup)
                            .font(.system(size: inEvidenza ? dimensioneRegolazioniEvidenza : dimensioneRegolazioni,
                                          weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Color.inchiostro)
                }
                ForEach(promemoria, id: \.self) { voce in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "pin")
                            .font(.system(size: dimensioneRegolazioni, weight: .semibold))
                        Text(voce)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Color.inchiostroTenue)
                }
                let primaRiga = setup.isEmpty && promemoria.isEmpty
                if let precedente {
                    rigaNota(etichetta: ExerciseNoteText.lastTime(precedente.date), testo: precedente.note,
                             separata: !primaRiga)
                }
                if !nota.isEmpty {
                    rigaNota(etichetta: ExerciseNoteText.today, testo: nota,
                             separata: !primaRiga || precedente != nil)
                }
            }
            .padding(inEvidenza ? 16 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.foglio, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 16)
        }
    }

    /// Nota nella card: fumetto, etichetta tenue (13 pt) e testo (15 pt, semibold), separata da una riga sottile.
    private func rigaNota(etichetta: String, testo: String, separata: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "bubble.left")
                .font(.system(size: dimensioneRegolazioni, weight: .semibold))
                .foregroundStyle(Color.inchiostro)
            VStack(alignment: .leading, spacing: 2) {
                Text(etichetta)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.inchiostroTenue)
                Text(testo)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inchiostro)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, separata ? 10 : 0)
        .overlay(alignment: .top) {
            if separata {
                Rectangle()
                    .fill(Color.inchiostro.opacity(0.1))
                    .frame(height: 1)
            }
        }
        .padding(.top, separata ? 2 : 0)
        .accessibilityElement(children: .combine)
    }

    private func piastra(_ set: SessionSet, posizione: Int, esercizio indice: Int) -> some View {
        if sessione.aTempo(indice) {
            return piastraATempo(set, posizione: posizione, esercizio: indice)
        }
        let numeri = SessionText.numbers(sessione.set[indice].map(\.kind))
        let numero = numeri[posizione]
        let nome = SessionText.shortName(set.kind, numero)
        let prima = set.kind == .approach ? nil : sessione.prima[indice][safe: numero - 1]
        let notaPrima = prima.map { "prima " + SessionText.weightReps($0.weight, $0.reps) }

        // Avvicinamenti in tinta calda e senza percentuale (tavola 2, UI v6).
        let calda = set.kind == .approach
        if set.isDone, let peso = set.weight, let ripetizioni = set.reps {
            // Fatta (UI v6): badge «+3» oltre l'obiettivo e faccina a destra (solo set di lavoro).
            return PiastraSet(nome: nome, valore: SessionText.weightReps(peso, ripetizioni),
                              stato: .fatta(nota: nil), calda: calda,
                              badge: calda ? nil : PlateText.overTarget(done: ripetizioni, target: set.targetReps),
                              faccina: calda ? nil : set.feeling,
                              faccinaVuota: puoCambiareFaccina(set) && set.feeling == nil,
                              valoreFisso: (Units.show(peso), "\(ripetizioni)"),
                              durata: calda ? nil : set.setDuration.map { Clock.text($0) },
                              coppa: !calda && sessione.mostraCoppa(esercizio: indice, set: posizione))
        }

        let obiettivo = SessionText.weightReps(set.targetWeight, set.targetReps)
        let diAdesso = posizione == sessione.macchina.setIndex && indice == sessione.macchina.currentExerciseIndex
        guard diAdesso, !inRecupero else {
            return PiastraSet(nome: nome, valore: obiettivo, stato: .daFare, calda: calda,
                              notaDaFare: diAdesso ? PlateText.next : "obiettivo",
                              valoreFisso: (Units.show(set.targetWeight), "\(set.targetReps)"))
        }

        let inCorso: Bool = {
            if case .inSet = sessione.fase { return true }
            return false
        }()
        if calda {
            return PiastraSet(nome: nome, valore: obiettivo, stato: .adesso(
                inCorso: inCorso, evidenza: nil, nota: nil), calda: true)
        }
        let differenza = prima.flatMap { SessionText.delta(today: set.targetWeight, before: $0.weight) }
        return PiastraSet(nome: nome, valore: obiettivo, stato: .adesso(
            inCorso: inCorso, evidenza: differenza, nota: notaPrima))
    }

    /// Piastra di un set a tempo (UI v5): «10 × 0:45» con il peso, «0:45» senza.
    private func piastraATempo(_ set: SessionSet, posizione: Int, esercizio indice: Int) -> PiastraSet {
        let numeri = SessionText.numbers(sessione.set[indice].map(\.kind))
        let nome = SessionText.shortName(set.kind, numeri[posizione])
        let obiettivo = sessione.obiettivoSecondi(set)
        if set.isDone {
            let fatti = set.seconds ?? obiettivo
            return PiastraSet(nome: nome,
                              valore: TimedText.value(seconds: fatti, weight: sessione.pesoATempo(indice, set.weight ?? set.targetWeight)),
                              stato: .fatta(nota: TimedText.doneNote(seconds: fatti, target: obiettivo)),
                              faccina: set.feeling,
                              faccinaVuota: puoCambiareFaccina(set) && set.feeling == nil,
                              coppa: set.kind != .approach && sessione.mostraCoppa(esercizio: indice, set: posizione))
        }
        let valore = TimedText.value(seconds: obiettivo, weight: sessione.pesoATempo(indice, set.targetWeight))
        let diAdesso = posizione == sessione.macchina.setIndex && indice == sessione.macchina.currentExerciseIndex
        guard diAdesso, !inRecupero else {
            return PiastraSet(nome: nome, valore: valore, stato: .daFare,
                              notaDaFare: diAdesso ? PlateText.next : "obiettivo")
        }
        let inCorso: Bool = {
            if case .inSet = sessione.fase { return true }
            return false
        }()
        // «+5 s» e «prima 10 × 0:40» rispetto allo stesso set della volta prima.
        let prima = set.kind == .approach ? nil : sessione.primaATempo[indice][safe: numeri[posizione] - 1]
        return PiastraSet(nome: nome, valore: valore, stato: .adesso(
            inCorso: inCorso,
            evidenza: prima.flatMap { TimedText.delta(today: obiettivo, before: $0.seconds) },
            nota: prima.map { TimedText.before(seconds: $0.seconds, weight: sessione.pesoATempo(indice, $0.weight)) }))
    }

    /// La piastra alta di adesso (grafite, 88 pt) occupa tutta la riga e porta già «prima …» dentro.
    private func piastraGrande(_ set: SessionSet, posizione: Int, esercizio indice: Int) -> Bool {
        !set.isDone && posizione == sessione.macchina.setIndex
            && indice == sessione.macchina.currentExerciseIndex && !inRecupero
    }

    /// Cosa mostra la colonna «volta scorsa» accanto a un set.
    private func contenutoVoltaScorsa(_ set: SessionSet, esercizio indice: Int) -> ColonnaVoltaScorsa.Contenuto {
        if set.kind == .approach { return .vuota }
        guard let prima = sessione.voltaScorsa(indice: indice, set) else { return .nessuna }
        if sessione.aTempo(indice) {
            guard let secondi = prima.fatto.seconds else { return .nessuna }
            return .testo(TimedText.value(seconds: secondi,
                                          weight: sessione.pesoATempo(indice, prima.fatto.weight ?? 0)))
        }
        guard let peso = prima.fatto.weight, let ripetizioni = prima.fatto.reps else { return .nessuna }
        return .pesoRipetizioni(Units.show(peso), "\(ripetizioni)")
    }

    // MARK: Faccina dopo (D3)

    /// Set di lavoro fatto, con «Com'è andato?» acceso: la faccina si cambia anche dopo.
    private func puoCambiareFaccina(_ set: SessionSet) -> Bool {
        chiediFaccina && set.isDone && set.kind != .approach
    }

    /// Scelta rapida delle tre faccine, in un foglio basso; un secondo tocco sulla scelta o «Nessuna» la toglie.
    private func sceltaRapidaFaccina(_ voce: Correzione) -> some View {
        let attuale = sessione.set[safe: voce.esercizio]?[safe: voce.set]?.feeling
        return VStack(spacing: 12) {
            SceltaFaccina(scelta: attuale) { faccina in
                sessione.impostaFaccina(faccina == attuale ? nil : faccina, esercizio: voce.esercizio, set: voce.set)
                faccinaDaScegliere = nil
            }
            if attuale != nil {
                Button("Nessuna") {
                    sessione.impostaFaccina(nil, esercizio: voce.esercizio, set: voce.set)
                    faccinaDaScegliere = nil
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.inchiostroTenue)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.foglio.ignoresSafeArea())
        .presentationDetents([.height(attuale == nil ? 190 : 240)])
        .presentationDragIndicator(.visible)
    }

    // MARK: Menu della piastra

    /// Pressione prolungata su una piastra (C13): Correggi set; Elimina set (fatte) o Rimuovi (da fare,
    /// con le stesse regole dello scorrimento).
    @ViewBuilder
    private func menuPiastra(_ set: SessionSet, posizione: Int, esercizio indice: Int) -> some View {
        Button {
            correzione = Correzione(esercizio: indice, set: posizione)
        } label: {
            Label("Correggi set", systemImage: "pencil")
        }
        if set.isDone {
            Button(role: .destructive) {
                setDaEliminare = Correzione(esercizio: indice, set: posizione)
            } label: {
                Label("Elimina set", systemImage: "trash")
            }
        } else if sessione.puoTogliere(esercizio: indice, set: posizione) {
            Button(role: .destructive) {
                withAnimation(.snappy) { sessione.togliSet(esercizio: indice, set: posizione) }
            } label: {
                Label("Rimuovi", systemImage: "trash")
            }
        }
    }

    // MARK: Record

    /// Dopo ogni «Set fatto» (o annullamento): se un esercizio ha un record nuovo o più alto, toast per 3 s.
    private func controllaRecord() {
        let adesso = Dictionary(sessione.sessione.record.map { ($0.exercise, $0) }, uniquingKeysWith: { $1 })
        let nuovo = adesso.values.first { voce in
            guard let prima = recordNoti[voce.exercise] else { return true }
            if voce.seconds != nil || prima.seconds != nil {
                return (voce.seconds ?? 0) > (prima.seconds ?? 0)
            }
            return voce.lift.estimatedMax > prima.lift.estimatedMax + 0.001
        }
        recordNoti = adesso
        guard let nuovo else { return }
        Aptica.record.dai()
        withAnimation(menoMovimento ? nil : .snappy) { recordToast = nuovo }
        numeroToast += 1
        let numero = numeroToast
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard numero == numeroToast else { return }
            withAnimation(menoMovimento ? nil : .snappy) { recordToast = nil }
        }
    }

    /// Toast del record (C9): fondo grafite, perno giallo, «Record su Panca piana» e «70 × 8».
    private func toastRecord(_ voce: SessionSummary.Record) -> some View {
        let valore: String
        if let secondi = voce.seconds {
            valore = TimedText.value(seconds: secondi, weight: voce.withWeight ? voce.lift.weight : nil)
        } else {
            valore = SessionText.weightReps(voce.lift.weight, voce.lift.reps)
        }
        return HStack(spacing: 12) {
            Circle()
                .fill(Color.perno)
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(voce.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.piastraTenue)
                    .lineLimit(1)
                Text(valore)
                    .font(.piastra(26))
                    .monospacedDigit()
                    .foregroundStyle(Color.piastraTesto)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.piastra, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }

    // MARK: Dock unico (E1, UI v7)

    private var animazioneDock: Animation {
        menoMovimento ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0)
    }

    /// Dove deve stare il dock quando nessun dito lo tiene: 1 se è aperto (e l'interruttore è acceso).
    private var progressoObiettivo: Double {
        dockGrande.isOpen && dockGrandeAcceso && sessione.fase != .finished ? 1 : 0
    }

    private func apriDockGrande() {
        guard dockGrandeAcceso else { return }
        Aptica.selezione.dai()
        withAnimation(animazioneDock) {
            dockGrande.pulledUp(phase: sessione.fase, enabled: true)
            progressoDock = progressoObiettivo
        }
    }

    private func abbassaDockGrande() {
        Aptica.selezione.dai()
        withAnimation(animazioneDock) {
            dockGrande.pulledDown(phase: sessione.fase)
            progressoDock = progressoObiettivo
        }
    }

    /// Rilascio del dito: la molla riparte dalla velocità del gesto.
    private func rilasciaDock(aperto: Bool, velocita: Double) {
        Aptica.selezione.dai()
        let molla = Animation.interpolatingSpring(duration: 0.45, bounce: 0, initialVelocity: velocita)
        withAnimation(molla) {
            if aperto {
                dockGrande.pulledUp(phase: sessione.fase, enabled: dockGrandeAcceso)
            } else {
                dockGrande.pulledDown(phase: sessione.fase)
            }
            progressoDock = progressoObiettivo
        }
    }

    /// 3-2-1 e set a tempo si ridisegnano a ogni fotogramma (anello fluido); le altre fasi ogni mezzo secondo.
    @ViewBuilder
    private var dockUnico: some View {
        let fluido: Bool = {
            if case .countdown = sessione.fase { return true }
            if case .inSet = sessione.fase { return setCorrenteATempo }
            return false
        }()
        Group {
            if fluido {
                TimelineView(.animation) { contesto in dockUnicoContenuto(ora: contesto.date) }
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { contesto in dockUnicoContenuto(ora: contesto.date) }
            }
        }
        .animation(menoMovimento ? nil : .easeInOut(duration: 0.3), value: chiaveDock)
    }

    @ViewBuilder
    private func dockUnicoContenuto(ora: Date) -> some View {
        if let base = dockSessione(ora: ora) {
            let set = sessione.setCorrente
            let indice = sessione.macchina.currentExerciseIndex
            let aTempo = indice.map(sessione.aTempo) ?? false
            let inSetOCountdown: Bool = {
                switch sessione.fase {
                case .inSet, .countdown: return true
                default: return false
                }
            }()
            let conto: (valore: Int, restante: Double)? = {
                guard case let .countdown(dal, _, _) = sessione.fase else { return nil }
                return (Countdown.value(at: ora, since: dal), Countdown.ring(at: ora, since: dal))
            }()
            let anelloSet: Double? = {
                guard case .inSet = sessione.fase, aTempo, let avanzamento = base.avanzamento else { return nil }
                return 1 - avanzamento
            }()
            let carta: DockUnico.Carta? = {
                guard inSetOCountdown, let set, let indice else { return nil }
                return cartaDelSet(set, indice: indice, aTempo: aTempo)
            }()
            let recupero: Bool = { if case .rest = sessione.fase { return true } else { return false } }()
            let poi: String? = {
                guard recupero, let set, let indice else { return nil }
                let totale = sessione.set[indice].filter { $0.kind == set.kind }.count
                return FullDockText.thenSet(set.kind, sessione.numeroSetCorrente, total: totale)
            }()
            let tema: (sfondo: Color, tenue: Color, testo: Color) = inSetOCountdown
                ? (.foglio, .inchiostroTenue, .inchiostro)
                : (base.sfondo, base.coloreEtichetta, base.coloreTesto)
            DockUnico(
                progresso: $progressoDock,
                base: base,
                grande: DockUnico.Grande(
                    // Il 3-2-1 e il set in corso hanno il fondo chiaro del dock del set, anche nel tema scuro.
                    sfondo: tema.sfondo, tenue: tema.tenue, testo: tema.testo,
                    nomeSessione: sessione.sessione.titolo,
                    tempoSessione: SessionText.clock(sessione.trascorso(da: sessione.sessione.startedAt, a: ora)),
                    esercizio: sessione.esercizioCorrente?.name ?? "",
                    carta: carta, poi: poi,
                    sotto: inSetOCountdown
                        ? (conto != nil ? setCorrente(SessionText.countdownTitle) : "Set in corso")
                        : base.titolo,
                    sottoDettaglio: inSetOCountdown ? nil : base.sottotitolo),
                tempoGrande: conto.map { "\($0.valore)" },
                anello: conto?.restante ?? anelloSet,
                annulla: conto != nil ? { sessione.annullaContoAllaRovescia() } : nil,
                pausa: sessione.puoMettereInPausa ? { sessione.mettiInPausa() } : nil,
                trascinabile: conto == nil && dockGrandeAcceso,
                menoMovimento: menoMovimento,
                rilascia: { aperto, velocita in rilasciaDock(aperto: aperto, velocita: velocita) },
                alterna: { if dockGrande.isOpen { abbassaDockGrande() } else { apriDockGrande() } })
        }
    }

    /// Card del set in corso: nome, «Set 2 di 3» e tabellina con «Oggi» e la volta scorsa.
    private func cartaDelSet(_ set: SessionSet, indice: Int, aTempo: Bool) -> DockUnico.Carta {
        let totale = sessione.set[indice].filter { $0.kind == set.kind }.count
        let unita = Units.unit.symbol
        let senzaPeso = aTempo && sessione.pesoATempo(indice, set.targetWeight) == nil
        let colonne: [String] = aTempo
            ? (senzaPeso ? ["durata"] : [unita, "durata"])
            : [unita, "ripetizioni"]
        var oggi: [String]
        if aTempo {
            let durata = Clock.text(Double(sessione.obiettivoSecondi(set)))
            oggi = senzaPeso ? [durata] : [Units.show(set.targetWeight), durata]
        } else {
            oggi = [Units.show(set.targetWeight), "\(set.targetReps)"]
        }
        var scorsa: (data: String, valori: [String])?
        if let prima = sessione.voltaScorsa(indice: indice, set) {
            var valori: [String]
            let peso = prima.fatto.weight.map { Units.show($0) } ?? "—"
            if aTempo {
                let durata = prima.fatto.seconds.map { Clock.text(Double($0)) } ?? "—"
                valori = senzaPeso ? [durata] : [peso, durata]
            } else {
                valori = [peso, prima.fatto.reps.map { "\($0)" } ?? "—"]
            }
            scorsa = (LastTime.dateText(prima.data), valori)
        }
        return DockUnico.Carta(nome: sessione.esercizioCorrente?.name ?? "",
                               riga: FullDockText.setOf(set.kind, sessione.numeroSetCorrente, total: totale),
                               colonne: colonne, oggi: oggi, scorsa: scorsa)
    }

    // MARK: Dock

    /// Cambia a ogni passaggio del dock (riscaldamento, cambio, 3-2-1, set, recupero): serve ad animarlo.
    private var chiaveDock: Int {
        switch sessione.fase {
        case .warmUp: return 1
        case .changeover: return sessione.esercizioFinito != nil ? 2 : 3
        case let .countdown(_, _, tipo): return tipo == .rest ? 4 : 5
        case .inSet: return setCorrenteATempo ? 6 : 7
        case .rest: return 8
        case .finished: return 9
        }
    }

    private func dockSessione(ora: Date) -> DockSessione? {
        switch sessione.fase {
        case let .warmUp(dal):
            return DockSessione(
                sfondo: .riscaldamento, coloreEtichetta: .riscaldamentoTenue, coloreTesto: .white,
                titolo: "Riscaldamento in corso",
                tempo: SessionText.clock(sessione.trascorso(da: dal, a: ora)),
                secondario: DockSessione.Secondario(titolo: "Salta") { sessione.riscaldamentoFatto() },
                principale: DockSessione.Pulsante(titolo: "Riscaldamento fatto") { sessione.riscaldamentoFatto() })
        case let .changeover(dal) where sessione.esercizioFinito != nil:
            // Fine dell'ultimo set di un esercizio (tavola 6): si resta qui, «Vai a …» apre il cambio.
            let prossimo = sessione.macchina.currentExerciseIndex.map { sessione.esercizi[$0] }
            let nome = prossimo?.name ?? ""
            return DockSessione(
                sfondo: .piastra, coloreEtichetta: .piastraTenue, coloreTesto: .white,
                titolo: "Cambio esercizio",
                tempo: SessionText.clock(sessione.trascorso(da: dal, a: ora)),
                principale: DockSessione.Pulsante(titolo: NextExerciseText.goTo(nome)) {
                    sessione.vaiAlProssimo()
                })
        case let .changeover(dal):
            return DockSessione(
                sfondo: .piastra, coloreEtichetta: .piastraTenue, coloreTesto: .white,
                titolo: "Cambio esercizio",
                tempo: SessionText.clock(sessione.trascorso(da: dal, a: ora)),
                secondario: sessione.puoRimandare
                    ? DockSessione.Secondario(titolo: "Rimanda", azione: { sessione.rimanda() })
                    : nil,
                principale: sessione.daScegliere
                    ? Optional(DockSessione.Pulsante(titolo: "Scegli esercizi", icona: "plus",
                                                     azione: { aggiungiAperto = true }))
                    : pulsanteInizia)
        case let .countdown(dal, inizioPausa, tipo):
            return DockSessione(
                sfondo: .piastra, coloreEtichetta: .piastraTenue, coloreTesto: .white,
                titolo: tipo == .rest ? "Recupero finito" : "Cambio esercizio",
                tempo: SessionText.clock(sessione.trascorso(da: inizioPausa, a: dal)))
        case let .inSet(dal) where setCorrenteATempo:
            let obiettivo = sessione.setCorrente.map(sessione.obiettivoSecondi) ?? DurationLimits.standard
            let trascorsi = sessione.trascorso(da: dal, a: ora)
            return DockSessione(
                sfondo: .foglio, coloreEtichetta: .inchiostroTenue, coloreTesto: .inchiostro,
                titolo: setCorrente(TimedText.inProgress),
                tempo: TimedText.remaining(elapsed: trascorsi, target: obiettivo),
                principale: DockSessione.Pulsante(titolo: setCorrente(SessionText.doneTitle), sfondo: .inchiostro, testo: .suInchiostro) {
                    Aptica.setFatto.dai()
                    sessione.setFatto()
                },
                bordoSopra: true,
                notaTempo: TimedText.of(seconds: obiettivo),
                avanzamento: TimedText.progress(elapsed: trascorsi, target: obiettivo),
                avanzamentoFluido: (sessione.ancora(dal, ora), obiettivo))
        case let .inSet(dal):
            return DockSessione(
                sfondo: .foglio, coloreEtichetta: .inchiostroTenue, coloreTesto: .inchiostro,
                titolo: setCorrente(SessionText.inProgress),
                tempo: SessionText.clock(sessione.trascorso(da: dal, a: ora)),
                principale: DockSessione.Pulsante(titolo: setCorrente(SessionText.doneTitle), sfondo: .inchiostro, testo: .suInchiostro) {
                    Aptica.setFatto.dai()
                    sessione.setFatto()
                },
                bordoSopra: true)
        case let .rest(dal):
            let parti = SessionText.splitLabel(sessione.etichettaRecupero)
            let calda = sessione.dopoAvvicinamento
            return DockSessione(
                sfondo: calda ? .recuperoAvvicinamento : .recupero,
                coloreEtichetta: calda ? .avvicinamentoTenue : .recuperoTenue, coloreTesto: .white,
                titolo: parti.title,
                tempo: RestTimer.display(mode: sessione.modoRecupero, elapsed: sessione.trascorso(da: dal, a: ora),
                                         duration: sessione.durataRecupero),
                secondario: sessione.modoRecupero == .countdown
                    ? DockSessione.Secondario(titolo: "+15 s", azione: { sessione.aggiungiQuindiciSecondi() })
                    : nil,
                principale: pulsanteInizia,
                azioneTempo: calda ? nil : { sessione.cambiaModoRecupero() },
                sottotitolo: parti.detail)
        case .finished:
            return nil
        }
    }

    private var pulsanteInizia: DockSessione.Pulsante? {
        guard let set = sessione.setCorrente else { return nil }
        let dettaglio: String
        if let indice = sessione.macchina.currentExerciseIndex, sessione.aTempo(indice) {
            dettaglio = TimedText.value(seconds: sessione.obiettivoSecondi(set),
                                        weight: sessione.pesoATempo(indice, set.targetWeight))
        } else {
            dettaglio = SessionText.weightReps(set.targetWeight, set.targetReps)
        }
        return DockSessione.Pulsante(titolo: setCorrente(SessionText.startTitle), dettaglio: dettaglio) {
            sessione.inizia()
        }
    }

    /// Il set di adesso è di un esercizio a tempo.
    private var setCorrenteATempo: Bool {
        sessione.macchina.currentExerciseIndex.map(sessione.aTempo) ?? false
    }

    private func setCorrente(_ testo: (SetKind, Int) -> String) -> String {
        testo(sessione.setCorrente?.kind ?? .work, sessione.numeroSetCorrente)
    }

    // MARK: Avviso dopo «Set fatto»

    /// Avviso dopo «Set fatto» (UI v6, tavole 5, 6, 7 e 16): tre righe che non escono mai dai bordi e non
    /// scorrono in orizzontale. «Set N fatto, 65 kg» con «Annulla»; ripetizioni (o durata) grandi al centro con
    /// − e + da 64 e lo scarto sull'obiettivo sotto; «Com'è andato?» con le faccine (solo set di lavoro, se
    /// l'impostazione è accesa). In fondo la barretta del tempo rimasto: 15 s fissi, i tocchi non li rinnovano. Dietro, il contenuto è sfocato e un tocco fuori dall'avviso conferma e chiude (D2).
    private func avvisoSetFatto(_ set: SessionSet) -> some View {
        let indice = sessione.avviso?.esercizio ?? 0
        let numeri = SessionText.numbers(sessione.set[indice].map(\.kind))
        let numero = numeri[safe: sessione.avviso?.set ?? 0] ?? 1
        let aTempo = sessione.aTempo(indice)
        let peso: Double? = aTempo
            ? sessione.pesoATempo(indice, set.weight ?? set.targetWeight)
            : (set.weight ?? set.targetWeight)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityHidden(true)
                Text(NoticeText.title(set.kind, numero, weight: peso))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    sessione.annullaSetFatto()
                } label: {
                    Text("Annulla")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Color.lamiera, in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
            .padding(.leading, 4)

            if aTempo {
                let obiettivo = sessione.obiettivoSecondi(set)
                let secondi = set.seconds ?? obiettivo
                rigaValore(valore: Clock.text(Double(secondi)),
                           sotto: TimedText.doneNote(seconds: secondi, target: obiettivo),
                           meno: "Cinque secondi in meno", piu: "Cinque secondi in più",
                           menoAttivo: secondi > DurationLimits.range.lowerBound,
                           piuAttivo: secondi < DurationLimits.range.upperBound) { passo in
                    sessione.cambiaSecondi(di: passo)
                }
                Text(TimedText.noticeDetail(seconds: secondi, target: obiettivo))
                    .font(.footnote)
                    .foregroundStyle(Color.inchiostroTenue)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 4)
                    .padding(.top, -4)
            } else {
                let ripetizioni = set.reps ?? set.targetReps
                rigaValore(valore: "\(ripetizioni)",
                           sotto: NoticeText.repsDelta(done: ripetizioni, target: set.targetReps),
                           meno: "Una ripetizione in meno", piu: "Una ripetizione in più",
                           menoAttivo: ripetizioni > EntryLimits.reps.lowerBound,
                           piuAttivo: ripetizioni < EntryLimits.reps.upperBound) { passo in
                    sessione.cambiaRipetizioni(di: passo)
                }
            }

            if chiediFaccina && set.kind != .approach {
                SceltaFaccina(scelta: set.feeling) { faccina in
                    sessione.scegliFaccina(faccina)
                }
            }

            if let scadenza = sessione.avviso?.scadenza {
                TimelineView(.animation) { contesto in
                    BarraAvviso(restante: NoticeText.remaining(until: scadenza, now: contesto.date))
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
        }
        // Il tocco sull'avviso (fuori dai pulsanti) non arriva al livello sotto, che lo conferma e lo chiude.
        .contentShape(Rectangle())
        .onTapGesture { }
        .modifier(StileAvviso(schema: schema, inFondo: sessione.fase == .finished))
    }

    /// Riga centrale dell'avviso: − da 64, valore a 48 con lo scarto sotto, + da 64.
    private func rigaValore(valore: String, sotto: String, meno: String, piu: String,
                            menoAttivo: Bool, piuAttivo: Bool,
                            cambia: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            tastoAvviso("minus", etichetta: meno, attivo: menoAttivo) { cambia(-1) }
            VStack(spacing: 2) {
                Text(valore)
                    .font(.piastra(48))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .numeriCheRuotano(valore)
                Text(sotto)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.inchiostroTenue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            tastoAvviso("plus", etichetta: piu, attivo: piuAttivo) { cambia(1) }
        }
    }

    private func tastoAvviso(_ icona: String, etichetta: String, attivo: Bool,
                             azione: @escaping () -> Void) -> some View {
        Button(action: { Aptica.tick(piu: icona == "plus"); azione() }) {
            Image(systemName: icona)
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 64, height: 64)
                .background(Color.lamiera, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!attivo)
        .opacity(attivo ? 1 : 0.35)
        .accessibilityLabel(etichetta)
    }

    // MARK: 3-2-1

    /// Anello sottile che si svuota nel tempo del 3-2-1, numero bianco al centro
    /// (al posto del cerchio giallo pieno: scelta dell'utente del 24/11, alternativa A).
    /// Numero e anello si leggono da `Countdown` con la stessa data di partenza dei bip.
    private func contoAllaRovescia(ora: Date, dal: Date) -> some View {
        let restante = Countdown.ring(at: ora, since: dal)
        return VStack(spacing: 16) {
            Text(setCorrente(SessionText.countdownTitle))
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.piastraTenue)
            Text("\(Countdown.value(at: ora, since: dal))")
                .font(.piastra(140))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 200, height: 200)
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.14), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: restante)
                        .stroke(Color.perno, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            Button {
                sessione.annullaContoAllaRovescia()
            } label: {
                Text("Annulla")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(height: 44)
                    .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(UIColor(hex: 0x14181B)).opacity(0.72).ignoresSafeArea())
    }
}

/// Con l'avviso aperto il contenuto della sessione (sopra il dock) è sfocato e non risponde ai tocchi (D2);
/// un tocco lì conferma i valori e chiude l'avviso. Con «Riduci trasparenza» la sfocatura diventa un velo opaco.
private struct SfocaDietroAvviso: ViewModifier {
    let attivo: Bool
    let conferma: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var menoTrasparenza
    @Environment(\.accessibilityReduceMotion) private var menoMovimento

    func body(content: Content) -> some View {
        content
            .blur(radius: attivo && !menoTrasparenza ? 8 : 0)
            .allowsHitTesting(!attivo)
            .overlay {
                if attivo {
                    Color.lamiera.opacity(menoTrasparenza ? 0.96 : 0.0001)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: conferma)
                        .accessibilityHidden(true)
                }
            }
            .animation(menoMovimento ? nil : .easeInOut(duration: 0.2), value: attivo)
    }
}

/// Forma dell'avviso dopo «Set fatto» (sopra il dock), uguale per ripetizioni e tempo: 12 pt dai bordi,
/// angoli da 24, ombra; testo fino a xxxLarge così le righe non escono mai dai bordi.
private struct StileAvviso: ViewModifier {
    let schema: ColorScheme
    /// Fine sessione (tavola 7): senza dock l'avviso scende in fondo.
    var inFondo = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color.inchiostro)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.top, 12)
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background(Color.foglio, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                // Nel tema scuro l'avviso ha un bordo sottile per staccarsi dal dock.
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.inchiostro.opacity(schema == .dark ? 0.08 : 0), lineWidth: 1)
            }
            .shadow(color: Color.ombra.opacity(schema == .dark ? 0.5 : 0.24), radius: 16, x: 0, y: 12)
            .shadow(color: Color.ombra.opacity(0.16), radius: 4, x: 0, y: 2)
            .padding(.horizontal, 12)
            .padding(.bottom, inFondo ? 40 : 236)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(edges: .bottom)
            .transition(.opacity)
    }
}

/// Barretta del tempo che resta prima che l'avviso si chiuda da solo (alta 4, dentro la card).
private struct BarraAvviso: View {
    let restante: Double

    var body: some View {
        GeometryReader { spazio in
            Capsule()
                .fill(Color.lamiera)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.inchiostroTenue)
                        .frame(width: spazio.size.width * restante)
                }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Si chiude da solo")
        .accessibilityValue("\(Int((restante * NoticeText.duration).rounded(.up))) secondi")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Posizione del contenuto rispetto alla cima della pagina della sessione (0 = in cima).
private struct CimaPagina: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Trascina giù per ridurre (UI v6, tavola 14): con la pagina scorsa in cima, un trascinamento lungo verso il
/// basso stacca la sessione (angoli arrotondati, maniglia, ombra) e lascia vedere dietro la lamiera, senza la card;
/// oltre la soglia compare «Lascia per ridurre» e lasciando la sessione si riduce, come con la freccia giù.
/// Sotto la soglia torna al suo posto. Il gesto parte solo se è verso il basso e dalla cima della pagina.
private struct TrascinaPerRidurre<Contenuto: View>: View {
    let inCima: Bool
    let riduci: () -> Void
    @ViewBuilder let contenuto: () -> Contenuto

    @State private var spostamento: CGFloat = 0
    @State private var valido: Bool?
    @State private var oltre = false
    private let soglia: CGFloat = 160

    var body: some View {
        ZStack(alignment: .top) {
            if spostamento > 0 {
                dietro
            }
            contenuto()
                // Ritaglio a tutto schermo (aree sicure comprese), arrotondato solo mentre si trascina.
                .mask {
                    RoundedRectangle(cornerRadius: spostamento > 0 ? 28 : 0, style: .continuous)
                        .ignoresSafeArea()
                }
                .overlay(alignment: .top) {
                    if spostamento > 0 {
                        Capsule()
                            .fill(Color.linea)
                            .frame(width: 36, height: 5)
                            .padding(.top, 8)
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: Color.ombra.opacity(spostamento > 0 ? 0.25 : 0), radius: 15, x: 0, y: -8)
                .offset(y: spostamento)
        }
        .simultaneousGesture(trascinamento)
    }

    /// Dietro la sessione staccata: la lamiera della Home, senza la card della sessione (che compare con una
    /// dissolvenza dopo il rilascio, in `SezioniView`), e, oltre la soglia, «Lascia per ridurre».
    private var dietro: some View {
        ZStack(alignment: .top) {
            Color.lamiera.ignoresSafeArea()
            if oltre {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 12, weight: .bold))
                    Text("Lascia per ridurre")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundStyle(Color.suInchiostro)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Color.inchiostro, in: Capsule())
                .padding(.top, max(140, spostamento - 34))
                .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
    }

    private var trascinamento: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { valore in
                if valido == nil {
                    valido = inCima && valore.translation.height > 0
                        && abs(valore.translation.height) > abs(valore.translation.width)
                }
                guard valido == true else { return }
                spostamento = max(0, valore.translation.height)
                let passata = spostamento > soglia
                if passata != oltre {
                    withAnimation(.easeOut(duration: 0.15)) { oltre = passata }
                    if passata { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                }
            }
            .onEnded { _ in
                defer { valido = nil }
                guard valido == true else { return }
                if oltre {
                    riduci()
                    // La schermata si chiude: riparte da zero alla prossima apertura.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        spostamento = 0
                        oltre = false
                    }
                } else {
                    withAnimation(.snappy) {
                        spostamento = 0
                        oltre = false
                    }
                }
            }
    }
}
