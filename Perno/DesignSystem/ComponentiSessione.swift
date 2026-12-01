import SwiftUI
import PernoCore

// Componenti propri della schermata della sessione (UI v3): piastra del set e dock.

// MARK: - Perno condiviso

private struct SpazioPernoKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Spazio in cui il perno passa da una piastra all'altra (C5): lo imposta la schermata della sessione.
    var spazioPerno: Namespace.ID? {
        get { self[SpazioPernoKey.self] }
        set { self[SpazioPernoKey.self] = newValue }
    }
}

extension View {
    /// Il perno della piastra di adesso e quello della piastrina del recupero sono lo stesso perno: cambiando
    /// piastra scivola dall'una all'altra (senza spazio, per esempio fuori dalla sessione, resta com'è).
    @ViewBuilder
    func pernoCondiviso(_ spazio: Namespace.ID?) -> some View {
        if let spazio {
            matchedGeometryEffect(id: "perno", in: spazio)
        } else {
            self
        }
    }
}

// MARK: - Piastra del set

/// Piastra di un set (D13: senza etichette «Set N», «obiettivo», «prossimo»: bastano colore e posizione):
/// adesso = grafite alta 88 pt con il perno; fatta = fondo chiaro pieno con la spunta; da fare = solo bordo e
/// numeri tenui. Le etichette restano solo per VoiceOver.
struct PiastraSet: View {
    enum Stato {
        /// `inCorso`: «in corso» a destra in alto durante il set. `evidenza` è il dato in chiaro a destra
        /// («+2,5 kg»), `nota` quello tenue («prima 60 × 12»).
        case adesso(inCorso: Bool, evidenza: String?, nota: String?)
        case fatta(nota: String?)
        case daFare
    }

    let nome: String
    let valore: String
    let stato: Stato
    /// Avvicinamento: tinta calda (UI v6) al posto della grafite.
    var calda = false
    /// Piastra fatta oltre l'obiettivo: badge «+3» accanto al valore (UI v6).
    var badge: String? = nil
    /// Piastra fatta: faccina piccola a destra (UI v6).
    var faccina: Feeling? = nil
    /// Piastra di lavoro fatta senza faccina: un posto vuoto tratteggiato dice che si può scegliere (D3).
    var faccinaVuota = false
    /// Solo per VoiceOver: «obiettivo», o «prossimo» durante il recupero (non si vede più).
    var notaDaFare = "obiettivo"
    /// Peso e ripetizioni in riquadri a larghezza fissa (48 / 16 / 26 pt), così i numeri stanno incolonnati
    /// da una piastra all'altra (I11). Senza, si mostra `valore` come testo unico (set a tempo).
    var valoreFisso: (peso: String, ripetizioni: String)? = nil
    /// Piastra fatta: durata del set, «0:42» (I11).
    var durata: String? = nil
    /// Piastra fatta: il set ha battuto il record (coppa grigia, I12).
    var coppa = false
    @Environment(\.spazioPerno) private var spazioPerno
    @Environment(\.dynamicTypeSize) private var dimensioneTesto

    /// Con il testo grande faccina, durata e coppa non stanno più nella piastra: si nascondono (I11).
    private var mostraDettagli: Bool { dimensioneTesto < .xxLarge }

    var body: some View {
        Group {
            switch stato {
            case let .adesso(inCorso, evidenza, nota):
                adesso(inCorso: inCorso, evidenza: evidenza, nota: nota)
            case let .fatta(nota):
                riga(fatta: true, nota: nota)
            case .daFare:
                riga(fatta: false, nota: nil)
            }
        }
        // Piastre ad altezza fissa (88 e 44 pt, come nelle tavole): il testo cresce fino a xxxLarge.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func adesso(inCorso: Bool, evidenza: String?, nota: String?) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.perno).frame(width: 26, height: 26)
                Circle().fill(Color.suPerno).frame(width: 8, height: 8)
            }
            .pernoCondiviso(spazioPerno)
            .frame(width: 28)
            Text(valore)
                .font(.piastra(48))
                .monospacedDigit()
                .foregroundStyle(Color.piastraTesto)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .numeriCheRuotano(valore)
            Spacer(minLength: 0)
            // A destra: «in corso» in alto durante il set, sotto «+2,5 kg» e «prima 60 × 12» (più tenue);
            // prima del set restano solo questi due, al centro.
            VStack(alignment: .trailing, spacing: 4) {
                if inCorso {
                    Text("in corso").fontWeight(.semibold).foregroundStyle(Color.piastraTesto)
                }
                if let evidenza {
                    Text(evidenza).fontWeight(.semibold).foregroundStyle(Color.piastraTesto)
                }
                if let nota {
                    Text(nota).foregroundStyle(calda ? Color.avvicinamentoTenue : Color.piastraTenue)
                }
            }
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .frame(maxHeight: .infinity, alignment: inCorso ? .top : .center)
            .padding(.vertical, inCorso ? 14 : 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88)
        .background(calda ? Color.avvicinamentoAdesso : Color.piastra,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(nome), adesso\(inCorso ? ", in corso" : ""). \(valore)")
    }

    private func valoreInRiquadri(_ valore: (peso: String, ripetizioni: String), fatta: Bool) -> some View {
        let colore = fatta ? Color.inchiostro : Color.inchiostroTenue
        let peso: Font.Weight = fatta ? .semibold : .medium
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(valore.peso)
                .font(.piastra(26, peso: peso)).foregroundStyle(colore)
                .frame(width: 48, alignment: .trailing)
            Text("×")
                .font(.system(size: 18, weight: .medium)).foregroundStyle(Color.inchiostroTenue)
                .frame(width: 16)
            Text(valore.ripetizioni)
                .font(.piastra(26, peso: peso)).foregroundStyle(colore)
                .frame(width: 26, alignment: .leading)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func riga(fatta: Bool, nota: String?) -> some View {
        HStack(spacing: 8) {
            Group {
                if fatta {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(calda ? Color.avvicinamentoFatto : Color.piastraFatta)
                        .frame(width: 20, height: 20)
                        .background(Color.inchiostro, in: Circle())
                } else {
                    Circle()
                        .strokeBorder(calda ? Color.riscaldamento : Color.inchiostroTenue, lineWidth: 2)
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: 28, alignment: .leading)
            HStack(spacing: 8) {
                if let valoreFisso {
                    valoreInRiquadri(valoreFisso, fatta: fatta)
                } else {
                    Text(valore)
                        .font(.piastra(26, peso: fatta ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(fatta ? Color.inchiostro : Color.inchiostroTenue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .numeriCheRuotano(valore)
                }
                if fatta, let badge {
                    Text(badge)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.suInchiostro)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(Color.inchiostro, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .fixedSize()
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if fatta, mostraDettagli, let faccina {
                    Faccina(tipo: faccina, dimensione: 20, colore: .inchiostroTenue)
                } else if fatta, mostraDettagli, faccinaVuota {
                    Circle()
                        .strokeBorder(Color.inchiostroTenue.opacity(0.45),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 3]))
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                }
                if let nota {
                    Text(nota)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.inchiostroTenue)
                        .lineLimit(1)
                }
                // Durata (46 pt) e coppa (18 pt) hanno il posto fisso a destra, anche vuoto.
                if fatta, mostraDettagli, durata != nil || coppa {
                    if let durata {
                        HStack(spacing: 4) {
                            Image(systemName: "clock").font(.system(size: 11, weight: .medium))
                            Text(durata).monospacedDigit()
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.inchiostroTenue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 46, alignment: .leading)
                    }
                    Group {
                        if coppa {
                            Image(systemName: "trophy")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.inchiostroTenue)
                        }
                    }
                    .frame(width: 18)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .background {
            if fatta {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(calda ? Color.avvicinamentoFatto : Color.piastraFatta)
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(calda ? Color.riscaldamento.opacity(0.38) : Color.inchiostro.opacity(0.22),
                                  lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fatta
            ? ([("\(nome) fatto, \(valore)"), badge.map { "\($0) sull'obiettivo" }, faccina?.word,
                durata.map { "durato \($0)" }, coppa ? "record" : nil]
                .compactMap { $0 }.joined(separator: ", "))
            : "\(nome), \(notaDaFare) \(valore)")
    }
}

/// Colonna «volta scorsa» a destra delle piastre (I11): 84 pt, peso 42 / × 14 / ripetizioni 22 in Barlow 20,
/// grigia. Vuota per gli avvicinamenti, «—» per un set che la volta scorsa non c'era.
struct ColonnaVoltaScorsa: View {
    enum Contenuto: Equatable {
        case vuota
        case nessuna
        case pesoRipetizioni(String, String)
        case testo(String)
    }

    let contenuto: Contenuto
    static let larghezza: CGFloat = 84

    var body: some View {
        Group {
            switch contenuto {
            case .vuota:
                Color.clear
            case .nessuna:
                Text("—").frame(maxWidth: .infinity, alignment: .trailing)
            case let .pesoRipetizioni(peso, ripetizioni):
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(peso).frame(width: 42, alignment: .trailing)
                    Text("×").font(.system(size: 16, weight: .medium)).frame(width: 14)
                    Text(ripetizioni).frame(width: 22, alignment: .leading)
                }
            case let .testo(testo):
                Text(testo).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.piastra(20, peso: .medium))
        .monospacedDigit()
        .foregroundStyle(Color.inchiostroTenue)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: Self.larghezza)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(etichetta)
        .accessibilityHidden(contenuto == .vuota)
    }

    private var etichetta: String {
        switch contenuto {
        case .vuota: return ""
        case .nessuna: return "la volta scorsa non c'era"
        case let .pesoRipetizioni(peso, ripetizioni): return "volta scorsa \(peso) per \(ripetizioni)"
        case let .testo(testo): return "volta scorsa \(testo)"
        }
    }
}

/// Recupero in corso come riga tra il set fatto e il set dopo (D12, al posto della piastrina di T7): la stessa
/// riga dei recuperi, più alta (44 pt), «Recupero 1:24» in blu a 18 pt, il perno giallo a sinistra (segna sempre
/// «adesso», C5), a destra «di solito 2:10» o «fissato a 2:00». Niente card e niente fondo.
struct RigaRecuperoInCorso: View {
    /// Dopo un avvicinamento (I13): testo nella tinta calda.
    var calda = false
    let tempo: String
    let nota: String?
    @Environment(\.spazioPerno) private var spazioPerno

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Color.perno).frame(width: 26, height: 26)
                Circle().fill(Color.suPerno).frame(width: 8, height: 8)
            }
            .pernoCondiviso(spazioPerno)
            .frame(width: 28)
            HStack(spacing: 8) {
                Text("Recupero")
                    .font(.system(size: 18, weight: .semibold))
                Text(tempo)
                    .font(.piastra(26))
                    .monospacedDigit()
            }
            .foregroundStyle(calda ? Color.recuperoAvvicinamentoTesto : Color.recuperoTesto)
            .lineLimit(1)
            Spacer(minLength: 0)
            if let nota {
                Text(nota)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.inchiostroTenue)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recupero in corso, \(tempo)")
    }
}

/// Riga sottile tra due set (D12): orologio e testo. «recupero 2:12» col tempo misurato (recupero finito) o
/// solo «recupero» (ancora da fare, più tenue).
struct RigaRecupero: View {
    let testo: String
    /// Recupero non ancora fatto: stessa riga, più tenue.
    var previsto = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock")
                .font(.system(size: 12, weight: .semibold))
            Text(testo)
                .font(.footnote.weight(.medium))
        }
        .foregroundStyle(Color.inchiostroTenue)
        .opacity(previsto ? 0.6 : 1)
        .padding(.leading, 20)
        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Dock

/// Cosa mostra il dock piccolo (UI v7): titolo da 20 pt (con un sottotitolo da 15 pt), tempo sempre a 64 pt a
/// destra, posto secondario accanto al tempo e il pulsante principale da 64 pt. Lo disegna `DockUnico`,
/// che è anche il dock a schermo intero: un solo contenitore che cambia altezza.
struct DockSessione {
    struct Pulsante {
        var titolo: String
        var dettaglio: String? = nil
        var icona: String? = nil
        var sfondo: Color = .white
        var testo: Color = .suPerno
        let azione: () -> Void
    }

    struct Secondario {
        var titolo: String
        let azione: () -> Void
    }

    let sfondo: Color
    let coloreEtichetta: Color
    let coloreTesto: Color
    /// Titolo della fase («Recupero», «Cambio esercizio», «Set 2 in corso»).
    let titolo: String
    let tempo: String
    var secondario: Secondario? = nil
    var principale: Pulsante? = nil
    var bordoSopra = false
    /// Tocco sul tempo (recupero: cronometro ↔ conto alla rovescia).
    var azioneTempo: (() -> Void)? = nil
    /// Set a tempo (UI v5): «di 0:45» accanto al tempo e barra di avanzamento (0…1) sotto.
    var notaTempo: String? = nil
    var avanzamento: Double? = nil
    /// Set a tempo: inizio e durata in secondi. La barra scorre fluida (a ogni fotogramma, D10) dal tempo
    /// trascorso, invece di avanzare a ogni aggiornamento del dock. Ha la precedenza su `avanzamento`.
    var avanzamentoFluido: (dal: Date, secondi: Int)? = nil
    /// Riga sotto il titolo («di solito 2:10» nel recupero).
    var sottotitolo: String? = nil
}

/// Barra del set a tempo (UI v5): parte passata nel colore del testo, il resto in trasparenza.
struct BarraAvanzamento: View {
    let valore: Double
    let colore: Color

    var body: some View {
        GeometryReader { spazio in
            ZStack(alignment: .leading) {
                Capsule().fill(colore.opacity(0.14))
                Capsule().fill(colore)
                    .frame(width: spazio.size.width * min(1, max(0, valore)))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Togli set scorrendo

/// Una sola piastra aperta alla volta: chi si apre lo dice qui, le altre si richiudono.
final class ScorriAperte: ObservableObject {
    static let shared = ScorriAperte()
    @Published var aperta: UUID?
    func chiudiTutte() { if aperta != nil { aperta = nil } }

    /// Finché è nel futuro, il tocco sotto la piastra non deve aprire il dettaglio: il gesto di scorrimento
    /// e il tocco del pulsante sotto partono insieme, e al rilascio il pulsante scatterebbe lo stesso.
    var tocchiBloccatiFinoA = Date.distantPast
    var tocchiBloccati: Bool { Date() < tocchiBloccatiFinoA }
}

extension View {
    /// Richiude «Rimuovi» se la lista scorre in verticale (va messo sul contenitore che scorre).
    func chiudiScorriSeScorre() -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 8).onChanged { valore in
                if abs(valore.translation.height) > abs(valore.translation.width) {
                    ScorriAperte.shared.chiudiTutte()
                }
            }
        )
    }
}

/// Scorrendo a sinistra una piastra da fare compare «Rimuovi» (rosso, cestino): lo scorrimento si ferma quando
/// il pulsante è visibile per intero (oltre, resistenza elastica) e il set si toglie solo toccando «Rimuovi»,
/// senza conferma. Con «Rimuovi» aperto o durante lo scorrimento il tocco sulla piastra non apre il dettaglio:
/// la richiude. Una sola aperta alla volta. Il gesto parte solo se è orizzontale, così la pagina continua a
/// scorrere in verticale. Con `attivo` falso (piastre fatte, set in corso) non fa niente.
/// (L'editor della scheda usa lo scorrimento nativo della lista, con lo stesso comportamento.)
struct ScorriPerTogliere: ViewModifier {
    let attivo: Bool
    let togli: () -> Void

    @StateObject private var aperte = ScorriAperte.shared
    @State private var identita = UUID()
    @State private var spostamento: CGFloat = 0
    @State private var aperto = false
    @State private var orizzontale: Bool?
    /// Oltre la metà di «Rimuovi»: al rilascio resta aperto. Il superamento dà un colpo aptico.
    @State private var oltreMeta = false
    private let larghezza: CGFloat = 104

    @ViewBuilder
    func body(content: Content) -> some View {
        if attivo {
            ZStack(alignment: .trailing) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.errore)
                    .overlay(alignment: .trailing) {
                        Button(action: rimuovi) {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("Rimuovi")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(width: 100)
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                    }
                    .opacity(spostamento < 0 ? 1 : 0)
                content
                    // Il fondo copre il rosso solo mentre si scorre (ferma, la piastra da fare resta trasparente).
                    .background(Color.lamiera.opacity(spostamento < 0 ? 1 : 0),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: Color.ombra.opacity(spostamento < 0 ? 0.12 : 0), radius: 6, x: 4, y: 0)
                    .overlay {
                        // Scorrendo o aperto: un tocco sulla piastra la richiude (non apre Correggi set).
                        if aperto || spostamento < 0 {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { chiudi() }
                        }
                    }
                    .offset(x: spostamento)
            }
            .simultaneousGesture(trascinamento)
            .accessibilityAction(named: "Rimuovi", rimuovi)
            .onChange(of: aperte.aperta) { _, nuova in
                if nuova != identita && (aperto || spostamento < 0) { chiudi() }
            }
        } else {
            content
        }
    }

    private var trascinamento: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { valore in
                if orizzontale == nil {
                    orizzontale = abs(valore.translation.width) > abs(valore.translation.height)
                    if orizzontale == false { aperte.chiudiTutte() }
                }
                guard orizzontale == true else { return }
                aperte.tocchiBloccatiFinoA = .distantFuture
                if aperte.aperta != identita { aperte.aperta = identita }
                spostamento = posizione(valore.translation.width)
                let passata = spostamento < -larghezza / 2
                if passata != oltreMeta {
                    oltreMeta = passata
                    if passata { Aptica.soglia.dai() }
                }
            }
            .onEnded { valore in
                defer {
                    orizzontale = nil
                    oltreMeta = false
                }
                guard orizzontale == true else { return }
                aperte.tocchiBloccatiFinoA = Date().addingTimeInterval(0.4)
                if posizione(valore.translation.width) < -larghezza / 2 {
                    withAnimation(.snappy) {
                        spostamento = -larghezza
                        aperto = true
                    }
                } else {
                    chiudi()
                }
            }
    }

    /// Posizione della piastra: ferma a «Rimuovi» tutto visibile, oltre solo una resistenza elastica.
    private func posizione(_ traslazione: CGFloat) -> CGFloat {
        let grezza = min(0, (aperto ? -larghezza : 0) + traslazione)
        guard grezza < -larghezza else { return grezza }
        let oltre = -larghezza - grezza
        return -larghezza - 24 * tanh(oltre / 60)
    }

    private func chiudi() {
        if aperte.aperta == identita { aperte.aperta = nil }
        withAnimation(.snappy) {
            spostamento = 0
            aperto = false
        }
    }

    private func rimuovi() {
        // La riga che prende il posto di quella tolta riparte chiusa.
        spostamento = 0
        aperto = false
        if aperte.aperta == identita { aperte.aperta = nil }
        withAnimation(.snappy) { togli() }
    }
}
