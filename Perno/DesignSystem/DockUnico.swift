import SwiftUI
import PernoCore

/// Il dock della sessione (UI v7, tavole 17, 18 e 18b): **un solo contenitore** che cambia altezza seguendo il dito.
/// Da piccolo (224 pt) ha la maniglia, il titolo da 20 pt, il tempo a 64 pt e il pulsante principale; trascinando in su
/// cresce fin poco sotto la Dynamic Island (I22), il tempo passa da 64 a 128 pt e va al centro, compaiono la testata
/// con la pausa e la card del set. Angoli e maniglia restano: si vede che è lo stesso dock. Dietro, la pagina si
/// scurisce e si sfoca; un tocco sulla striscia sopra lo chiude. Trascinando giù in un punto che non sia un
/// pulsante torna piccolo. Al rilascio un colpo veloce decide da solo, altrimenti la posizione (`FullDock`, I20),
/// poi una molla morbida senza rimbalzi. Durante il 3-2-1 il trascinamento è bloccato.
///
/// I21: mentre il dito lo tiene il dock usa un avanzamento suo (`trascinato`), così la sessione dietro non si
/// ridisegna a ogni fotogramma; il gesto si misura sullo schermo (non sul dock, che si muove col dito) e il tempo
/// cambia dimensione con una scala, senza ricalcolare il testo.
struct DockUnico: View {
    struct Carta {
        let nome: String
        /// «Set 2 di 3».
        let riga: String
        /// Colonne della tabellina: «kg», «ripetizioni» (a tempo «durata»).
        let colonne: [String]
        let oggi: [String]
        let scorsa: (data: String, valori: [String])?
    }

    /// Quello che serve solo a schermo intero.
    struct Grande {
        let sfondo: Color
        let tenue: Color
        let testo: Color
        let nomeSessione: String
        let tempoSessione: String
        let esercizio: String
        /// Set in corso e 3-2-1: card con la tabellina.
        let carta: Carta?
        /// Recupero: «Poi set 2 di 3» sotto il nome.
        let poi: String?
        /// Sotto il tempo: «Set in corso», «Recupero» e, sotto, «di solito 2:10».
        let sotto: String
        let sottoDettaglio: String?
    }

    /// 0 = dock piccolo, 1 = a schermo intero (un poco oltre durante la resistenza del gesto).
    @Binding var progresso: Double
    let base: DockSessione
    let grande: Grande
    /// Al posto del tempo (3-2-1: il numero).
    var tempoGrande: String? = nil
    /// Anello che si svuota (3-2-1 e set a tempo), frazione rimasta.
    var anello: Double? = nil
    /// «Annulla» del 3-2-1, al posto del pulsante principale.
    var annulla: (() -> Void)? = nil
    /// Pausa della sessione (F1): tondo in alto a destra; `nil` durante il 3-2-1.
    var pausa: (() -> Void)? = nil
    var trascinabile = true
    var menoMovimento = false
    /// Al rilascio: aperto o chiuso. Il dock la chiama dentro la molla che parte dalla velocità del gesto.
    let rilascia: (_ aperto: Bool) -> Void
    /// Apre o chiude senza gesto (azione di accessibilità, «Riduci movimento»).
    let alterna: () -> Void

    static let altezza: CGFloat = 224
    /// Spazio tra l'area sicura in alto (Dynamic Island) e il dock grande (I22).
    static let spazioSopra: CGFloat = 10

    /// Area sicura in alto della finestra: il dock ignora l'area sicura, quindi la sua non la vede.
    @MainActor private static var areaSicuraSopra: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .safeAreaInsets.top ?? 0
    }

    @State private var inizio: Double?
    /// Avanzamento mentre il dito tiene il dock (I21); `nil` = vale `progresso`.
    @State private var trascinato: Double?
    @State private var larghezzaTempo: CGFloat = 0
    @ScaledMetric(relativeTo: .title3) private var titolo20: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var dettaglio15: CGFloat = 15

    private struct Misure {
        let larghezza: CGFloat
        let schermo: CGFloat
        let corsa: CGFloat
        let p: CGFloat
        let pc: CGFloat
        let e: CGFloat
        let sopra: CGFloat
        /// Dove sta, sullo schermo, la cima del dock grande (sotto la Dynamic Island).
        let cima: CGFloat
        let piccolo: CGFloat
        let grande: CGFloat
        var alto: CGFloat { max(DockUnico.altezza, DockUnico.altezza + p * corsa) }
        /// Il dock piccolo tirato giù oltre la corsa (resistenza): scende un poco.
        var giu: CGFloat { p < 0 ? min(24, -p * corsa) : 0 }
    }

    private static func passo(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    var body: some View {
        GeometryReader { geo in
            let cima = max(geo.safeAreaInsets.top, Self.areaSicuraSopra, 20) + Self.spazioSopra
            let corsa = max(1, geo.size.height - cima - Self.altezza)
            let p = CGFloat(trascinato ?? progresso)
            let pc = min(1, max(0, p))
            let m = Misure(larghezza: geo.size.width, schermo: geo.size.height, corsa: corsa, p: p, pc: pc,
                           e: Self.passo(pc, 0, 1), sopra: 4, cima: cima,
                           piccolo: 1 - Self.passo(pc, 0, 0.45), grande: Self.passo(pc, 0.55, 1))
            ZStack(alignment: .bottom) {
                dietro(m)
                contenitore(m)
                    .frame(width: m.larghezza, height: m.alto)
                    .clipShape(forma)
                    .contentShape(forma)
                    .offset(y: m.giu)
                    .gesture(trascinamento(corsa: corsa), including: trascinabile ? .all : .subviews)
            }
            .frame(width: m.larghezza, height: m.schermo, alignment: .bottom)
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: progresso < 0.5 ? "Apri il dock a schermo intero" : "Riduci il dock") {
            if trascinabile { alterna() }
        }
    }

    /// Angoli in alto sempre da 20 pt, anche da grande (I22).
    private var forma: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous)
    }

    /// La pagina dietro: scurita e sfocata mentre il dock sale. Da aperto si vede nella striscia sopra il dock
    /// e un tocco lì lo chiude (non durante il 3-2-1).
    @ViewBuilder
    private func dietro(_ m: Misure) -> some View {
        if m.pc > 0.001 {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.32)
            }
            .opacity(Double(m.pc))
            .contentShape(Rectangle())
            .onTapGesture { if trascinabile { alterna() } }
            .allowsHitTesting(m.pc >= 0.5)
            .accessibilityHidden(true)
        }
    }

    // MARK: Gesto

    private func trascinamento(corsa: CGFloat) -> some Gesture {
        // Misurato sullo schermo: misurato sul dock, che cresce sotto il dito, il gesto tremerebbe (I21).
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { gesto in
                guard trascinabile, !menoMovimento else { return }
                if inizio == nil { inizio = progresso }
                trascinato = FullDock.progress(start: inizio ?? progresso,
                                               translationY: Double(gesto.translation.height),
                                               travel: Double(corsa))
            }
            .onEnded { gesto in
                defer { inizio = nil }
                guard trascinabile else {
                    trascinato = nil
                    return
                }
                if menoMovimento {
                    // Solo dissolvenza: il gesto non segue il dito, vale la direzione.
                    let verso = FullDock.swipe(translationX: Double(gesto.translation.width),
                                               translationY: Double(gesto.translation.height))
                    if (verso == .up && progresso < 0.5) || (verso == .down && progresso >= 0.5) { alterna() }
                    return
                }
                guard inizio != nil, let attuale = trascinato else {
                    trascinato = nil
                    return
                }
                let velocita = Double(-gesto.velocity.height)
                let aperto = FullDock.shouldOpen(progress: attuale, speed: velocita)
                let spinta = FullDock.springVelocity(velocity: velocita / Double(corsa), from: attuale,
                                                     to: aperto ? 1 : 0)
                // Nella stessa molla: il dock lascia il suo avanzamento e la sessione prende quello finale.
                withAnimation(.interpolatingSpring(duration: 0.45, bounce: 0, initialVelocity: spinta)) {
                    trascinato = nil
                    rilascia(aperto)
                }
            }
    }

    // MARK: Contenitore

    private func contenitore(_ m: Misure) -> some View {
        ZStack(alignment: .top) {
            fondo(m)
            stratoPiccolo(m)
                .opacity(m.piccolo)
                .allowsHitTesting(m.pc < 0.5)
            stratoGrande(m)
                .opacity(m.grande)
                .allowsHitTesting(m.pc >= 0.5)
            if let anello {
                let diametro = min(270, m.larghezza - 80)
                AnelloDock(restante: anello, colore: grande.testo)
                    .frame(width: diametro, height: diametro)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .offset(y: centroTempo(m) - diametro / 2)
                    .opacity(m.grande)
                    .allowsHitTesting(false)
            }
            maniglia(m)
            tempo(m)
            pulsanti(m)
        }
    }

    private func fondo(_ m: Misure) -> some View {
        ZStack {
            base.sfondo
            grande.sfondo.opacity(m.grande)
        }
        .shadow(color: base.bordoSopra ? Color.inchiostro.opacity(0.08 * m.piccolo) : .clear, radius: 0, x: 0, y: -1)
    }

    private func maniglia(_ m: Misure) -> some View {
        let colore = m.pc > 0.5 ? grande.tenue : base.coloreEtichetta
        return Capsule()
            .fill(colore.opacity(0.7))
            .frame(width: 40, height: 5)
            .frame(maxWidth: .infinity, alignment: .top)
            .offset(y: 8)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    // MARK: Tempo condiviso

    /// Centro verticale del tempo (dalla cima del dock): nel dock piccolo sulla riga del titolo, da grande al
    /// centro dello schermo (almeno sotto la card, sugli schermi bassi).
    private func centroTempo(_ m: Misure) -> CGFloat {
        let piccolo: CGFloat = base.sottotitolo == nil ? 69 : 80
        let grandeY = max(m.schermo / 2, 410) - m.cima
        return piccolo + (grandeY - piccolo) * m.e
    }

    /// Il tempo è sempre scritto a 128 pt e scalato (metà nel dock piccolo): durante il gesto cambia solo la
    /// scala, il testo non si ricalcola (I21).
    private func tempo(_ m: Misure) -> some View {
        let scala = 0.5 + 0.5 * m.e
        let testo = tempoGrande ?? base.tempo
        let colore = m.pc > 0.5 ? grande.testo : base.coloreTesto
        return Text(testo)
            .font(.piastra(128))
            .monospacedDigit()
            .foregroundStyle(colore)
            .lineLimit(1)
            .fixedSize()
            .background(GeometryReader { spazio in
                Color.clear.preference(key: LarghezzaTempoChiave.self, value: spazio.size.width)
            })
            .onPreferenceChange(LarghezzaTempoChiave.self) { larghezza in
                // Serve alla riga del dock piccolo (a 64 pt, metà). I26: si aggiorna sempre, anche a dock aperto
                // (la misura è a 128 pt, non dipende dalla scala): altrimenti, richiuso il dock, il posto riservato
                // al tempo restava vecchio e «+15 s» finiva sotto le cifre.
                let piccola = larghezza / 2
                if abs(larghezzaTempo - piccola) > 0.5 { larghezzaTempo = piccola }
            }
            .contentShape(Rectangle())
            .onTapGesture { base.azioneTempo?() }
            .allowsHitTesting(base.azioneTempo != nil)
            .scaleEffect(scala)
            .frame(height: 128)
            .alignmentGuide(.leading) { d in
                // `d.width` è la larghezza a 128 pt: si allinea quella che si vede.
                let visibile = d.width * scala
                let aDestra = m.larghezza - 20 - visibile
                let alCentro = (m.larghezza - visibile) / 2
                return -(aDestra * (1 - m.e) + alCentro * m.e - (d.width - visibile) / 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(y: centroTempo(m) - 64)
            .accessibilityLabel(testo)
            .accessibilityHint(base.azioneTempo != nil ? "Passa tra cronometro e conto alla rovescia" : "")
            .accessibilityAddTraits(base.azioneTempo != nil ? .isButton : [])
    }

    // MARK: Dock piccolo

    private func stratoPiccolo(_ m: Misure) -> some View {
        let sotto = base.sottotitolo != nil
        return ZStack(alignment: .top) {
            HStack(alignment: sotto ? .bottom : .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(base.titolo)
                        .font(.system(size: titolo20, weight: .semibold))
                        .foregroundStyle(base.coloreTesto)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let sottotitolo = base.sottotitolo {
                        Text(sottotitolo)
                            .font(.system(size: dettaglio15, weight: .medium))
                            .foregroundStyle(base.coloreEtichetta)
                            .lineLimit(1)
                    }
                }
                .padding(.bottom, sotto ? 8 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let nota = base.notaTempo {
                    Text(nota)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(base.coloreEtichetta)
                        .lineLimit(1)
                        .fixedSize()
                }
                if let secondario = base.secondario {
                    Button(action: secondario.azione) {
                        Text(secondario.titolo)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(base.coloreTesto)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(base.coloreTesto.opacity(0.16),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .layoutPriority(1)
                }
                // Posto del tempo, che sta sopra (stesso elemento del dock grande).
                Color.clear.frame(width: larghezzaTempo, height: 1)
                    .layoutPriority(2)
            }
            .padding(.horizontal, 20)
            .frame(height: 77)
            .offset(y: 31)

            if let fluido = base.avanzamentoFluido {
                TimelineView(.animation) { contesto in
                    BarraAvanzamento(valore: TimedText.progress(elapsed: contesto.date.timeIntervalSince(fluido.dal),
                                                                target: fluido.secondi),
                                     colore: base.coloreTesto)
                }
                .padding(.horizontal, 20)
                .offset(y: 106)
            } else if let avanzamento = base.avanzamento {
                BarraAvanzamento(valore: avanzamento, colore: base.coloreTesto)
                    .padding(.horizontal, 20)
                    .offset(y: 106)
            }
        }
    }

    // MARK: Dock grande

    private func stratoGrande(_ m: Misure) -> some View {
        let y0 = m.sopra + 6
        return ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                testata
                if let carta = grande.carta {
                    cartaSet(carta)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(grande.esercizio)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(grande.testo)
                            .lineLimit(2)
                        if let poi = grande.poi {
                            Text(poi)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(grande.tenue)
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .offset(y: y0 + 9)

            VStack(spacing: 2) {
                Text(grande.sotto)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(grande.carta != nil ? grande.tenue : grande.testo)
                if let dettaglio = grande.sottoDettaglio {
                    Text(dettaglio)
                        .font(.system(size: 15))
                        .foregroundStyle(grande.tenue)
                }
            }
            .frame(maxWidth: .infinity)
            .offset(y: centroTempo(m) + 66)

            if base.secondario != nil, annulla == nil, let secondario = base.secondario {
                VStack {
                    Spacer()
                    Button(action: secondario.azione) {
                        Text(secondario.titolo)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(grande.testo)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .background(grande.testo.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 36 + 72 + 12)
                }
            }
        }
    }

    private var testata: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(grande.nomeSessione)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(grande.tenue)
                    .lineLimit(1)
                Text(grande.tempoSessione)
                    .font(.piastra(22))
                    .monospacedDigit()
                    .foregroundStyle(grande.tenue)
            }
            Spacer(minLength: 0)
            if let pausa {
                Button(action: pausa) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(grande.testo)
                        .frame(width: 56, height: 56)
                        .background(grande.tenue.opacity(0.2), in: Circle())
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -8)
                .accessibilityLabel("Metti in pausa")
            }
        }
        .frame(height: 72)
    }

    private func cartaSet(_ carta: Carta) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(carta.nome)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(grande.testo)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Text(carta.riga)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(grande.tenue)
                    .lineLimit(1)
            }
            riga(etichetta: "", valori: carta.colonne) { testo in
                Text(testo).font(.system(size: 13, weight: .semibold)).foregroundStyle(grande.tenue)
            }
            riga(etichetta: "Oggi", valori: carta.oggi) { testo in
                Text(testo).font(.piastra(44)).monospacedDigit().foregroundStyle(grande.testo)
            }
            if let scorsa = carta.scorsa {
                riga(etichetta: scorsa.data, valori: scorsa.valori, tenue: true) { testo in
                    Text(testo).font(.piastra(26, peso: .medium)).monospacedDigit().foregroundStyle(grande.tenue)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(Color.lamiera, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func riga<V: View>(etichetta: String, valori: [String], tenue: Bool = false,
                               @ViewBuilder valore: @escaping (String) -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(etichetta)
                .font(.system(size: 15, weight: tenue ? .medium : .semibold))
                .foregroundStyle(tenue ? grande.tenue : grande.testo)
                .lineLimit(1)
                .frame(width: 64, alignment: .leading)
            ForEach(Array(valori.enumerated()), id: \.offset) { _, testo in
                valore(testo)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    // MARK: Pulsante principale

    private func pulsanti(_ m: Misure) -> some View {
        let altezza = 64 + 8 * m.e
        let colore = m.pc > 0.5 ? grande.testo : base.coloreTesto
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            if let annulla {
                Button(action: annulla) {
                    Text("Annulla")
                        .font(.system(size: titolo20, weight: .semibold))
                        .foregroundStyle(colore)
                        .frame(maxWidth: .infinity, minHeight: altezza, maxHeight: altezza)
                        .background(colore.opacity(0.12), in: RoundedRectangle(cornerRadius: 12 + 2 * m.e, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let principale = base.principale {
                Button(action: principale.azione) {
                    HStack(spacing: 12) {
                        if let icona = principale.icona {
                            Image(systemName: icona)
                                .font(.system(size: 19, weight: .semibold))
                                .padding(.trailing, -4)
                        }
                        Text(principale.titolo)
                            .font(.system(size: 19 + m.e, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let dettaglio = principale.dettaglio {
                            Text(dettaglio)
                                .font(.system(size: dettaglio15, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(principale.testo)
                    .frame(maxWidth: .infinity, minHeight: altezza, maxHeight: altezza)
                    .background(principale.sfondo, in: RoundedRectangle(cornerRadius: 12 + 2 * m.e, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 40 - 4 * m.e)
    }
}

private struct LarghezzaTempoChiave: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Anello che si svuota (3-2-1 e set a tempo): traccia sottile, arco in `colore` e il perno giallo in testa.
private struct AnelloDock: View {
    let restante: Double
    let colore: Color

    var body: some View {
        let frazione = min(1, max(0, restante))
        ZStack {
            Circle().stroke(colore.opacity(0.14), lineWidth: 8)
            Circle()
                .trim(from: 0, to: frazione)
                .stroke(colore, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            GeometryReader { spazio in
                let raggio = spazio.size.width / 2
                let angolo = Angle.degrees(frazione * 360 - 90).radians
                if frazione > 0.02, frazione < 0.99 {
                    ZStack {
                        Circle().fill(Color.perno).frame(width: 20, height: 20)
                        Circle().fill(Color.suPerno).frame(width: 6, height: 6)
                    }
                    .position(x: raggio + raggio * CGFloat(cos(angolo)),
                              y: raggio + raggio * CGFloat(sin(angolo)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
