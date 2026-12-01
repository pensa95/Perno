import SwiftUI
import PernoCore

/// Scaletta (tavola 9): fatti, adesso, «Da fare» (tieni premuto per spostare), «Rimandati» con
/// «Fai dopo questo», «Aggiungi esercizio». Vale solo per oggi: la scheda non cambia.
struct ScalettaView: View {
    let sessione: SessioneInCorso

    @Environment(\.dismiss) private var dismiss
    @State private var aggiungiAperto = false
    /// Esercizio da fare di cui si aprono gli «Obiettivi di oggi».
    @State private var obiettivi: IndiceEsercizio?
    /// Esercizio fatto di cui si apre l'elenco dei set (I14).
    @State private var fattoAperto: IndiceEsercizio?
    /// Una card dei «Da fare» è sollevata: la pagina non scorre.
    @State private var trascinando = false
    /// La card sollevata è sopra lo slot «Adesso» (la cornice si accende).
    @State private var sopraSlot = false
    @State private var corniceSlot: CGRect?

    private struct IndiceEsercizio: Identifiable {
        let id: Int
    }

    private struct CorniceSlot: PreferenceKey {
        static let defaultValue: CGRect? = nil
        static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
            value = nextValue() ?? value
        }
    }

    var body: some View {
        let scaletta = sessione.scaletta
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scaletta")
                        .font(.piastra(32))
                        .foregroundStyle(Color.inchiostro)
                    Text(LineupText.subtitle(routine: sessione.sessione.routineName))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.inchiostroTenue)
                }
                Spacer()
                PulsanteTondo(icona: "xmark", etichetta: "Chiudi") { dismiss() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Un esercizio sostituito prima di fare set resta senza set: non si mostra.
                    let fatti = scaletta.done.filter { !sessione.set[$0].isEmpty }
                    if !fatti.isEmpty {
                        intestazione("Fatti", sopra: 4)
                        VStack(spacing: 4) {
                            ForEach(fatti, id: \.self) { indice in
                                fatto(indice)
                            }
                        }
                    }

                    if let corrente = scaletta.current {
                        intestazione("Adesso", sopra: 18)
                        slotAdesso(corrente)
                    }

                    if !scaletta.upcoming.isEmpty {
                        intestazione("Da fare", sopra: 18)
                        ListaRiordinabile(
                            elementi: scaletta.upcoming.map { VoceScaletta(id: $0) },
                            bersaglio: corniceSlot,
                            bersaglioAccetta: sessione.puoMettereAdesso,
                            trascinando: $trascinando,
                            inBersaglio: $sopraSlot,
                            sposta: { da, a in
                                sessione.riordina(scaletta.movingUpcoming(from: IndexSet(integer: da),
                                                                          to: a > da ? a + 1 : a))
                            },
                            nelBersaglio: { posto in
                                withAnimation(.spring(duration: 0.35, bounce: 0.12)) {
                                    sessione.mettiAdesso(scaletta.upcoming[posto])
                                }
                            }
                        ) { voce in
                            daFare(voce.id)
                        }
                    }

                    if !scaletta.postponed.isEmpty {
                        EtichettaSezione("Rimandati")
                            .padding(.top, 18)
                            .padding(.bottom, 10)
                        VStack(spacing: 4) {
                            ForEach(scaletta.postponed, id: \.self) { indice in
                                rimandato(indice)
                            }
                        }
                    }

                    Button {
                        aggiungiAperto = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .semibold))
                            Text("Aggiungi esercizio")
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(Color.inchiostro)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Color.foglio, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                }
                .padding(.horizontal, 20)
                .onPreferenceChange(CorniceSlot.self) { corniceSlot = $0 }
            }
            .scrollDisabled(trascinando)
        }
        .stileFoglio()
        .presentationDetents([.large])
        .sheet(item: $fattoAperto) { voce in
            EsercizioFattoView(sessione: sessione, esercizio: voce.id)
        }
        .sheet(item: $obiettivi) { voce in
            ObiettiviOggiView(sessione: sessione, esercizio: voce.id)
        }
        .sheet(isPresented: $aggiungiAperto) {
            AggiungiEserciziView(sessione: sessione)
        }
    }

    // MARK: Righe

    private func avanzamento(_ indice: Int) -> String {
        let conto = sessione.setDiLavoro(di: indice)
        return LineupText.progress(done: conto.fatti, total: conto.totale)
    }

    private struct VoceScaletta: Identifiable {
        let id: Int
    }

    private func intestazione(_ titolo: String, sopra: CGFloat) -> some View {
        Text(titolo)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.inchiostroTenue)
            .padding(.horizontal, 4)
            .padding(.top, sopra)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// Slot «Adesso» (I15): l'esercizio di adesso in una cornice gialla tenue; trascinandoci sopra un esercizio
    /// dei «Da fare» la cornice si accende e lui prende il posto (solo se quello di adesso non ha set fatti).
    private func slotAdesso(_ indice: Int) -> some View {
        adesso(indice)
            .padding(4)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.perno.opacity(sopraSlot ? 0.32 : 0.14))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.perno, lineWidth: 2)
                    .opacity(sopraSlot ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.15), value: sopraSlot)
            .background {
                GeometryReader { spazio in
                    Color.clear.preference(key: CorniceSlot.self, value: spazio.frame(in: .global))
                }
            }
    }

    private func fatto(_ indice: Int) -> some View {
        Button {
            fattoAperto = IndiceEsercizio(id: indice)
        } label: {
            rigaFatto(indice)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Mostra i set")
    }

    private func rigaFatto(_ indice: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Color.piastraFatta)
                .frame(width: 22, height: 22)
                .background(Color.inchiostro, in: Circle())
            Text(sessione.esercizi[indice].name)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.inchiostro)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(avanzamento(indice))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.inchiostroTenue)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.iconaTenue)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(Color.piastraFatta, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func adesso(_ indice: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.perno).frame(width: 21, height: 21)
                Circle().fill(Color.suPerno).frame(width: 6, height: 6)
            }
            .frame(width: 22)
            Text(sessione.esercizi[indice].name)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.piastraTesto)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(avanzamento(indice))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.piastraTenue)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .background(Color.piastra, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Esercizio da fare (tavola 11, UI v6): maniglia, nome, obiettivi di oggi «3 × 40 × 10» e la matita.
    /// Il tocco apre «Obiettivi di oggi»; tenendo premuto si sposta (al rilascio non si apre niente, I19).
    private func daFare(_ indice: Int) -> some View {
        let testo = sessione.testoObiettivi(indice)
        let modificabile = sessione.puoCambiareObiettivi(indice)
        return PulsanteRiga {
            obiettivi = IndiceEsercizio(id: indice)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "equal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.iconaTenue)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sessione.esercizi[indice].name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.inchiostro)
                    if let testo {
                        Text(testo)
                            .font(.piastra(20))
                            .monospacedDigit()
                            .foregroundStyle(Color.inchiostroTenue)
                    }
                    if sessione.esercizi[indice].addedFromRoutine {
                        // Aggiunto alla scheda a sessione aperta (T12).
                        Text("Aggiunto dalla scheda")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.recupero)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if modificabile {
                    Image(systemName: "pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.inchiostroTenue)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 64)
            .background(Color.foglio, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!modificabile)
        .accessibilityLabel(testo.map { "\(sessione.esercizi[indice].name), obiettivi di oggi \($0)" }
                            ?? sessione.esercizi[indice].name)
    }

    private func rimandato(_ indice: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sessione.esercizi[indice].name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.inchiostro)
                Text(LineupText.postponed(at: sessione.rimandatiAlle[indice]))
                    .font(.footnote)
                    .foregroundStyle(Color.inchiostroTenue)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                sessione.faiDopoQuesto(indice)
            } label: {
                Text("Fai dopo questo")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.inchiostro)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(Color.foglio, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.inchiostro.opacity(0.1), lineWidth: 1)
                    }
            }
            .buttonStyle(.borderless)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.inchiostro.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
    }
}
