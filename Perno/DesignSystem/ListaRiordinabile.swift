import SwiftUI

/// Trascinamento per riordinare (I16), al posto del riordino nativo di `List`: pressione di 0,25 s, la card si
/// stacca ingrandita del 3% e ruotata di −1,2° con un'ombra morbida e un tocco aptico leggero, nessun riquadro;
/// le altre card si spostano con una molla breve; al rilascio la card torna dritta con la stessa molla.
/// «Riduci movimento»: solo l'ombra (niente scala né rotazione né molla).
///
/// Le righe stanno in una colonna (`VStack`) dentro la pagina che scorre: il genitore spegne lo scorrimento con
/// `trascinando` mentre una card è sollevata. Un `bersaglio` facoltativo (cornice in coordinate globali, per lo
/// slot «Adesso») riceve la card se viene rilasciata sopra: `inBersaglio` dice quando accendere la cornice.
///
/// Il tocco sulla riga va dato con `PulsanteRiga`: dopo una pressione lunga il rilascio non apre la card (I19).
struct ListaRiordinabile<Elemento: Identifiable, Riga: View>: View where Elemento.ID: Hashable {
    let elementi: [Elemento]
    var spaziatura: CGFloat = 4
    /// Cornice (in coordinate globali) dove si può rilasciare una card; `nil` = nessun bersaglio.
    var bersaglio: CGRect? = nil
    /// Il bersaglio accetta la card (altrimenti non si accende e la card torna al suo posto).
    var bersaglioAccetta = true
    @Binding var trascinando: Bool
    @Binding var inBersaglio: Bool
    let sposta: (_ da: Int, _ a: Int) -> Void
    let nelBersaglio: (_ indice: Int) -> Void
    @ViewBuilder let riga: (Elemento) -> Riga

    @Environment(\.accessibilityReduceMotion) private var menoMovimento
    @State private var cornici: [Elemento.ID: CGRect] = [:]
    /// Cornici bloccate all'inizio del trascinamento.
    @State private var corniciInizio: [Elemento.ID: CGRect] = [:]
    @State private var sollevato: Elemento.ID?
    @State private var traslazione: CGFloat = 0
    @GestureState private var gestoAttivo = false
    @State private var guardia = GuardiaTocchi()

    private var molla: Animation? {
        menoMovimento ? nil : .spring(duration: 0.28, bounce: 0.12)
    }

    var body: some View {
        VStack(spacing: spaziatura) {
            ForEach(Array(elementi.enumerated()), id: \.element.id) { indice, elemento in
                let preso = sollevato == elemento.id
                riga(elemento)
                    .background {
                        GeometryReader { spazio in
                            Color.clear.preference(key: CornicheRighe.self,
                                                   value: [AnyHashable(elemento.id): spazio.frame(in: .global)])
                        }
                    }
                    .scaleEffect(preso && !menoMovimento ? 1.03 : 1)
                    .rotationEffect(.degrees(preso && !menoMovimento ? -1.2 : 0))
                    .shadow(color: Color.ombra.opacity(preso ? 0.28 : 0), radius: preso ? 14 : 0, x: 0, y: preso ? 8 : 0)
                    .offset(y: preso ? traslazione : spostamento(di: indice))
                    .zIndex(preso ? 1 : 0)
                    .animation(molla, value: spostamento(di: indice))
                    .animation(molla, value: preso)
                    .simultaneousGesture(trascinamento(elemento: elemento, indice: indice))
            }
        }
        .environment(\.guardiaTocchi, guardia)
        .onPreferenceChange(CornicheRighe.self) { nuove in
            guard sollevato == nil else { return }
            var risultato: [Elemento.ID: CGRect] = [:]
            for (chiave, cornice) in nuove {
                if let id = chiave.base as? Elemento.ID { risultato[id] = cornice }
            }
            cornici = risultato
        }
        .onChange(of: gestoAttivo) { _, attivo in
            // Gesto interrotto dal sistema (senza `onEnded`): la card torna al suo posto.
            if !attivo, sollevato != nil { annulla() }
        }
    }

    // MARK: Gesto

    private func trascinamento(elemento: Elemento, indice: Int) -> some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($gestoAttivo) { valore, stato, _ in
                if case .second(true, _) = valore { stato = true }
            }
            .onChanged { valore in
                switch valore {
                case .first(true):
                    solleva(elemento.id)
                case let .second(true, trascinato):
                    if sollevato == nil { solleva(elemento.id) }
                    if let trascinato { muovi(trascinato.translation.height, elemento: elemento.id) }
                default:
                    break
                }
            }
            .onEnded { valore in
                if case let .second(true, trascinato?) = valore {
                    rilascia(trascinato.translation.height, elemento: elemento.id)
                } else {
                    annulla()
                }
            }
    }

    private func solleva(_ id: Elemento.ID) {
        guard sollevato == nil else { return }
        guardia.sollevata = true
        corniciInizio = cornici
        withAnimation(molla) {
            sollevato = id
            traslazione = 0
            trascinando = true
        }
        Aptica.solleva.dai()
    }

    private func muovi(_ altezza: CGFloat, elemento id: Elemento.ID) {
        traslazione = altezza
        let dentro = sullaCornice(id)
        if dentro != inBersaglio { inBersaglio = dentro }
    }

    private func rilascia(_ altezza: CGFloat, elemento id: Elemento.ID) {
        guard let da = elementi.firstIndex(where: { $0.id == id }) else { annulla(); return }
        traslazione = altezza
        if sullaCornice(id) {
            nelBersaglio(da)
            annulla()
            return
        }
        let a = destinazione(trascinando: id, altezza: altezza)
        guard a != da, let inizio = corniciInizio[id] else {
            annulla()
            return
        }
        // La card cambia posto nell'elenco: parte da dove il dito l'ha lasciata e scivola nel suo posto.
        let nuovaOrigine = origineDopo(da: da, a: a, altezzaCard: inizio.height)
        let residuo = inizio.minY + altezza - nuovaOrigine
        var senzaAnimazione = Transaction(animation: nil)
        senzaAnimazione.disablesAnimations = true
        withTransaction(senzaAnimazione) {
            traslazione = residuo
            sposta(da, a)
        }
        fine()
    }

    private func annulla() {
        fine()
    }

    private func fine() {
        guardia.rilasciata()
        withAnimation(molla) {
            traslazione = 0
            sollevato = nil
            trascinando = false
        }
        if inBersaglio { inBersaglio = false }
    }

    // MARK: Geometria

    private func sullaCornice(_ id: Elemento.ID) -> Bool {
        guard bersaglioAccetta, let bersaglio, let inizio = corniciInizio[id] else { return false }
        let centro = CGPoint(x: inizio.midX, y: inizio.midY + traslazione)
        return bersaglio.contains(centro)
    }

    /// Posto (0…n−1) in cui finirebbe la card sollevata: quante altre card hanno il centro sopra il suo.
    private func destinazione(trascinando id: Elemento.ID, altezza: CGFloat) -> Int {
        guard let inizio = corniciInizio[id] else { return 0 }
        let centro = inizio.midY + altezza
        return elementi.filter { altro in
            altro.id != id && (corniciInizio[altro.id]?.midY ?? .infinity) < centro
        }.count
    }

    /// Dove finisce, in alto, la card spostata da `da` a `a` (cornici di inizio, quelle delle altre card).
    private func origineDopo(da: Int, a: Int, altezzaCard: CGFloat) -> CGFloat {
        guard elementi.indices.contains(a), let cornicia = corniciInizio[elementi[a].id] else { return 0 }
        return a > da ? cornicia.maxY - altezzaCard : cornicia.minY
    }

    /// Spostamento verticale di una card che non è quella sollevata, mentre l'altra passa.
    private func spostamento(di indice: Int) -> CGFloat {
        guard let id = sollevato, let da = elementi.firstIndex(where: { $0.id == id }), indice != da,
              let inizio = corniciInizio[id] else { return 0 }
        let a = destinazione(trascinando: id, altezza: traslazione)
        let passo = inizio.height + spaziatura
        if da < a, indice > da, indice <= a { return -passo }
        if da > a, indice >= a, indice < da { return passo }
        return 0
    }
}

private struct CornicheRighe: PreferenceKey {
    static let defaultValue: [AnyHashable: CGRect] = [:]
    static func reduce(value: inout [AnyHashable: CGRect], nextValue: () -> [AnyHashable: CGRect]) {
        value.merge(nextValue()) { _, nuovo in nuovo }
    }
}

// MARK: - Tocco dopo il trascinamento (I19)

/// Ricorda se una card è sollevata o lo è stata da poco: il tocco del pulsante della riga arriva al rilascio,
/// prima o dopo la fine del trascinamento, e in tutti e due i casi non deve aprire niente.
/// Classe (non osservata): cambiarla non ridisegna le righe.
final class GuardiaTocchi {
    fileprivate var sollevata = false
    private var rilasciataAlle: TimeInterval = 0

    /// Il tocco breve vale; dopo una pressione lunga no, anche senza spostare la card.
    var permette: Bool {
        !sollevata && ProcessInfo.processInfo.systemUptime - rilasciataAlle > 0.4
    }

    fileprivate func rilasciata() {
        guard sollevata else { return }
        sollevata = false
        rilasciataAlle = ProcessInfo.processInfo.systemUptime
    }
}

private struct ChiaveGuardiaTocchi: EnvironmentKey {
    static let defaultValue = GuardiaTocchi()
}

extension EnvironmentValues {
    var guardiaTocchi: GuardiaTocchi {
        get { self[ChiaveGuardiaTocchi.self] }
        set { self[ChiaveGuardiaTocchi.self] = newValue }
    }
}

/// Pulsante per le righe di `ListaRiordinabile`: come `Button`, ma l'azione non parte al rilascio dopo una
/// pressione lunga (I19).
struct PulsanteRiga<Etichetta: View>: View {
    let azione: () -> Void
    @ViewBuilder let label: () -> Etichetta

    @Environment(\.guardiaTocchi) private var guardia

    init(azione: @escaping () -> Void, @ViewBuilder label: @escaping () -> Etichetta) {
        self.azione = azione
        self.label = label
    }

    var body: some View {
        Button {
            guard guardia.permette else { return }
            azione()
        } label: {
            label()
        }
    }
}
