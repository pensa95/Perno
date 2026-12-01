import SwiftUI
import PernoCore

/// Esercizio fatto, dalla Scaletta (I14, tavola 21): «Fatto alle 18:12» e l'elenco dei suoi set, con faccina e
/// coppa. Ogni set apre Correggi set; la sessione non cambia (tempo e recupero vanno avanti nel dock).
struct EsercizioFattoView: View {
    let sessione: SessioneInCorso
    let esercizio: Int

    @Environment(\.dismiss) private var dismiss
    @State private var correzione: Correzione?

    private struct Correzione: Identifiable {
        let id: Int
    }

    private var set: [SessionSet] { sessione.set[safe: esercizio] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                        Text("Scaletta")
                            .font(.body)
                    }
                    .foregroundStyle(Color.inchiostro)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Fine") { dismiss() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.inchiostro)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.top, 16)

            Text(sessione.esercizi[safe: esercizio]?.name ?? "")
                .font(.piastra(36))
                .foregroundStyle(Color.inchiostro)
                .padding(.horizontal, 4)
                .padding(.top, 8)
            if let alle = sessione.fattoAlle(esercizio) {
                Text(LineupText.doneAt(alle))
                    .font(.subheadline)
                    .foregroundStyle(Color.inchiostroTenue)
                    .padding(.horizontal, 4)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    // I24: con degli avvicinamenti, due minititoli separano i set leggeri da quelli di lavoro.
                    let fatti = set.enumerated().filter { $0.element.isDone }
                    let avvicinamenti = fatti.filter { $0.element.kind == .approach }
                    let lavoro = fatti.filter { $0.element.kind != .approach }
                    if avvicinamenti.isEmpty {
                        righe(lavoro)
                    } else {
                        minititolo("Avvicinamento", sopra: 0)
                        righe(avvicinamenti)
                        if !lavoro.isEmpty {
                            minititolo("Set", sopra: 12)
                            righe(lavoro)
                        }
                    }
                }
                .padding(.top, 18)
                .padding(.bottom, 32)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .stileFoglio()
        .presentationDetents([.large])
        .sheet(item: $correzione) { voce in
            CorreggiSetView(sessione: sessione, esercizio: esercizio, indice: voce.id)
        }
    }

    private func righe(_ voci: [(offset: Int, element: SessionSet)]) -> some View {
        ForEach(voci, id: \.offset) { posizione, registrato in
            Button {
                correzione = Correzione(id: posizione)
            } label: {
                riga(registrato, posizione: posizione)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Correggi set")
        }
    }

    /// Minititolo come le intestazioni della Scaletta.
    private func minititolo(_ titolo: String, sopra: CGFloat) -> some View {
        Text(titolo)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.inchiostroTenue)
            .padding(.horizontal, 4)
            .padding(.top, sopra)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func riga(_ registrato: SessionSet, posizione: Int) -> some View {
        let calda = registrato.kind == .approach
        let parola = calda ? nil : registrato.feeling?.word
        return HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(calda ? Color.avvicinamentoFatto : Color.piastraFatta)
                .frame(width: 20, height: 20)
                .background(Color.inchiostro, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(registrato.testoValore)
                    .font(.piastra(26))
                    .monospacedDigit()
                    .foregroundStyle(Color.inchiostro)
                if let parola {
                    Text(parola)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.inchiostroTenue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let faccina = calda ? nil : registrato.feeling {
                Faccina(tipo: faccina, dimensione: 20, colore: .inchiostroTenue)
            }
            if sessione.mostraCoppa(esercizio: esercizio, set: posizione) {
                Image(systemName: "trophy")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.inchiostroTenue)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.iconaTenue)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .padding(.vertical, parola == nil ? 0 : 6)
        .background(calda ? Color.avvicinamentoFatto : Color.piastraFatta,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel([registrato.testoValore, parola,
                             sessione.mostraCoppa(esercizio: esercizio, set: posizione) ? "record" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

private extension Array {
    subscript(safe indice: Int) -> Element? {
        indices.contains(indice) ? self[indice] : nil
    }
}
